#include "library/trackers/tracker.h"
#include <QJsonDocument>
#include <QDateTime>
#include <QJsonArray>
#include <QMap>
#include <QJsonObject>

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
    const auto response = client->withSession(QStringLiteral("trakt"))
        .get(Tracker::api(kApi) + QStringLiteral("/search/show"), apiHeaders(clientId()),
             {{"query", query}, {"limit", "20"}});

    QList<Result> results;
    for (const QJsonValue &value : response.toJsonArray()) {
        const QJsonObject hit = value.toObject();
        const QJsonObject node = hit.value("show").toObject();
        if (node.isEmpty()) continue;
        Result result;
        result.remoteId = QString::number(node.value("ids").toObject().value("trakt").toInt());
        result.title = node.value("title").toString();
        const int year = node.value("year").toInt();
        if (year > 0) result.year = QString::number(year);
        results.append(result);
    }
    return results;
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
    const auto response = client->post(Tracker::api(kAuth) + QStringLiteral("/oauth/token"), body, kJson);
    const QJsonObject json = response.toJsonObject();
    return {json.value("access_token").toString(), json.value("refresh_token").toString(),
            QDateTime::currentSecsSinceEpoch() + json.value("expires_in").toInt()};
}

Tracker::Entry Trakt::entryFor(Client *client, const QString &remoteId) {
    Entry entry;
    entry.remoteId = remoteId;
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken(entry, unanswered);

    const QMap<QString, QString> auth = apiHeaders(clientId(), token);
    Client session = client->withSession(QStringLiteral("trakt"));
    const int wanted = remoteId.toInt();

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
        const QJsonObject show = row.value("show").toObject();
        if (show.value("ids").toObject().value("trakt").toInt() != wanted) return false;
        entry.title = show.value("title").toString();
        entry.onList = true;
        return true;
    };
    // the numbers run through its seasons, the specials (0) left out
    const auto cut = session.get(Tracker::api(kApi) + QStringLiteral("/shows/%1/seasons").arg(remoteId), auth, {{"extended", "full"}});
    answered = cut.code == 200 && cut.toJson().isArray();
    for (const QJsonValue &season : cut.toJsonArray()) {
        const int number = season["number"].toInt();
        if (number < 1) continue;
        if (entry.seasons.size() < number) entry.seasons.resize(number);
        entry.seasons[number - 1] = season["episode_count"].toInt();
    }
    entry.total = listed(entry);
    // the list of all watched leaves the episodes out, a show's progress those without an air date
    read(QStringLiteral("/sync/history/shows/") + remoteId, [&](const QJsonObject &row) {
        const QJsonObject episode = row.value("episode").toObject();
        const int season = episode.value("season").toInt(), number = episode.value("number").toInt();
        if (isWanted(row) && season > 0 && season <= entry.seasons.size())
            entry.progress = qMax(entry.progress, numberIn(entry, {number, season, number}));
        return false;
    });
    if (entry.onList) entry.status = QStringLiteral("watching");
    else read(QStringLiteral("/sync/watchlist/shows"), [&](const QJsonObject &row) {
        if (!isWanted(row)) return false;
        entry.status = QStringLiteral("watchlist");
        return true;
    });
    entry.remoteProgress = entry.progress;
    entry.remoteStatus = entry.status;
    read(QStringLiteral("/sync/ratings/shows"), [&](const QJsonObject &row) {
        if (!isWanted(row)) return false;
        entry.score = entry.remoteScore = row.value("rating").toDouble();
        return true;
    });
    // on none of the lists, so only the show itself names it
    if (answered && entry.title.isEmpty()) {
        entry.title = session.get(Tracker::api(kApi) + QStringLiteral("/shows/") + remoteId, auth)
                          .toJsonObject().value("title").toString();
        answered = !entry.title.isEmpty();
    }
    entry.valid = answered;
    entry.siteUrl = QStringLiteral("https://trakt.tv/shows/") + remoteId;
    return answered ? entry : failed(entry, session);
}

QString Trakt::update(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    // history and ratings are only added here, so such an edit would seem saved and be lost
    if (entry.progress < entry.remoteProgress || (entry.score <= 0 && entry.remoteScore > 0))
        return tr("%1 cannot lower progress or clear a score.").arg(name());
    // Trakt keeps no such status, only the plays that make one
    if (entry.status == QLatin1String("watching") && entry.remoteStatus != entry.status && entry.progress <= 0)
        return tr("%1 lists a show as watching once an episode is watched. Set Episodes too.").arg(name());
    const QMap<QString, QString> headers = apiHeaders(clientId(), token);
    Client session = client->withSession(QStringLiteral("trakt"));

    QJsonObject show{{"ids", QJsonObject{{"trakt", entry.remoteId.toInt()}}}};
    // episodes set on a planned show are plays, which make it a watched one
    const bool queued = entry.status == QLatin1String("watchlist") && entry.progress <= entry.remoteProgress;
    QJsonArray seasons;
    int posted = 0;
    const auto addSeason = [&](int number, const QJsonArray &episodes) {
        if (episodes.isEmpty()) return;
        seasons.append(QJsonObject{{"number", number}, {"episodes", episodes}});
        posted += episodes.size();
    };
    if (entry.status == QLatin1String("completed") && entry.from == 0) {
        // only episodes without a play, since a show posted whole plays the watched ones again
        const auto watched = session.get(Tracker::api(kApi) + QStringLiteral("/shows/%1/progress/watched").arg(entry.remoteId), headers);
        if (watched.code != 200 || !watched.toJson().isObject())
            return session.lastError().isEmpty() ? tr("%1 did not respond.").arg(name()) : session.lastError();
        for (const QJsonValue &season : watched.toJsonObject().value("seasons").toArray()) {
            QJsonArray episodes;
            for (const QJsonValue &episode : season["episodes"].toArray())
                if (!episode["completed"].toBool()) episodes.append(QJsonObject{{"number", episode["number"]}});
            addSeason(season["number"].toInt(), episodes);
        }
    } else if (!queued) {
        QMap<int, QJsonArray> episodes;
        for (int n = qMax(entry.remoteProgress + 1, entry.from); n <= entry.progress; ++n) {
            const auto [season, number] = seasonOf(entry.seasons, n);
            if (season == 0) return tr("%1 does not list those episodes.").arg(name());
            episodes[season].append(QJsonObject{{"number", number}});
        }
        for (auto it = episodes.cbegin(); it != episodes.cend(); ++it) addSeason(it.key(), it.value());
    }
    if (!seasons.isEmpty()) show["seasons"] = seasons;
    if (queued || posted > 0) {
        const auto response = session.post(
            Tracker::api(kApi) + (queued ? QStringLiteral("/sync/watchlist") : QStringLiteral("/sync/history")),
            json({{"shows", QJsonArray{show}}}), headers);
        if (response.code < 200 || response.code >= 300) return session.lastError();
        // a 201 also lists episodes Trakt does not have under not_found, or may just count fewer
        if (response.toJsonObject().value("added").toObject().value("episodes").toInt() < posted)
            return tr("%1 does not list those episodes.").arg(name());
    }

    // a rating posted again would move its date to now
    if (entry.score > 0 && qRound(entry.score) != qRound(entry.remoteScore)) {
        const QJsonObject rating{{"rating", int(qRound(entry.score))},
                                 {"ids", QJsonObject{{"trakt", entry.remoteId.toInt()}}}};
        const auto rated = session.post(Tracker::api(kApi) + QStringLiteral("/sync/ratings"),
                                        json({{"shows", QJsonArray{rating}}}), headers);
        if (rated.code < 200 || rated.code >= 300) return session.lastError();
    }
    return {};
}
