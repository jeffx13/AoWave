#include "providers/sites/duboku.h"
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QUrl>
#include "app/exception.h"
#include "net/html.h"

static QString linkOf(const Html::Node &anchor) {
    static const QRegularExpression ends(QStringLiteral("^/|\\.html$"));
    return anchor.attr("href").remove(ends);
}

QString Duboku::coverOf(QString path) const {
    if (path.isEmpty()) return path;
    if (!path.startsWith("http")) return hostUrl() + (path.startsWith('/') ? path.mid(1) : path);
    return path.replace(QLatin1String("image.tmdb.org/t/p/w300/"), QLatin1String("image.tmdb.org/t/p/w500/"));
}

int Duboku::showTypeOf(const QString &label) {
    if (label.contains("动漫")) return ShowData::Anime;
    if (label.contains("电影")) return ShowData::Movie;
    if (label.contains("剧")) return ShowData::TvSeries;
    if (label.contains("综艺")) return ShowData::Variety;
    return ShowData::None;
}

QList<ShowData> Duboku::parseList(const QString &html, int showType) {
    QList<ShowData> shows;
    const auto doc = Html::parse(html);
    if (!doc) return shows;

    const auto cards = doc.select("//a[contains(concat(' ', normalize-space(@class), ' '), ' myui-vodlist__thumb ')]"
                                  "[contains(@href,'/voddetail/')]");
    for (const auto &card : cards) {
        const QString title = card.attr("title");
        if (title.isEmpty()) continue;
        const auto note = card.selectFirst(".//*[contains(@class,'pic-text')]");
        // only a search says what each result is
        const auto facts = card.selectFirst("./ancestor::li[1]//p[contains(.,'分类：')]");
        const int said = facts ? showTypeOf(facts.text()) : ShowData::None;
        shows.emplaceBack(title, linkOf(card), coverOf(card.attr("data-original")), this,
                          note ? note.text().simplified() : QString(), said != ShowData::None ? said : showType);
    }
    return shows;
}

QList<ShowData> Duboku::browse(Client *client, const BrowseRequest &request, int page) {
    const int i = qBound(0, request.typeIndex, int(std::size(kTypeIds)) - 1);
    const QString url = hostUrl() + QString("vodshow/%1--%2------%3---.html")
                                        .arg(kTypeIds[i])
                                        .arg(request.sort == QLatin1String("popular") ? QStringLiteral("hits") : QStringLiteral("time"))
                                        .arg(qMax(1, page));
    return parseList(client->get(url, m_headers).body, kShowTypes[i]);
}

// one page of results, for words given as wd and not in the path
QList<ShowData> Duboku::search(Client *client, const QString &query, int page) {
    if (query.trimmed().isEmpty() || page > 1) return {};
    const QString url = hostUrl() + "vodsearch/-------------.html?wd=" + QString::fromUtf8(QUrl::toPercentEncoding(query.trimmed()));
    return parseList(client->get(url, m_headers).body, ShowData::None);
}

int Duboku::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    const auto doc = Html::parse(client->get(showUrl(show.link), m_headers).body);
    const auto about = doc ? doc.selectFirst("//*[contains(@class,'myui-content__detail')]") : Html::Node{};
    if (!about) return 0;

    // the facts run on in one text, a list's names apart by no-break spaces
    const auto fact = [text = about.text()](const char *label) {
        const QRegularExpression value(QStringLiteral("%1：(.*?)(?=(?:分类|地区|年份|更新|主演|导演|简介)：|$)").arg(QString::fromUtf8(label)),
                                       QRegularExpression::DotMatchesEverythingOption);
        return value.match(text).captured(1).trimmed().replace(QChar::Nbsp, u'/');
    };
    if (const int type = showTypeOf(fact("分类")); type != ShowData::None) show.type = type;

    // one list a line of servers, and the longest is the most complete
    QVector<Html::Node> episodes;
    const auto lists = doc.select("//*[contains(@class,'myui-content__list')]");
    for (const auto &list : lists) {
        auto rows = list.select(".//a[contains(@href,'/vodplay/')]");
        if (rows.size() > episodes.size()) episodes = std::move(rows);
    }

    // the count leaves variety extras out, so it builds the list too
    if (parts.testFlag(Episodes) || parts.testFlag(CountOnly)) {
        for (const auto &row : std::as_const(episodes)) show.addNumberedEpisode(0, linkOf(row), row.text());
    }
    if (parts.testFlag(CountOnly)) return 0;

    const auto full = doc.selectFirst("//*[@id='desc']//*[contains(concat(' ', @class, ' '), ' data ')]");
    QString synopsis = full ? full.text().trimmed() : QString();
    static const QRegularExpression online(QStringLiteral("^《[^》]*》线上看，(?:共(\\d+)集，)?")),
        // the heading often follows the days it was broadcast on
        heading(QStringLiteral("^[^。]*《[^》]*》简介\\s*[:：]\\s*")), indent(QStringLiteral("\\s*\\x{3000}+"));
    const int total = online.match(synopsis).captured(1).toInt();
    // the page never says that a show has ended, but it dates the last episode
    const QDateTime updated = QDateTime::fromString(fact("更新"), QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    show.siteEnded = (total > 0 && episodes.size() == total) || (updated.isValid() && updated.daysTo(QDateTime::currentDateTime()) > 30);

    if (parts.testFlag(Details)) {
        show.description = Html::fromPlainText(synopsis.remove(online).remove(heading).replace(indent, QStringLiteral("\n")));
        show.releaseDate = fact("年份");
        if (updated.isValid()) show.updateTime = updated.toString(QStringLiteral("yyyy-MM-dd HH:mm"));
        if (const auto score = doc.selectFirst("//*[@id='rating']//*[contains(@class,'branch')]")) show.score = score.text();
        show.genres.push_back(fact("分类"));
        ShowData::addPeople(show.cast, fact("主演"));
        ShowData::addPeople(show.crew, fact("导演"), tr("Director"));
        show.addFact("region", fact("地区"));
    }
    return episodes.size();
}

QList<VideoServer> Duboku::loadServers(Client *, const PlaylistItem *episode) const {
    return {VideoServer(name(), episode->link)};
}

QString Duboku::videoUrl(const QString &playerPage) {
    static const QRegularExpression player(R"(player_\w+\s*=\s*(\{.*?\})\s*</script>)",
                                           QRegularExpression::DotMatchesEverythingOption);
    const QJsonObject config = QJsonDocument::fromJson(player.match(playerPage).captured(1).toUtf8()).object();
    QByteArray url = config["url"].toString().toUtf8();
    // 1 is percent-encoded, 2 is that in Base64
    const int hidden = config["encrypt"].toInt();
    if (hidden == 2) url = QByteArray::fromBase64(url);
    return hidden > 0 ? QUrl::fromPercentEncoding(url) : QString::fromUtf8(url);
}

Source Duboku::extractSource(Client *client, VideoServer server) {
    Source info;
    if (server.link.isEmpty()) return info;
    const QString url = videoUrl(client->get(showUrl(server.link), m_headers).body);
    if (url.isEmpty()) return info;

    info.videos.emplaceBack(QUrl(url), server.name);
    info.addHeader("Referer", hostUrl());
    info.addHeader("Origin", hostUrl().chopped(1));
    info.addHeader("User-Agent", m_headers.value("User-Agent"));
    return info;
}
