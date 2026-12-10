#include "providers/sites/duboku.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QUrl>
#include "net/html.h"

QString Duboku::absolute(const QString &path) const {
    if (path.isEmpty() || path.startsWith("http")) return path;
    return hostUrl() + (path.startsWith('/') ? path.mid(1) : path);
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
    auto doc = Html::parse(html);
    if (!doc) return shows;

    auto items = doc.select("//*[contains(concat(' ', normalize-space(@class), ' '), ' module-item ')]");
    for (const auto &item : std::as_const(items)) {
        QString href = item.attr("href");
        if (href.isEmpty()) {
            auto a = item.selectFirst(".//a[contains(@href,'/v/')]");
            if (a) href = a.attr("href");
        }
        static const QRegularExpression idRe(R"(/v/(\d+)\.html)");
        auto m = idRe.match(href);
        if (!m.hasMatch()) continue;

        QString title = item.attr("title");
        if (title.isEmpty()) {
            auto t = item.selectFirst(".//*[contains(@class,'-item-title')]");
            if (t) title = t.text().simplified();
        }
        if (title.isEmpty()) continue;

        QString cover;
        if (auto img = item.selectFirst(".//img")) cover = absolute(img.attr("data-original"));

        QString note;
        if (auto n = item.selectFirst(".//*[contains(@class,'module-item-note')]")) note = n.text().simplified();

        int type = showType;
        // a region or a year in the label says nothing about the type the listing knew
        if (auto c = item.selectFirst(".//*[contains(@class,'module-card-item-class')]"))
            if (const int labelled = showTypeOf(c.text().simplified()); labelled != ShowData::None) type = labelled;

        shows.emplaceBack(title, m.captured(1), cover, this, note, type);
    }
    return shows;
}

QList<ShowData> Duboku::listing(Client *client, int page, int typeIndex, const QString &by) {
    const int i = qBound(0, typeIndex, int(std::size(kTypeIds)) - 1);
    const QString url = hostUrl() + QString("k/%1--%2------%3---.html")
                                        .arg(kTypeIds[i]).arg(by).arg(qMax(1, page));
    return parseList(client->get(url, m_headers).body, kShowTypes[i]);
}

QList<ShowData> Duboku::browse(Client *client, const BrowseRequest &request, int page) {
    return listing(client, page, request.typeIndex,
                   request.sort == QLatin1String("popular") ? QStringLiteral("hits") : QStringLiteral("time"));
}

QList<ShowData> Duboku::search(Client *client, const QString &query, int page, int typeIndex) {
    if (query.trimmed().isEmpty()) return {};
    const QString url = hostUrl() + QString("s/%1----------%2---.html")
                                        .arg(QString::fromUtf8(QUrl::toPercentEncoding(query.trimmed())),
                                             QString::number(qMax(1, page)));
    QList<ShowData> shows = parseList(client->get(url, m_headers).body, ShowData::None);
    // the search takes no type; a page of only other types ends the list
    const int wanted = kShowTypes[qBound(0, typeIndex, int(std::size(kShowTypes)) - 1)];
    shows.removeIf([wanted](const ShowData &show) { return show.type != ShowData::None && show.type != wanted; });
    return shows;
}

int Duboku::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    const QString html = client->get(hostUrl() + "v/" + show.link + ".html", m_headers).body;
    auto doc = Html::parse(html);
    if (!doc) return 0;

    auto lists = doc.select("//*[contains(@class,'module-play-list-content')]");
    if (lists.isEmpty()) return 0;

    QVector<Html::Node> episodes;
    for (const auto &list : std::as_const(lists)) {
        auto eps = list.select(".//a[contains(@href,'/p/')]");
        if (eps.size() > episodes.size()) episodes = std::move(eps);
    }

    // the count leaves variety extras out, so it builds the list too
    if (parts.testFlag(Episodes) || parts.testFlag(CountOnly)) {
        static const QRegularExpression epRe(R"(/p/([\d-]+)\.html)");
        for (const auto &ep : std::as_const(episodes)) {
            auto m = epRe.match(ep.attr("href"));
            if (!m.hasMatch()) continue;
            show.addNumberedEpisode(0, m.captured(1), ep.text().simplified());
        }
    }
    if (parts.testFlag(CountOnly)) return show.playlist() ? show.playlist()->episodeCount() : 0;

    if (parts.testFlag(Details)) {
        if (auto d = doc.selectFirst("//*[contains(@class,'module-info-introduction-content')]"))
            show.description = Html::fromPlainText(d.text().simplified());

        auto field = [&doc](const QString &label) -> QString {
            auto n = doc.selectFirst("//*[contains(@class,'module-info-item')]"
                                     "[span[contains(text(),'" + label + "')]]"
                                     "/*[contains(@class,'module-info-item-content')]");
            return n ? n.text().simplified() : QString();
        };
        show.releaseDate = field("上映");
        show.updateTime  = field("更新");
        show.status      = field("连载");

        auto tags = doc.select("//*[contains(@class,'module-info-tag-link')]/a");
        for (const auto &t : std::as_const(tags)) {
            const QString g = t.text().simplified();
            if (!g.isEmpty()) show.genres.push_back(g);
        }
    }
    return episodes.size();
}

QList<VideoServer> Duboku::loadServers(Client *client, const PlaylistItem *episode) const {
    QList<VideoServer> servers;
    const QStringList parts = episode->link.split('-');
    if (parts.size() != 3) return servers;
    const QString vodId = parts[0], nid = parts[2];

    auto doc = Html::parse(client->get(hostUrl() + "v/" + vodId + ".html", m_headers).body);
    if (!doc) return servers;

    auto names = doc.select("//*[@data-dropdown-value]");
    auto lists = doc.select("//*[contains(@class,'module-play-list-content')]");
    static const QRegularExpression sidRe(R"(/p/\d+-(\d+)-\d+\.html)");

    for (int i = 0; i < lists.size(); ++i) {
        auto first = lists[i].selectFirst(".//a[contains(@href,'/p/')]");
        if (!first) continue;
        auto m = sidRe.match(first.attr("href"));
        if (!m.hasMatch()) continue;
        const QString label = i < names.size() ? names[i].attr("data-dropdown-value").simplified() : QString();
        servers.emplaceBack(label.isEmpty() ? QString("线路 %1").arg(i + 1) : label,
                            vodId + "-" + m.captured(1) + "-" + nid);
    }
    return servers;
}

Source Duboku::extractSource(Client *client, VideoServer server) {
    Source info;
    if (server.link.isEmpty()) return info;

    const QString html = client->get(hostUrl() + "p/" + server.link + ".html", m_headers).body;
    static const QRegularExpression cfgRe(R"(player_aaaa\s*=\s*(\{.*?\})\s*</script>)",
                                          QRegularExpression::DotMatchesEverythingOption);
    auto m = cfgRe.match(html);
    if (!m.hasMatch()) return info;

    const QString url = QJsonDocument::fromJson(m.captured(1).toUtf8()).object().value("url").toString();
    if (url.isEmpty()) return info;

    info.videos.emplaceBack(QUrl(url), server.name);
    info.addHeader("Referer", hostUrl());
    info.addHeader("Origin", hostUrl().chopped(1));
    info.addHeader("User-Agent", m_headers.value("User-Agent"));
    return info;
}
