#include "library/trackers/tracker.h"
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <algorithm>

// a remote id is kind/number as in Simkl's addresses, such as anime/38636 or movies/53536
namespace {
constexpr const char *kApi = "https://api.simkl.com";
const QString kAgent = QStringLiteral(APP_NAME "/" APP_VERSION);

QMap<QString, QString> headers(const QString &token = {}) {
    QMap<QString, QString> headers{{"Content-Type", "application/json"}, {"User-Agent", kAgent}};
    if (!token.isEmpty()) headers.insert("Authorization", QStringLiteral("Bearer ") + token);
    return headers;
}

QJsonArray numbers(int from, int to) {
    QJsonArray out;
    for (int n = from; n <= to; ++n) out.append(QJsonObject{{"number", n}});
    return out;
}

bool taken(const Client::Response &response) { return response.code >= 200 && response.code < 300; }
}

Simkl::Simkl(QObject *parent) : CodeTracker(parent) { loadToken(); }

QString Simkl::address(const QString &path, const QString &query) const {
    return Tracker::api(kApi) + path + QStringLiteral("?client_id=%1&app-name=" APP_NAME "&app-version=" APP_VERSION).arg(clientId())
         + query;
}

Client::Response Simkl::send(Client &client, const QString &path, const QJsonDocument &body, const QString &token,
                             const QString &query) {
    QMutexLocker lock(&m_sending);
    client.sleep(int(std::clamp<qint64>(m_nextPost - QDateTime::currentMSecsSinceEpoch(), 0, postGapMs)));
    const auto response = client.post(address(path, query), body.toJson(QJsonDocument::Compact), headers(token));
    m_nextPost = QDateTime::currentMSecsSinceEpoch() + postGapMs;
    return response;
}

Client::Response Simkl::askForCode(Client &client, const QString &clientId) {
    // without the scope the sign-in may only read, and says so nowhere
    return client.post(Tracker::api(kApi) + QStringLiteral("/oauth2/device"),
                       {{"client_id", clientId}, {"scope", "media:read media:write"}}, {{"User-Agent", kAgent}});
}

Client::Response Simkl::askForToken(Client &client, const QString &clientId, const QString &deviceCode) {
    return client.post(Tracker::api(kApi) + QStringLiteral("/oauth2/token"),
                       {{"client_id", clientId}, {"device_code", deviceCode},
                        {"grant_type", "urn:ietf:params:oauth:grant-type:device_code"}}, {{"User-Agent", kAgent}});
}

Tracker::Grant Simkl::refreshGrant(Client *client, const QString &refreshToken) {
    return grantOf(client->post(Tracker::api(kApi) + QStringLiteral("/oauth2/token"),
                                {{"client_id", clientId()}, {"refresh_token", refreshToken},
                                 {"grant_type", "refresh_token"}}, {{"User-Agent", kAgent}}).toJsonObject());
}

void Simkl::fetchViewer() {
    lookUpAccount([this](Client &client) {
        const QString token = tokenToCheck(&client);
        return client.get(address(QStringLiteral("/users/settings")), headers(token))
            .toJsonObject().value("user").toObject().value("name").toString();
    });
}

QList<Tracker::Result> Simkl::search(Client *client, const QString &query) {
    const auto response = client->withSession(QStringLiteral("simkl"))
        .get(address(QStringLiteral("/search/all"), QStringLiteral("&limit=20&extended=full")), headers(freshToken(client)),
             {{"q", query}});

    QList<Result> results;
    for (const QJsonValue &value : response.toJsonArray()) {
        const QJsonObject node = value.toObject();
        const QString kind = node.value("endpoint_type").toString();
        const int id = node.value("ids").toObject().value("simkl_id").toInt();
        if (id <= 0 || kind.isEmpty()) continue;
        Result result;
        result.remoteId = kind + QLatin1Char('/') + QString::number(id);
        result.title = node.value("title").toString();
        for (const char *key : {"title_en", "title_romaji"})
            if (const QString other = node.value(QLatin1String(key)).toString(); !other.isEmpty() && other != result.title)
                result.otherTitles << other;
        if (const QString poster = node.value("poster").toString(); !poster.isEmpty())
            result.cover = QStringLiteral("https://wsrv.nl/?url=https://simkl.in/posters/%1_m.webp&q=90").arg(poster);
        result.episodes = node.value("ep_count").toInt();
        if (const int year = node.value("year").toInt(); year > 0) result.year = QString::number(year);
        // anime are not told apart, a film among them either
        if (kind != QLatin1String("anime")) result.film = kind == QLatin1String("movies");
        results.append(result);
    }
    return results;
}

// a rating comes only with the list of all of them, read again once the site says one changed
std::optional<double> Simkl::scoreOf(Client &client, const QString &token, const QString &kind, int id) {
    const bool tv = kind == QLatin1String("tv");
    const auto times = client.get(address(QStringLiteral("/sync/activities")), headers(token));
    if (!taken(times)) return std::nullopt;
    const QString changed = times.toJsonObject().value(tv ? QStringLiteral("tv_shows") : kind).toObject()
                                .value("rated_at").toString();
    QMutexLocker lock(&m_ratingsMutex);
    Ratings &known = m_ratings[kind];
    if (known.changed != changed) {
        const QString list = tv ? QStringLiteral("shows") : kind;
        const auto rated = client.get(address(QStringLiteral("/sync/ratings/%1/1,2,3,4,5,6,7,8,9,10").arg(list)), headers(token));
        if (!taken(rated)) return std::nullopt;
        known = {changed, {}};
        for (const QJsonValue &row : rated.toJsonObject().value(list).toArray()) {
            const QJsonObject title = row[kind == QLatin1String("movies") ? u"movie" : u"show"].toObject();
            known.scores.insert(title.value("ids").toObject().value("simkl").toInt(), row["user_rating"].toDouble());
        }
    }
    return known.scores.value(id);
}

Tracker::Entry Simkl::entryFor(Client *client, const QString &remoteId) {
    Entry entry;
    entry.remoteId = remoteId;
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken(entry, unanswered);
    Client session = client->withSession(QStringLiteral("simkl"));
    const QString kind = remoteId.section(QLatin1Char('/'), 0, 0);
    const int id = remoteId.section(QLatin1Char('/'), 1).toInt();

    const auto response = send(session, QStringLiteral("/sync/watched"),
                               QJsonDocument(QJsonArray{QJsonObject{{"ids", QJsonObject{{"simkl", id}}}}}), token,
                               QStringLiteral("&extended=counters"));
    const QJsonObject mine = response.toJsonArray().at(0).toObject();
    if (mine.value("simkl").toInt() != id) return failed(entry, session);
    const std::optional<double> score = scoreOf(session, token, kind, id);
    if (!score) return failed(entry, session);
    // the site asks for no token here, so its cache can answer
    const QJsonObject title = session.get(address(QLatin1Char('/') + remoteId), headers()).toJsonObject();
    if (title.isEmpty()) return failed(entry, session);

    entry.valid = true;
    entry.title = title.value("title").toString();
    entry.siteUrl = QStringLiteral("https://simkl.com/") + remoteId;
    entry.status = entry.remoteStatus = mine.value("list").toString();
    entry.onList = !entry.status.isEmpty();
    entry.score = entry.remoteScore = *score;
    if (kind == QLatin1String("movies")) {
        entry.film = true;
        entry.total = 1;
        entry.progress = entry.status == QLatin1String("completed") ? 1 : 0;
    } else {
        // the total counts every season, so finishing the first does not complete the show
        entry.total = mine.value("episodes_total").toInt(title.value("total_episodes").toInt());
        QMap<int, std::pair<int, int>> seasons;
        for (const QJsonValue &season : mine.value("seasons").toArray())
            if (const int number = season["number"].toInt(); number > 0)
                seasons.insert(number, {season["episodes_total"].toInt(), season["episodes_watched"].toInt()});
        if (kind == QLatin1String("tv")) {
            for (auto it = seasons.cbegin(); it != seasons.cend(); ++it) {
                entry.seasons.resize(it.key());
                entry.seasons.last() = it->first;
                if (it->second > 0) entry.progress = numberIn(entry, {it->second, it.key(), it->second});
            }
            if (listed(entry) > 0) entry.total = listed(entry);
        } else {
            entry.progress = seasons.value(1).second;
        }
    }
    entry.remoteProgress = entry.progress;
    return entry;
}

Client::Response Simkl::say(Client &client, const QString &token, const QString &remoteId, const char *path, QJsonObject item) {
    item["ids"] = QJsonObject{{"simkl", remoteId.section(QLatin1Char('/'), 1).toInt()}};
    // anime is sent among the shows too
    const bool movie = remoteId.startsWith(QLatin1String("movies/"));
    return send(client, QLatin1String(path), QJsonDocument(QJsonObject{{movie ? "movies" : "shows", QJsonArray{item}}}), token);
}

QString Simkl::remove(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    Client session = client->withSession(QStringLiteral("simkl"));
    if (entry.remoteScore > 0 && !taken(say(session, token, entry.remoteId, "/sync/ratings/remove", {}))) return session.lastError();
    // without its episodes it leaves the lists as well
    return taken(say(session, token, entry.remoteId, "/sync/history/remove", {})) ? QString() : session.lastError();
}

QString Simkl::update(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    Client session = client->withSession(QStringLiteral("simkl"));
    const bool movie = entry.remoteId.startsWith(QLatin1String("movies/"));
    const auto say = [&](const char *path, const QJsonObject &item) { return Simkl::say(session, token, entry.remoteId, path, item); };

    const bool moved = !entry.status.isEmpty() && entry.status != entry.remoteStatus;
    const bool finished = moved && entry.status == QLatin1String("completed");
    bool scored = qRound(entry.score) != qRound(entry.remoteScore);
    const auto within = [&](int from, int to) -> std::optional<QJsonObject> {
        if (entry.seasons.isEmpty()) return QJsonObject{{"episodes", numbers(from, to)}};
        QJsonArray seasons;
        for (int n = from; n <= to;) {
            const auto [season, number] = seasonOf(entry.seasons, n);
            if (season == 0) return std::nullopt;
            const int last = qMin(entry.seasons.at(season - 1), number + to - n);
            seasons.append(QJsonObject{{"number", season}, {"episodes", numbers(number, last)}});
            n += last - number + 1;
        }
        return QJsonObject{{"seasons", seasons}};
    };
    const QString unlisted = tr("%1 does not list those episodes.").arg(name());
    // without its episodes this would take the whole show off the list
    if (!movie && entry.progress < entry.remoteProgress) {
        const auto gone = within(entry.progress + 1, entry.remoteProgress);
        if (!gone) return unlisted;
        if (!taken(say("/sync/history/remove", *gone))) return session.lastError();
    }
    if (finished || (!movie && entry.progress > entry.remoteProgress)) {
        // the status alone marks every episode there is
        const bool whole = finished && entry.from == 0;
        const auto seen = whole ? QJsonObject{} : within(qMax(entry.remoteProgress + 1, entry.from), entry.progress);
        if (!seen) return unlisted;
        QJsonObject item = *seen;
        if (!entry.status.isEmpty()) item["status"] = entry.status;
        if (scored && entry.score > 0) {
            item["rating"] = int(qRound(entry.score));
            scored = false;
        }
        const auto response = say("/sync/history", item);
        if (!taken(response)) return session.lastError();
        for (const QJsonValue &missing : response.toJsonObject().value("not_found").toObject())
            if (!missing.toArray().isEmpty()) return unlisted;
    } else if (moved && !taken(say("/sync/add-to-list", {{"to", entry.status}}))) {
        return session.lastError();
    }
    if (!scored) return {};
    const auto rated = entry.score > 0 ? say("/sync/ratings", {{"rating", int(qRound(entry.score))}})
                                       : say("/sync/ratings/remove", {});
    return taken(rated) ? QString() : session.lastError();
}
