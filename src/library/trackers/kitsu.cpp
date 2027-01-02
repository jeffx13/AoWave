#include "library/trackers/tracker.h"
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

namespace {
constexpr const char *kApi = "https://kitsu.app/api/edge";
constexpr const char *kAuth = "https://kitsu.app/api/oauth";
// a browser's name gets Cloudflare's check here, the app's own does not
const QString kAgent = QStringLiteral(APP_NAME "/" APP_VERSION);

QMap<QString, QString> headers(const QString &token) {
    const QString type = QStringLiteral("application/vnd.api+json");
    QMap<QString, QString> headers{{"Accept", type}, {"Content-Type", type}, {"User-Agent", kAgent}};
    if (!token.isEmpty()) headers.insert("Authorization", QStringLiteral("Bearer ") + token);
    return headers;
}

QJsonObject self(Client &client, const QString &token) {
    return client.get(Tracker::api(kApi) + QStringLiteral("/users"), headers(token),
                      {{"filter[self]", "true"}, {"fields[users]", "name"}})
        .toJsonObject().value("data").toArray().at(0).toObject();
}

QString nameOf(const QJsonObject &user) { return user.value("attributes").toObject().value("name").toString(); }

QString day(const QJsonValue &moment) {
    const QDateTime at = QDateTime::fromString(moment.toString(), Qt::ISODateWithMs);
    return at.isValid() ? at.toLocalTime().toString(u"yyyy-MM-dd") : QString();
}
// noon stays the same day in nearly every time zone
QJsonValue moment(const QString &day) {
    // a year or a month alone begins with its first day
    return day.isEmpty() ? QJsonValue() : day + QStringLiteral("-01-01").right(10 - day.size()) + QStringLiteral("T12:00:00.000Z");
}
}

Kitsu::Kitsu(QObject *parent) : Tracker(parent) { loadToken(); }

Tracker::Grant Kitsu::grantFor(Client &client, const QMap<QString, QString> &form) {
    return grantOf(client.post(Tracker::api(kAuth) + QStringLiteral("/token"), form, {{"User-Agent", kAgent}}).toJsonObject());
}

void Kitsu::signIn(const QString &account, const QString &secret) {
    signInBy([this, account, secret](Client &client, QString &name) {
        const Grant grant = grantFor(client, {{"grant_type", "password"}, {"username", account}, {"password", secret}});
        if (!grant.token.isEmpty()) name = nameOf(self(client, grant.token));
        return grant;
    }, tr("Kitsu refused the sign-in. Check the e-mail and password."));
}

Tracker::Grant Kitsu::refreshGrant(Client *client, const QString &refreshToken) {
    return grantFor(*client, {{"grant_type", "refresh_token"}, {"refresh_token", refreshToken}});
}

void Kitsu::fetchViewer() {
    lookUpAccount([this](Client &client) { return nameOf(self(client, tokenToCheck(&client))); });
}

QList<Tracker::Result> Kitsu::search(Client *client, const QString &query) {
    const auto response = client->withSession(QStringLiteral("kitsu"))
        .get(Tracker::api(kApi) + QStringLiteral("/anime"), headers(freshToken(client)),
             {{"filter[text]", query}, {"page[limit]", "20"},
              {"fields[anime]", "canonicalTitle,titles,posterImage,episodeCount,startDate"}});

    QList<Result> results;
    for (const QJsonValue &row : response.toJsonObject().value("data").toArray()) {
        const QJsonObject node = row["attributes"].toObject();
        Result result;
        result.remoteId = row["id"].toString();
        result.title = node.value("canonicalTitle").toString();
        for (const QJsonValue &title : node.value("titles").toObject())
            if (const QString other = title.toString(); !other.isEmpty() && other != result.title) result.otherTitles << other;
        result.cover = node.value("posterImage").toObject().value("small").toString();
        result.episodes = node.value("episodeCount").toInt();
        result.year = node.value("startDate").toString().left(4);
        results.append(result);
    }
    return results;
}

Tracker::Entry Kitsu::entryFor(Client *client, const QString &remoteId) {
    Entry entry;
    entry.remoteId = remoteId;
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken(entry, unanswered);
    Client session = client->withSession(QStringLiteral("kitsu"));
    const QString user = userOf(token, [&] { return self(session, token).value("id").toString(); });
    if (user.isEmpty()) return failed(entry, session);

    const QString fields = QStringLiteral("canonicalTitle,episodeCount");
    const auto response = session.get(Tracker::api(kApi) + QStringLiteral("/library-entries"), headers(token),
                                      {{"filter[userId]", user}, {"filter[animeId]", remoteId},
                                       {"include", "anime"}, {"fields[anime]", fields}});
    const QJsonObject json = response.toJsonObject();
    if (response.code != 200 || !json.value("data").isArray()) return failed(entry, session);
    const QJsonObject row = json.value("data").toArray().at(0).toObject();
    const QJsonObject anime = !row.isEmpty() ? json.value("included").toArray().at(0).toObject()
        : session.get(Tracker::api(kApi) + QStringLiteral("/anime/") + remoteId, headers(token), {{"fields[anime]", fields}})
              .toJsonObject().value("data").toObject();
    if (anime.isEmpty()) return failed(entry, session);

    entry.valid = true;
    entry.title = anime.value("attributes").toObject().value("canonicalTitle").toString();
    entry.total = anime.value("attributes").toObject().value("episodeCount").toInt();
    entry.siteUrl = QStringLiteral("https://kitsu.app/anime/") + remoteId;
    if (row.isEmpty()) return entry;

    const QJsonObject mine = row.value("attributes").toObject();
    entry.onList = true;
    entry.listId = row.value("id").toString();
    entry.status = entry.remoteStatus = mine.value("reconsuming").toBool() ? QLatin1String(kRewatching)
                                                                           : mine.value("status").toString();
    entry.score = entry.remoteScore = mine.value("ratingTwenty").toInt() / 2.0;
    entry.progress = entry.remoteProgress = mine.value("progress").toInt();
    entry.repeat = mine.value("reconsumeCount").toInt();
    entry.started = day(mine.value("startedAt"));
    entry.finished = day(mine.value("finishedAt"));
    entry.notes = mine.value("notes").toString();
    return entry;
}

QString Kitsu::remove(Client *client, const Entry &entry) {
    if (entry.listId.isEmpty()) return {};
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    Client session = client->withSession(QStringLiteral("kitsu"));
    const auto response = session.erase(Tracker::api(kApi) + QStringLiteral("/library-entries/") + entry.listId, headers(token));
    return (response.code >= 200 && response.code < 300) || response.code == 404 ? QString() : session.lastError();
}

QString Kitsu::update(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    Client session = client->withSession(QStringLiteral("kitsu"));

    const bool again = entry.status == QLatin1String(kRewatching);
    QJsonObject data{{"type", "libraryEntries"}, {"attributes", QJsonObject{
        {"status", again ? QStringLiteral("current") : entry.status}, {"progress", entry.progress},
        {"ratingTwenty", entry.score > 0 ? QJsonValue(qBound(2, qRound(entry.score * 2), 20)) : QJsonValue()},
        {"reconsuming", again}, {"reconsumeCount", entry.repeat}, {"notes", entry.notes},
        {"startedAt", moment(entry.started)}, {"finishedAt", moment(entry.finished)}}}};
    const QString path = Tracker::api(kApi) + QStringLiteral("/library-entries");
    const auto body = [&] { return QJsonDocument(QJsonObject{{"data", data}}).toJson(QJsonDocument::Compact); };
    Client::Response response;
    if (entry.listId.isEmpty()) {
        const QString user = userOf(token, [&] { return self(session, token).value("id").toString(); });
        const auto to = [](const char *type, const QString &id) {
            return QJsonObject{{"data", QJsonObject{{"type", type}, {"id", id}}}};
        };
        data["relationships"] = QJsonObject{{"user", to("users", user)}, {"media", to("anime", entry.remoteId)}};
        response = session.post(path, body(), headers(token));
    } else {
        data["id"] = entry.listId;
        response = session.patch(path + QLatin1Char('/') + entry.listId, body(), headers(token));
    }
    return response.code >= 200 && response.code < 300 ? QString() : session.lastError();
}
