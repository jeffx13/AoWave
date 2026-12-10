#include "providers/sites/animepahe.h"
#include <QUrl>
#include <QRegularExpression>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include "net/html.h"
#include "net/hlsproxy.h"
#include "app/exception.h"

namespace {

Client::Response paheRequest(Client *client, const QString &url, const QMap<QString, QString> &headers) {
    Client scoped = client->withSession(QStringLiteral("animepahe"));
    const auto response = scoped.get(url, headers);
    if (client->isCancelled()) return {};
    if (response.code < 200 || response.code >= 300 || !response.error.isEmpty()) {
        const QUrl asked(url);
        QString detail = response.error.isEmpty() ? QObject::tr("request failed") : response.error;
        if (response.error.isEmpty() && !response.body.isEmpty()) detail += QStringLiteral(" (%1)").arg(response.body.left(160).simplified());
        throw AppException(QObject::tr("%1%2 returned %3: %4")
                               .arg(asked.host(), asked.path() + (asked.hasQuery() ? QLatin1Char('?') + asked.query() : QString()),
                                    QString::number(response.code), detail), "AnimePahe");
    }
    return response;
}

QJsonArray itemsOf(const QJsonObject &root) {
    if (root.contains("data")) return root.value("data").toArray();
    return root.value("items").toArray();
}

QVector<AnimePahe::Episode> episodesOf(const QJsonObject &root) {
    const QJsonArray items = itemsOf(root);
    QVector<AnimePahe::Episode> episodes;
    episodes.reserve(items.size());
    for (const QJsonValue &value : items) {
        const QJsonObject item = value.toObject();
        const QString session = item.value("session").toString();
        if (session.isEmpty()) continue;
        double number = item.value("episode").toDouble(-1.0);
        if (number < 0) number = item.value("episode2").toDouble(-1.0);
        episodes.append({number, session, item.value("snapshot").toString(), item.value("created_at").toString()});
    }
    return episodes;
}

QString releaseUrl(const QString &host, const QString &showSession, int page) {
    return host + QStringLiteral("api?m=release&id=%1&sort=episode_desc&page=%2")
                      .arg(showSession).arg(page);
}

const std::pair<const char *, const char *> kInfoLabels[] = {
    {"Synonyms", "names"}, {"Japanese", "names"}, {"Type", "type"}, {"Duration", "length"}, {"Season", "season"},
    {"Studio", "studio"}, {"Themes", "themes"}, {"Demographic", "demographic"}};

QString externalLinksHtml(const Html::Node &panel) {
    const auto anchors = panel.selectFirst(".//p[contains(@class,'external-links')]").select(".//a");
    if (anchors.isEmpty()) return {};
    QStringList links;
    for (const Html::Node &a : anchors) {
        QString href = a.attr("href");
        if (href.startsWith("//")) href = "https:" + href;
        const QString label = a.text().simplified();
        const QUrl link(href);
        if (link.scheme() != "https" && link.scheme() != "http") continue;
        links << QStringLiteral("<a href=\"%1\">%2</a>")
                     .arg(href.toHtmlEscaped(), (label.isEmpty() ? href : label).toHtmlEscaped());
    }
    return QStringLiteral("External Links:<br>") + links.join("<br>");
}

}

QList<ShowData> AnimePahe::search(Client *client, const QString &query, int page, int ) {
    if (page > 1 || query.trimmed().isEmpty()) return {};

    const QString url = hostUrl() + "api?m=search&q=" + QUrl::toPercentEncoding(query);
    QList<ShowData> shows;
    for (const QJsonValue &value : itemsOf(paheRequest(client, url, m_headers).toJsonObject())) {
        const QJsonObject item = value.toObject();
        const QString title = item.value("title").toString();
        const QString session = item.value("session").toString();
        if (title.isEmpty() || session.isEmpty()) continue;
        shows.emplaceBack(title, session, item.value("poster").toString(), this, "", ShowData::Anime);
    }
    return shows;
}

// the site lists only what is airing, newest first
QList<ShowData> AnimePahe::browse(Client *client, const BrowseRequest & , int page) {
    const QString url = hostUrl() + "api?m=airing&page=" + QString::number(page);

    QList<ShowData> shows;
    QSet<QString> seen;
    for (const QJsonValue &value : itemsOf(paheRequest(client, url, m_headers).toJsonObject())) {
        const QJsonObject item = value.toObject();
        const QString title = item.value("anime_title").toString();
        const QString session = item.value("anime_session").toString();
        if (title.isEmpty() || session.isEmpty() || seen.contains(session)) continue;
        seen.insert(session);
        shows.emplaceBack(title, session, item.value("snapshot").toString(), this,
                          item.value("fansub").toString(), ShowData::Anime);
        shows.last().coverAspect = 9.0 / 16;
    }
    return shows;
}

QVector<AnimePahe::Episode> AnimePahe::fetchEpisodes(Client *client, const QString &showSession,
                                                     bool countOnly, int &reportedTotal) const {
    reportedTotal = -1;
    const QJsonObject first = paheRequest(client, releaseUrl(hostUrl(), showSession, 1), m_headers).toJsonObject();
    if (first.isEmpty()) return {};

    QVector<Episode> episodes = episodesOf(first);
    if (countOnly) {
        reportedTotal = first.value("total").toInt(-1);
        if (reportedTotal >= 0) return episodes;
    }

    const int currentPage = first.value("current_page").toInt(first.value("currentPage").toInt(1));
    const int lastPage    = first.value("last_page").toInt(first.value("lastPage").toInt(currentPage));

    constexpr int kPagesPerBatch = 8;
    for (int start = 2; start <= lastPage && !client->isCancelled(); start += kPagesPerBatch) {
        const int end = std::min(lastPage, start + kPagesPerBatch - 1);
        QList<QFuture<QVector<Episode>>> jobs;
        jobs.reserve(end - start + 1);
        for (int page = start; page <= end; ++page) {
            jobs.push_back(QtConcurrent::run([worker = *client, headers = m_headers, url = releaseUrl(hostUrl(), showSession, page)]() mutable {
                if (worker.isCancelled()) return QVector<Episode>{};
                const QJsonObject root = paheRequest(&worker, url, headers).toJsonObject();
                if (worker.isCancelled()) return QVector<Episode>{};
                if (itemsOf(root).isEmpty())
                    throw AppException(QObject::tr("AnimePahe sent an empty page of episodes. Try again later."), "AnimePahe");
                return episodesOf(root);
            }));
        }
        for (QFuture<QVector<Episode>> &job : jobs) {
            job.waitForFinished();
            if (client->isCancelled()) break;
            episodes += job.result();
        }
    }
    return episodes;
}

int AnimePahe::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    int reportedTotal = -1;
    QVector<Episode> episodes = fetchEpisodes(client, show.link, parts.testFlag(CountOnly), reportedTotal);
    if (parts.testFlag(CountOnly))
        return reportedTotal >= 0 ? reportedTotal : int(episodes.size());

    if (parts.testFlag(Episodes)) {
        std::sort(episodes.begin(), episodes.end(),
                  [](const Episode &a, const Episode &b) { return a.number < b.number; });
        for (const Episode &episode : std::as_const(episodes)) {
            show.addEpisode(0, float(episode.number),
                            QStringLiteral("/play/%1/%2").arg(show.link, episode.session), QString());
            if (const auto added = show.playlist()->last()) {
                added->thumbnail = episode.snapshot;
                const QDateTime created = QDateTime::fromString(episode.createdAt, QStringLiteral("yyyy-MM-dd HH:mm:ss"));
                if (created.isValid()) added->airedAt = created.toSecsSinceEpoch();
            }
        }
    }

    if (parts.testFlag(Details)) {
        QString page;
        try {
            page = paheRequest(client, hostUrl() + "anime/" + show.link, m_headers).body;
        } catch (const AppException &e) {
            // with the episodes in hand, a summary page that fails costs only the summary
            if (episodes.isEmpty()) throw;
            e.log("Sources");
        }
        const Html doc(page);
        if (doc) {
            show.description = Html::fromPlainText(doc.selectFirst("//div[contains(@class,'anime-summary')]").text().simplified());

            const auto cover = doc.selectFirst("//div[contains(@class,'anime-poster')]//img");
            show.coverUrl = cover.attr("data-src");
            if (show.coverUrl.isEmpty()) show.coverUrl = cover.attr("src");
            if (!show.coverUrl.isEmpty()) show.coverAspect = 0;

            show.status = doc.selectFirst("//div[contains(@class,'anime-info')]"
                                          "//p[strong[contains(text(),'Status:')]]//a").text().simplified();
            for (const Html::Node &genre : doc.select("//div[contains(@class,'anime-genre')]//li"))
                show.genres.push_back(genre.text().simplified());

            const auto panel = doc.selectFirst("//div[contains(@class,'col-sm-4') and contains(@class,'anime-info')]");
            if (panel) {
                // Synonyms and Japanese make one Names row
                QStringList names;
                for (const auto &[label, key] : kInfoLabels) {
                    QString line = panel.selectFirst(
                        QStringLiteral(".//p[strong[contains(text(),'%1')]]").arg(QLatin1String(label))).text().simplified();
                    const QString value = line.mid(line.indexOf(QLatin1Char(':')) + 1).trimmed();
                    if (qstrcmp(key, "names") != 0) show.addFact(key, value);
                    else if (!value.isEmpty()) names << value;
                }
                show.addFact("names", names.join(QStringLiteral(", ")));
                QString aired = panel.selectFirst(".//p[strong[contains(text(),'Aired')]]").text().simplified();
                if (!aired.isEmpty()) show.releaseDate = isoDates(aired.remove("Aired:").simplified());
                if (const QString links = externalLinksHtml(panel); !links.isEmpty()) {
                    if (!show.description.isEmpty()) show.description += "<br><br>";
                    show.description += links;
                }
            }
            show.related = related(doc, show.link);
        }
    }
    return int(episodes.size());
}

// relations then recommendations, each a card whose links all lead to the show
QList<RelatedShow> AnimePahe::related(const Html &doc, const QString &link) {
    QList<RelatedShow> shows;
    QHash<QString, qsizetype> seen;
    for (const Html::Node &anchor : doc.select("//div[contains(@class,'anime-relation') or contains(@class,'anime-recommendation')]"
                                               "//a[contains(@href,'/anime/')]")) {
        const QString session = anchor.attr("href").section(QStringLiteral("/anime/"), 1).section(QLatin1Char('/'), 0, 0)
                                    .section(QLatin1Char('?'), 0, 0);
        if (session.isEmpty() || session == link) continue;
        if (!seen.contains(session)) {
            seen.insert(session, shows.size());
            shows.append({{}, session, {}, {}});
        }
        RelatedShow &show = shows[seen.value(session)];
        if (show.title.isEmpty()) show.title = anchor.attr("title").isEmpty() ? anchor.text().simplified() : anchor.attr("title");
        if (const auto image = anchor.selectFirst(".//img"); image && show.cover.isEmpty())
            show.cover = image.attr("data-src").isEmpty() ? image.attr("src") : image.attr("data-src");
    }
    shows.removeIf([](const RelatedShow &show) { return show.title.isEmpty(); });
    return shows;
}

QList<VideoServer> AnimePahe::loadServers(Client *client, const PlaylistItem *episode) const {
    const QString path = episode->link.startsWith('/') ? episode->link.mid(1) : episode->link;
    const Html doc = paheRequest(client, hostUrl() + path, m_headers).toHtml();
    if (!doc) return {};

    QList<VideoServer> servers;
    for (const Html::Node &button : doc.select("//div[@id='resolutionMenu']//button")) {
        QString kwik = button.attr("data-src");
        if (kwik.isEmpty()) continue;
        if (kwik.startsWith("//")) kwik = "https:" + kwik;
        else if (kwik.startsWith('/')) kwik = "https://kwik.cx" + kwik;
        servers.emplaceBack("Kwik " + button.text().simplified(), kwik);
    }
    return servers;
}

Source AnimePahe::extractSource(Client *client, VideoServer server) {
    Source info;
    const QMap<QString, QString> headers{{"User-Agent", kFirefoxUserAgent}, {"Referer", hostUrl()}};

    static const QRegularExpression sourceRe(QStringLiteral(R"(const source='([^']+)')"));
    const auto match = sourceRe.match(Js::unpack(paheRequest(client, server.link, headers).body));
    if (!match.hasMatch()) return info;

    static const QString kKwikReferer = QStringLiteral("https://kwik.cx/");
    const QString url = match.captured(1);
    HlsProxy *proxy = HlsProxy::instance();
    const bool isHls = url.endsWith(".m3u8", Qt::CaseInsensitive);
    info.videos.emplaceBack(QUrl(proxy && isHls ? proxy->playlistUrl(url, kKwikReferer) : url), server.name);
    info.addHeader("Referer", kKwikReferer);
    info.addHeader("User-Agent", kFirefoxUserAgent);
    return info;
}
