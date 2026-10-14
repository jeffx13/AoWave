#include "providers/sites/pstream.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "providers/showdata.h"
#include "net/hlsproxy.h"
#include <QDate>
#include <QJsonArray>
#include <QtConcurrent/QtConcurrentRun>

namespace {

constexpr const char *kTmdb   = "https://api.themoviedb.org/3";
constexpr const char *kImage  = "https://image.tmdb.org/t/p/w500";
constexpr const char *kSubs   = "https://sub.vdrk.site/v1";
constexpr int kAppendLimit    = 19;   // TMDB caps append_to_response at 20

// the site's resolvers; each stream host wants its own player's origin
struct Backend { const char *name, *base, *origin; };
constexpr Backend kBackends[] = {
    {"Rock", "https://rock.raccoonunbutteredbagel.zip", "https://vidrock.to"},
    {"Ly",   "https://ly.raccoonunbutteredbagel.zip",   "https://vidly.pro"},
};

bool splitLink(const QString &link, QString &kind, QString &id) {
    const auto parts = link.split('/', Qt::SkipEmptyParts);
    if (parts.size() < 2) return false;
    kind = parts[0];
    id   = parts[1];
    return kind == QLatin1String("movie") || kind == QLatin1String("tv");
}

QString trimIndex(const QString &label) {
    QString base = label;
    while (!base.isEmpty() && base.back().isDigit()) base.chop(1);
    return base.trimmed();
}

}

PStream::PStream(QObject *parent) : Provider(parent) {
    m_headers = {
        {"Origin",  "https://aether.st"},
        {"Referer", "https://aether.st/"},
        {"Accept",  "application/json"},
    };
    m_token = Settings::instance().value(
        "pstream/token",
        "eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI1YjEwYWNhZDFhNjY3ZTQwMDEyMGVjMTc1ZDBjZTFmZCIsIm5iZiI6"
        "MTcyNDk1Mjg3MC45NDA4NDcsInN1YiI6IjY2ZDBhOTgyODQ1OWYzM2FmMjBmYjdkNSIsInNjb3BlcyI6WyJh"
        "cGlfcmVhZCJdLCJ2ZXJzaW9uIjoxfQ.ScGHs1VZTLGpUKWPG7EA-2T29OPcqW_qpJjKL5Yhrjc").toString();
}

QJsonObject PStream::tmdb(Client *client, const QString &path, QMap<QString, QString> params) const {
    params.insert("language", "en-US");
    auto headers = m_headers;
    headers["Authorization"] = "Bearer " + m_token;
    return client->get(kTmdb + path, headers, params).toJsonObject();
}

QList<ShowData> PStream::collect(const QJsonArray &results, const QString &kind, int showType) const {
    QList<ShowData> shows;
    shows.reserve(results.size());
    for (const auto &v : results) {
        const auto r = v.toObject();
        const int id = r["id"].toInt();
        if (id <= 0) continue;
        const QString title = kind == QLatin1String("movie") ? r["title"].toString()
                                                             : r["name"].toString();
        if (title.isEmpty()) continue;
        const QString poster = r["poster_path"].toString();
        const QString date = (kind == QLatin1String("movie") ? r["release_date"].toString()
                                                             : r["first_air_date"].toString());
        shows.emplaceBack(title, QStringLiteral("%1/%2").arg(kind, QString::number(id)),
                          poster.isEmpty() ? QString() : kImage + poster, const_cast<PStream *>(this),
                          date.left(4), showType);
    }
    return shows;
}

QList<ShowData> PStream::search(Client *client, const QString &query, int page, int typeIndex) {
    const QString kind = typeIndex == 0 ? "movie" : "tv";
    auto json = tmdb(client, "/search/" + kind, {{"query", query},
                                                 {"include_adult", "false"},
                                                 {"page", QString::number(page)}});
    return collect(json["results"].toArray(), kind,
                   typeIndex == 0 ? ShowData::Movie : ShowData::TvSeries);
}

QList<ShowData> PStream::popular(Client *client, int page, int typeIndex) {
    const QString kind = typeIndex == 0 ? "movie" : "tv";
    auto json = tmdb(client, QStringLiteral("/%1/popular").arg(kind),
                     {{"page", QString::number(page)}});
    return collect(json["results"].toArray(), kind,
                   typeIndex == 0 ? ShowData::Movie : ShowData::TvSeries);
}

QList<ShowData> PStream::latest(Client *client, int page, int typeIndex) {
    return filtered(client, QString(), page, typeIndex, {}, true);
}

QString PStream::showUrl(const QString &link) const {
    QString kind, id;
    return splitLink(link, kind, id) ? QStringLiteral("https://aether.st/media/tmdb-%1-%2").arg(kind, id) : QString();
}

QString PStream::tmdbRef(const QString &showLink) const {
    QString kind, id;
    return splitLink(showLink, kind, id) ? kind + QLatin1Char('/') + id : QString();
}

QVariantMap PStream::filterOptions(Client *client, int typeIndex) {
    const bool movie = typeIndex == 0;
    QVariantList genres, years;
    const QJsonArray list = tmdb(client, movie ? "/genre/movie/list" : "/genre/tv/list")["genres"].toArray();
    for (const QJsonValue &genre : list)
        genres.append(filterOption(QString::number(genre["id"].toInt()), genre["name"].toString()));
    for (int year = QDate::currentDate().year() + 1; year >= 1950; --year)
        years.append(filterOption(QString::number(year), QString::number(year)));
    QVariantMap options{{"genre", genres}, {"year", years}};
    if (!movie) options.insert("status", statusOptions({"airing", "finished"}));
    return options;
}

QList<ShowData> PStream::filtered(Client *client, const QString & , int page, int typeIndex,
                                  const QVariantMap &filters, bool latest) {
    const bool movie = typeIndex == 0;
    const QString kind = movie ? "movie" : "tv";
    const QString dated = movie ? "primary_release_date" : "first_air_date";
    QMap<QString, QString> params{{"include_adult", "false"}, {"page", QString::number(page)}};
    if (latest) {
        params["sort_by"] = dated + ".desc";
        params[dated + ".lte"] = QDate::currentDate().toString(Qt::ISODate);
        params["vote_count.gte"] = "10";
    } else {
        params["sort_by"] = "popularity.desc";
    }
    if (const QString genre = filters.value("genre").toString(); !genre.isEmpty()) params["with_genres"] = genre;
    if (const QString year = filters.value("year").toString(); !year.isEmpty())
        params[movie ? "primary_release_year" : "first_air_date_year"] = year;
    if (const QString status = filters.value("status").toString(); !status.isEmpty())
        params["with_status"] = status == "airing" ? "0" : "3|4";
    return collect(tmdb(client, "/discover/" + kind, params)["results"].toArray(), kind,
                   movie ? ShowData::Movie : ShowData::TvSeries);
}

int PStream::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    QString kind, id;
    if (!splitLink(show.link, kind, id)) return 0;
    const bool isMovie = (kind == QLatin1String("movie"));

    auto json = tmdb(client, QStringLiteral("/%1/%2").arg(kind, id),
                     {{"append_to_response", "external_ids"}});
    if (json.isEmpty()) return 0;

    if (isMovie) {
        if (parts.testFlag(Details)) {
            show.description = json["overview"].toString();
            show.releaseDate = json["release_date"].toString();
            show.status      = json["status"].toString();
            show.score       = QString::number(json["vote_average"].toDouble(), 'f', 1);
            show.views       = QString::number(qRound(json["popularity"].toDouble()));
            const auto runtime = json["runtime"].toInt();
            if (runtime > 0) show.updateTime = QStringLiteral("%1 min").arg(runtime);
            for (const auto &g : json["genres"].toArray())
                show.genres.append(g.toObject()["name"].toString());
        }
        if (parts.testFlag(CountOnly)) return 1;
        if (parts.testFlag(Episodes))
            show.addEpisode(0, 1, show.link, json["title"].toString());
        return 1;
    }

    if (parts.testFlag(Details)) {
        show.description = json["overview"].toString();
        show.releaseDate = json["first_air_date"].toString();
        show.status      = json["status"].toString();
        show.score       = QString::number(json["vote_average"].toDouble(), 'f', 1);
        show.views       = QString::number(qRound(json["popularity"].toDouble()));
        show.updateTime  = json["last_air_date"].toString();
        for (const auto &g : json["genres"].toArray())
            show.genres.append(g.toObject()["name"].toString());
    }

    // TMDB lists announced episodes too, so the last aired one cuts the list and the count alike
    const QJsonValue lastAired = json.value("last_episode_to_air");
    const int cutSeason = lastAired.isObject() ? lastAired["season_number"].toInt() : 1;
    const int cutEpisode = lastAired.isObject() ? lastAired["episode_number"].toInt() : 0;
    // one last aired as a special says nothing about the regular seasons
    const bool cut = cutSeason > 0;
    const auto aired = [&](int season, int episode) {
        return !cut || season < cutSeason || (season == cutSeason && episode <= cutEpisode);
    };
    int total = cut ? cutEpisode : json["number_of_episodes"].toInt();
    QList<int> seasons;
    for (const auto &v : json["seasons"].toArray()) {
        const int n = v.toObject()["season_number"].toInt(-1);
        if (n <= 0 || (cut && n > cutSeason)) continue;
        seasons.append(n);
        if (cut && n < cutSeason) total += v.toObject()["episode_count"].toInt();
    }
    if (!parts.testFlag(Episodes)) return total;

    std::sort(seasons.begin(), seasons.end());

    int count = 0;
    for (int i = 0; i < seasons.size(); i += kAppendLimit) {
        QStringList batch;
        for (int j = i; j < qMin(i + kAppendLimit, int(seasons.size())); ++j)
            batch << QStringLiteral("season/%1").arg(seasons[j]);
        auto bundle = tmdb(client, QStringLiteral("/tv/%1").arg(id),
                           {{"append_to_response", batch.join(',')}});
        for (const QString &key : std::as_const(batch)) {
            const auto episodes = bundle[key].toObject()["episodes"].toArray();
            for (const auto &v : episodes) {
                const auto e = v.toObject();
                const int sn = e["season_number"].toInt();
                const int en = e["episode_number"].toInt();
                if (en <= 0 || !aired(sn, en)) continue;
                show.addEpisode(sn, float(en),
                                QStringLiteral("tv/%1/%2/%3").arg(id).arg(sn).arg(en),
                                e["name"].toString());
                if (const auto added = show.playlist()->last()) {
                    if (const QString still = e["still_path"].toString(); !still.isEmpty())
                        added->thumbnail = QStringLiteral("https://image.tmdb.org/t/p/w300") + still;
                    const QDate airDate = QDate::fromString(e["air_date"].toString(), Qt::ISODate);
                    if (airDate.isValid()) added->airedAt = airDate.startOfDay().toSecsSinceEpoch();
                }
                ++count;
            }
        }
    }
    if (count == 0 && total == 0 && !client->isCancelled()) client->setLastError(tr("No episodes have aired yet."));
    return count > 0 ? count : total;
}

QList<VideoServer> PStream::loadServers(Client * , const PlaylistItem *episode) const {
    QList<VideoServer> servers;
    for (const Backend &backend : kBackends) servers.emplaceBack(backend.name, episode->link);
    return servers;
}

Source PStream::extractSource(Client *client, VideoServer server) {
    Source source;

    QString kind, id;
    if (!splitLink(server.link, kind, id)) return source;
    const auto backend = std::find_if(std::begin(kBackends), std::end(kBackends),
                                      [&server](const Backend &b) { return server.name == QLatin1String(b.name); });
    if (backend == std::end(kBackends)) return source;
    const auto parts = server.link.split('/', Qt::SkipEmptyParts);
    const bool isMovie = (kind == QLatin1String("movie"));
    const QString suffix = isMovie ? QString()
                                   : QStringLiteral("/%1/%2").arg(parts.value(2), parts.value(3));

    const QString subsUrl = QStringLiteral("%1/%2/%3%4").arg(kSubs, kind, id, suffix);
    auto subsJob = QtConcurrent::run([this, subClient = *client, subsUrl]() mutable {
        return subClient.get(subsUrl, m_headers).toJsonArray();
    });

    const auto response = client->get(QStringLiteral("%1/%2/%3%4").arg(QLatin1String(backend->base), kind, id, suffix),
                                      m_headers);
    const QJsonObject json = response.toJsonObject();
    const QString stream = json["stream"].toString();
    if (stream.isEmpty()) {
        subsJob.waitForFinished();
        if (client->isCancelled()) return source;
        logWarn() << "Sources" << name() + QLatin1Char(':') << backend->name << "has no stream for" << server.link
                  << response.code << response.errorBody.left(120);
        if (response.code > 0 && response.code < 500 && response.code != 429)
            throw AppException(tr("P-Stream does not carry this episode. Try another provider."), name());
        throw AppException(tr("P-Stream did not respond. Try again in a minute."), name());
    }

    const QString origin = QLatin1String(backend->origin);
    source.addHeader("Origin", origin);
    source.addHeader("Referer", origin + '/');

    QString playUrl = stream;
    if (QUrl(stream).path().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive))
        if (HlsProxy *proxy = HlsProxy::instance())
            playUrl = proxy->playlistUrl(stream, origin + '/', origin);
    source.videos.emplaceBack(QUrl(playUrl), json["title"].toString());

    const QJsonArray subs = subsJob.result();
    QSet<QString> languages;
    for (const auto &v : subs) {
        const auto s = v.toObject();
        const QString file = s["file"].toString();
        const QString label = s["label"].toString();
        if (file.isEmpty() || label.isEmpty()) continue;
        const QString base = trimIndex(label);
        if (base.isEmpty() || languages.contains(base)) continue;
        languages.insert(base);
        source.subtitles.emplaceBack(QUrl(file), base, base == QLatin1String("English") ? "en" : "");
    }

    logInfo() << "Sources" << name() + QLatin1Char(':') << "Extracted" << source.videos.size() << "video,"
           << source.subtitles.size() << "subtitle tracks";
    return source;
}
