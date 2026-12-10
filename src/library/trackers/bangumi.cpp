#include "library/trackers/tracker.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrl>
#include <algorithm>

namespace {
constexpr const char *kApi = "https://api.bgm.tv";

QMap<QString, QString> headers(const QString &token) {
    QMap<QString, QString> headers{{"Content-Type", "application/json"}, {"User-Agent", APP_NAME "/" APP_VERSION}};
    if (!token.isEmpty()) headers.insert("Authorization", QStringLiteral("Bearer ") + token);
    return headers;
}

QByteArray json(const QJsonObject &object) { return QJsonDocument(object).toJson(QJsonDocument::Compact); }

QJsonObject self(Client &client, const QString &token) {
    return client.get(Tracker::api(kApi) + QStringLiteral("/v0/me"), headers(token)).toJsonObject();
}

QString nameOf(const QJsonObject &user) {
    const QString name = user.value("nickname").toString();
    return name.isEmpty() ? user.value("username").toString() : name;
}

QString titleOf(const QJsonObject &subject) {
    const QString chinese = subject.value("name_cn").toString();
    return chinese.isEmpty() ? subject.value("name").toString() : chinese;
}

int episodesOf(const QJsonObject &subject) {
    const int counted = subject.value("eps").toInt();
    return counted > 0 ? counted : subject.value("total_episodes").toInt();
}

bool taken(const Client::Response &response) { return response.code >= 200 && response.code < 300; }
}

Bangumi::Bangumi(QObject *parent) : Tracker(parent) { loadToken(); }

void Bangumi::signIn(const QString &, const QString &secret) {
    signInBy([key = secret.trimmed()](Client &client, QString &name) {
        name = nameOf(self(client, key));
        return name.isEmpty() ? Grant{} : Grant{key, {}, 0};
    }, tr("Bangumi refused the access token."));
}

void Bangumi::fetchViewer() {
    lookUpAccount([this](Client &client) { return nameOf(self(client, accessToken())); });
}

QList<Tracker::Result> Bangumi::search(Client *client, const QString &query) {
    // 2 is anime, 6 series with real actors
    const QJsonObject wanted{{"keyword", query}, {"sort", "match"},
                             {"filter", QJsonObject{{"type", QJsonArray{2, 6}}}}};
    const auto response = client->withSession(QStringLiteral("bangumi"))
        .post(Tracker::api(kApi) + QStringLiteral("/v0/search/subjects?limit=20"), json(wanted), headers(accessToken()));

    QList<Result> results;
    for (const QJsonValue &row : response.toJsonObject().value("data").toArray()) {
        const QJsonObject subject = row.toObject();
        Result result;
        result.remoteId = QString::number(subject.value("id").toInt());
        result.title = titleOf(subject);
        if (const QString original = subject.value("name").toString(); original != result.title) result.otherTitles << original;
        result.cover = subject.value("images").toObject().value("common").toString();
        result.episodes = episodesOf(subject);
        result.year = subject.value("date").toString().left(4);
        results.append(result);
    }
    return results;
}

QList<Tracker::Season> Bangumi::seasonsWith(Client *client, const QString &remoteId) {
    Client session = client->withSession(QStringLiteral("bangumi"));
    const QMap<QString, QString> asking = headers(accessToken());
    QList<Season> seasons;
    QStringList ids{remoteId};
    for (qsizetype i = 0; i < ids.size() && ids.size() < 30; ++i) {
        const auto answer = session.get(Tracker::api(kApi) + QStringLiteral("/v0/subjects/") + ids.at(i), asking);
        const QJsonObject subject = answer.toJsonObject();
        const auto beside = session.get(Tracker::api(kApi) + QStringLiteral("/v0/subjects/%1/subjects").arg(ids.at(i)), asking);
        if (subject.isEmpty() || !taken(beside)) return {};
        for (const QJsonValue &other : beside.toJsonArray()) {
            const QString how = other["relation"].toString(), id = QString::number(other["id"].toInt());
            if (other["type"].toInt() == 2 && (how == QStringLiteral("续集") || how == QStringLiteral("前传")) && !ids.contains(id)) ids << id;
        }
        const QString platform = subject.value("platform").toString();
        Season season;
        season.id = ids.at(i);
        season.title = titleOf(subject);
        season.names = {season.title, subject.value("name").toString()};
        season.counts = platform != QStringLiteral("剧场版") && platform != QLatin1String("OVA");
        season.episodes = episodesOf(subject);
        season.began = QDate::fromString(subject.value("date").toString(), Qt::ISODate);
        // the site does not say which is still on, and most come weekly
        season.running = season.episodes == 0 || season.began.addDays(7 * season.episodes + 30) > QDate::currentDate();
        seasons << season;
    }
    std::ranges::stable_sort(seasons, [](const Season &a, const Season &b) {
        return a.began.isValid() && (!b.began.isValid() || a.began < b.began);
    });
    return seasons;
}

Tracker::Entry Bangumi::entryFor(Client *client, const QString &remoteId) {
    Entry entry;
    entry.remoteId = remoteId;
    const QString token = accessToken();
    if (token.isEmpty()) return signInAgain(entry);
    Client session = client->withSession(QStringLiteral("bangumi"));
    const QString user = userOf(token, [&] { return self(session, token).value("username").toString(); });
    if (user.isEmpty()) return failed(entry, session);

    const auto response = session.get(Tracker::api(kApi) + QStringLiteral("/v0/users/%1/collections/%2")
                                          .arg(QString::fromLatin1(QUrl::toPercentEncoding(user)), remoteId), headers(token));
    const QJsonObject mine = response.toJsonObject();
    // a 404 means on none of the lists, so only the subject itself names the show
    const QJsonObject subject = response.code != 404 ? mine.value("subject").toObject()
        : session.get(Tracker::api(kApi) + QStringLiteral("/v0/subjects/") + remoteId, headers(token)).toJsonObject();
    if (subject.isEmpty()) return failed(entry, session);

    entry.valid = true;
    entry.title = titleOf(subject);
    entry.total = episodesOf(subject);
    entry.siteUrl = QStringLiteral("https://bgm.tv/subject/") + remoteId;
    if (mine.isEmpty()) return entry;
    entry.onList = true;
    entry.status = entry.remoteStatus = QString::number(mine.value("type").toInt());
    entry.score = entry.remoteScore = mine.value("rate").toInt();
    entry.progress = entry.remoteProgress = mine.value("ep_status").toInt();
    entry.notes = mine.value("comment").toString();
    return entry;
}

QString Bangumi::update(Client *client, const Entry &entry) {
    const QString token = accessToken();
    if (token.isEmpty()) return signInAgain({}).error;
    Client session = client->withSession(QStringLiteral("bangumi"));
    const QString path = Tracker::api(kApi) + QStringLiteral("/v0/users/-/collections/") + entry.remoteId;

    // first, since the site marks episodes only of a show on a list
    QJsonObject row{{"rate", int(qRound(entry.score))}, {"comment", entry.notes}};
    if (!entry.status.isEmpty()) row["type"] = entry.status.toInt();
    if (!taken(session.post(path, json(row), headers(token)))) return session.lastError();
    if (entry.progress == entry.remoteProgress) return {};

    const bool more = entry.progress > entry.remoteProgress;
    constexpr int kSeen = 2, kNone = 0;
    QJsonArray change;
    for (int at = 0, total = 1; at < total;) {
        const auto page = session.get(path + QStringLiteral("/episodes"), headers(token),
                                      {{"episode_type", "0"}, {"limit", "1000"}, {"offset", QString::number(at)}});
        const QJsonArray rows = page.toJsonObject().value("data").toArray();
        if (!taken(page)) return session.lastError();
        if (rows.isEmpty()) break;
        at += int(rows.size());
        total = page.toJsonObject().value("total").toInt();
        for (const QJsonValue &one : rows) {
            const QJsonObject episode = one["episode"].toObject();
            // its place in this show, else the one in the series
            double number = episode.value("ep").toDouble();
            if (number <= 0) number = episode.value("sort").toDouble();
            const bool seen = one["type"].toInt() == kSeen;
            if (more ? !seen && number <= entry.progress : seen && number > entry.progress) change.append(episode.value("id"));
        }
    }
    if (change.isEmpty()) return more ? tr("%1 does not list those episodes.").arg(name()) : QString();
    const auto marked = session.patch(path + QStringLiteral("/episodes"),
                                      json({{"episode_id", change}, {"type", more ? kSeen : kNone}}), headers(token));
    return taken(marked) ? QString() : session.lastError();
}
