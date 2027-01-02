#include "library/trackers/tracker.h"
#include <QJsonDocument>
#include <QDateTime>
#include <QJsonArray>
#include <QMap>
#include <QJsonObject>
#include <algorithm>
#include <optional>

// a remote id is a show's number alone or movies/ and a film's, since the two number on their own
namespace {
constexpr const char *kApi = "https://api.trakt.tv";
constexpr const char *kAuth = "https://auth.trakt.tv";

// Trakt asks each app to name itself and may refuse one that does not
const QMap<QString, QString> kJson{{"Content-Type", "application/json"}, {"User-Agent", APP_NAME "/" APP_VERSION}};

QMap<QString, QString> apiHeaders(const QString &clientId, const QString &token = {}) {
    QMap<QString, QString> headers = kJson;
    headers.insert("trakt-api-version", "2");
    headers.insert("trakt-api-key", clientId);
    if (!token.isEmpty()) headers.insert("Authorization", QStringLiteral("Bearer ") + token);
    return headers;
}

QByteArray json(const QJsonObject &object) { return QJsonDocument(object).toJson(QJsonDocument::Compact); }

struct Title {
    explicit Title(const QString &remoteId) : film(remoteId.startsWith(QLatin1String("movies/"))), id(remoteId.section(QLatin1Char('/'), -1).toInt()) {}
    const bool film;
    const int id;
    QString kind() const { return film ? QStringLiteral("movies") : QStringLiteral("shows"); }
    QString page() const { return QStringLiteral("/%1/%2").arg(kind()).arg(id); }
    QJsonObject ids() const { return {{"ids", QJsonObject{{"trakt", id}}}}; }
    QByteArray body(const QJsonObject &item) const { return json({{kind(), QJsonArray{item}}}); }
};

QList<Tracker::Result> resultsOf(const Client::Response &response) {
    QList<Tracker::Result> results;
    for (const QJsonValue &hit : response.toJsonArray()) {
        const QString type = hit["type"].toString();
        const QJsonObject node = hit[type].toObject();
        const int id = node.value("ids").toObject().value("trakt").toInt();
        if (id <= 0 || (type != QLatin1String("movie") && type != QLatin1String("show"))) continue;
        Tracker::Result result;
        result.film = type == QLatin1String("movie");
        result.remoteId = (*result.film ? QStringLiteral("movies/") : QString()) + QString::number(id);
        result.title = node.value("title").toString();
        if (const int year = node.value("year").toInt(); year > 0) result.year = QString::number(year);
        results.append(result);
    }
    return results;
}

bool taken(const Client::Response &response) { return response.code >= 200 && response.code < 300; }
}

Trakt::Trakt(QObject *parent) : CodeTracker(parent) { loadToken(); }

Client::Response Trakt::askForCode(Client &client, const QString &clientId) {
    return client.post(Tracker::api(kAuth) + QStringLiteral("/oauth/device/code"), json({{"client_id", clientId}}), kJson);
}

Client::Response Trakt::askForToken(Client &client, const QString &clientId, const QString &deviceCode) {
    return client.post(Tracker::api(kAuth) + QStringLiteral("/oauth/device/token"),
                       json({{"code", deviceCode}, {"client_id", clientId}}), kJson);
}

QList<Tracker::Result> Trakt::search(Client *client, const QString &query) {
    return resultsOf(client->withSession(QStringLiteral("trakt"))
        .get(Tracker::api(kApi) + QStringLiteral("/search/movie,show"), apiHeaders(clientId()), {{"query", query}, {"limit", "30"}}));
}

QString Trakt::byTmdb(Client *client, const QString &tmdb) {
    const QString type = tmdb.startsWith(QLatin1String("movie/")) ? QStringLiteral("movie") : QStringLiteral("show");
    const auto found = resultsOf(client->withSession(QStringLiteral("trakt"))
        .get(Tracker::api(kApi) + QStringLiteral("/search/tmdb/") + tmdb.section(QLatin1Char('/'), 1), apiHeaders(clientId()), {{"type", type}}));
    return found.isEmpty() ? QString() : found.first().remoteId;
}

void Trakt::fetchViewer() {
    lookUpAccount([this](Client &client) {
        const QString token = tokenToCheck(&client);
        return client.get(Tracker::api(kApi) + QStringLiteral("/users/settings"), apiHeaders(clientId(), token))
            .toJsonObject().value("user").toObject().value("username").toString();
    });
}

Tracker::Grant Trakt::refreshGrant(Client *client, const QString &refreshToken) {
    const QByteArray body = json({{"refresh_token", refreshToken}, {"client_id", clientId()},
                                  {"grant_type", "refresh_token"}, {"redirect_uri", kRedirectUri}});
    return grantOf(client->post(Tracker::api(kAuth) + QStringLiteral("/oauth/token"), body, kJson).toJsonObject());
}

Tracker::Entry Trakt::entryFor(Client *client, const QString &remoteId) {
    Entry entry;
    entry.remoteId = remoteId;
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken(entry, unanswered);

    const QMap<QString, QString> auth = apiHeaders(clientId(), token);
    Client session = client->withSession(QStringLiteral("trakt"));
    const Title title(remoteId);
    entry.film = title.film;

    // an unanswered list reads as nothing watched, so the next push would add plays again
    bool answered = true;
    const auto read = [&](const QString &path, const auto &take) {
        for (int page = 1, pages = 1; answered && page <= pages; ++page) {
            const auto response = session.get(Tracker::api(kApi) + path, auth,
                                              {{"page", QString::number(page)}, {"limit", "250"}});
            const QJsonDocument rows = response.toJson();
            // a connection lost on the way leaves a 200 without its list
            answered = response.code == 200 && rows.isArray();
            pages = response.header("X-Pagination-Page-Count").toInt();
            for (const QJsonValue &row : rows.array())
                if (take(row.toObject())) return;
        }
    };
    const auto isWanted = [&](const QJsonObject &row) {
        const QJsonObject node = row.value(title.film ? "movie" : "show").toObject();
        if (node.value("ids").toObject().value("trakt").toInt() != title.id) return false;
        entry.title = node.value("title").toString();
        entry.onList = true;
        return true;
    };
    if (title.film) {
        entry.total = 1;
    } else {
        // counted through its seasons, the specials (0) left out
        const auto cut = session.get(Tracker::api(kApi) + title.page() + QStringLiteral("/seasons"), auth, {{"extended", "episodes"}});
        answered = cut.code == 200 && cut.toJson().isArray();
        for (const QJsonValue &season : cut.toJsonArray()) {
            const int number = season["number"].toInt();
            if (number < 1) continue;
            if (entry.seasons.size() < number) {
                entry.seasons.resize(number);
                entry.numbers.resize(number);
            }
            QList<int> &own = entry.numbers[number - 1];
            for (const QJsonValue &episode : season["episodes"].toArray())
                if (const int n = episode["number"].toInt(); n > 0) own << n;
            std::ranges::sort(own);
            entry.seasons[number - 1] = int(own.size());
        }
        entry.total = listed(entry);
    }
    // the list of all watched leaves the episodes out, a show's progress those without an air date
    read(QStringLiteral("/sync/history") + title.page(), [&](const QJsonObject &row) {
        if (title.film) {
            entry.progress = isWanted(row) ? 1 : 0;
            return true;
        }
        const QJsonObject episode = row.value("episode").toObject();
        const int season = episode.value("season").toInt();
        const int number = int(entry.numbers.value(season - 1).indexOf(episode.value("number").toInt())) + 1;
        if (isWanted(row) && number > 0) entry.progress = qMax(entry.progress, numberIn(entry, {number, season, number}));
        return false;
    });
    if (entry.onList) entry.status = title.film ? QStringLiteral("completed") : QStringLiteral("watching");
    else read(QStringLiteral("/sync/watchlist/") + title.kind(), [&](const QJsonObject &row) {
        if (!isWanted(row)) return false;
        entry.status = QStringLiteral("watchlist");
        return true;
    });
    entry.remoteProgress = entry.progress;
    entry.remoteStatus = entry.status;
    read(QStringLiteral("/sync/ratings/") + title.kind(), [&](const QJsonObject &row) {
        if (!isWanted(row)) return false;
        entry.score = entry.remoteScore = row.value("rating").toDouble();
        return true;
    });
    if (answered && entry.title.isEmpty()) {
        entry.title = session.get(Tracker::api(kApi) + title.page(), auth)
                          .toJsonObject().value("title").toString();
        answered = !entry.title.isEmpty();
    }
    entry.valid = answered;
    entry.siteUrl = QStringLiteral("https://app.trakt.tv") + title.page();
    return answered ? entry : failed(entry, session);
}

QString Trakt::update(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    const bool lowered = entry.progress < entry.remoteProgress;
    if (entry.status == QLatin1String("watching") && entry.progress <= 0 && (lowered || entry.remoteStatus != entry.status))
        return tr("%1 lists a show as watching once an episode is watched. Set Episodes too.").arg(name());
    const QMap<QString, QString> headers = apiHeaders(clientId(), token);
    Client session = client->withSession(QStringLiteral("trakt"));
    const Title title(entry.remoteId);
    const auto send = [&](const char *path, const QJsonObject &item) {
        return session.post(Tracker::api(kApi) + QLatin1String(path), title.body(item), headers);
    };
    const QString unlisted = tr("%1 does not list those episodes.").arg(name());

    // a film has the one play
    const auto within = [&](int from, int to) -> std::optional<QJsonObject> {
        QJsonObject item = title.ids();
        if (title.film) return item;
        QMap<int, QJsonArray> episodes;
        for (int n = from; n <= to; ++n) {
            const auto [season, at] = seasonOf(entry.seasons, n);
            const int number = entry.numbers.value(season - 1).value(at - 1);
            if (number == 0) return std::nullopt;
            episodes[season].append(QJsonObject{{"number", number}});
        }
        QJsonArray seasons;
        for (auto it = episodes.cbegin(); it != episodes.cend(); ++it) seasons.append(QJsonObject{{"number", it.key()}, {"episodes", it.value()}});
        item["seasons"] = seasons;
        return item;
    };
    if (lowered) {
        const auto gone = within(entry.progress + 1, entry.remoteProgress);
        if (!gone) return unlisted;
        const auto response = send("/sync/history/remove", *gone);
        if (!taken(response)) return session.lastError();
        if (response.toJsonObject().value("deleted").toObject().value(title.film ? "movies" : "episodes").toInt() < 1) return unlisted;
    }

    // episodes set on a planned show are plays, which make it a watched one
    const bool queued = entry.status == QLatin1String("watchlist") && entry.progress <= entry.remoteProgress;
    QJsonObject seen = title.ids();
    int posted = 0;
    if (!title.film && !lowered && entry.status == QLatin1String("completed") && entry.from == 0) {
        // only episodes without a play, since a show posted whole plays the watched ones again
        const auto watched = session.get(Tracker::api(kApi) + title.page() + QStringLiteral("/progress/watched"), headers);
        if (watched.code != 200 || !watched.toJson().isObject())
            return session.lastError().isEmpty() ? tr("%1 did not respond.").arg(name()) : session.lastError();
        QJsonArray seasons;
        for (const QJsonValue &season : watched.toJsonObject().value("seasons").toArray()) {
            QJsonArray episodes;
            for (const QJsonValue &episode : season["episodes"].toArray())
                if (!episode["completed"].toBool()) episodes.append(QJsonObject{{"number", episode["number"]}});
            if (episodes.isEmpty()) continue;
            seasons.append(QJsonObject{{"number", season["number"]}, {"episodes", episodes}});
            posted += int(episodes.size());
        }
        seen["seasons"] = seasons;
    } else if (const int from = qMax(entry.remoteProgress + 1, entry.from); !queued && from <= entry.progress) {
        const auto added = within(from, entry.progress);
        if (!added) return unlisted;
        seen = *added;
        posted = entry.progress - from + 1;
    }
    if (posted > 0) {
        const auto response = send("/sync/history", seen);
        if (!taken(response)) return session.lastError();
        // a 201 also lists episodes Trakt does not have under not_found, or may just count fewer
        if (response.toJsonObject().value("added").toObject().value(title.film ? "movies" : "episodes").toInt() < posted) return unlisted;
    } else if (queued && (lowered || entry.remoteStatus != entry.status) && !taken(send("/sync/watchlist", title.ids()))) {
        return session.lastError();
    }

    // a rating posted again would move its date to now
    if (qRound(entry.score) == qRound(entry.remoteScore)) return {};
    QJsonObject rating = title.ids();
    if (entry.score > 0) rating["rating"] = int(qRound(entry.score));
    return taken(send(entry.score > 0 ? "/sync/ratings" : "/sync/ratings/remove", rating)) ? QString() : session.lastError();
}

QString Trakt::remove(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    Client session = client->withSession(QStringLiteral("trakt"));
    const Title title(entry.remoteId);
    // without seasons it takes every play; a watched show can stand on the watchlist as well
    for (const char *path : {"/sync/history/remove", "/sync/watchlist/remove", "/sync/ratings/remove"})
        if (!taken(session.post(Tracker::api(kApi) + QLatin1String(path), title.body(title.ids()), apiHeaders(clientId(), token))))
            return session.lastError();
    return {};
}
