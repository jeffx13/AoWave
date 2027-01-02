#include "library/trackers/tracker.h"
#include <QJsonDocument>
#include "app/logger.h"
#include "app/settings.h"
#include "app/mainwindow.h"
#include <QDateTime>
#include <QDesktopServices>
#include <QJsonArray>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QUrl>
#include <QUrlQuery>

namespace {
constexpr const char *kApi = "https://api.myanimelist.net/v2";

QString randomVerifier() {
    static const char alphabet[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~";
    QString out;
    for (int i = 0; i < 64; ++i)
        out.append(QLatin1Char(alphabet[QRandomGenerator::system()->bounded(int(sizeof(alphabet)) - 1)]));
    return out;
}
}

Mal::Mal(QObject *parent) : Tracker(parent) { loadToken(); }

void Mal::authenticate() {
    if (!canAuthenticate()) {
        MainWindow::instance().reportError(registrationHint(), name());
        return;
    }
    // MAL supports PKCE only with code_challenge_method=plain; S256 fails
    m_verifier = randomVerifier();

    LoopbackAuth *loopback = LoopbackAuth::start(this, m_pendingAuth, kRedirectPort, name());
    if (!loopback) return;

    connect(loopback, &LoopbackAuth::codeReceived, this, [this, loopback](const QString &code) {
        loopback->deleteLater();
        const QString verifier = m_verifier;
        runInBackground([this, code, verifier, id = clientId(), secret = clientSecret()](const CancelToken &cancel) {
            Client client(cancel);
            QMap<QString, QString> form{
                {"client_id", id},
                {"grant_type", "authorization_code"},
                {"code", code},
                {"code_verifier", verifier},
                {"redirect_uri", QStringLiteral("http://127.0.0.1:%1").arg(kRedirectPort)},
            };
            // an app of MyAnimeList's web type has a secret, which its token endpoint then asks for
            if (!secret.isEmpty()) form.insert("client_secret", secret);
            const auto response = client.post(QStringLiteral("https://myanimelist.net/v1/oauth2/token"), form);
            const Grant grant = grantOf(response.toJsonObject());
            if (grant.token.isEmpty()) {
                const QJsonObject error = QJsonDocument::fromJson(response.errorBody.toUtf8()).object();
                const QString why = error.value("message").toString(error.value("error").toString());
                QMetaObject::invokeMethod(this, [this, why, status = response.code]() {
                    logWarn() << "Sync" << name() + QLatin1Char(':') << "token exchange failed:" << status << why;
                    MainWindow::instance().reportError(
                        tr("MyAnimeList refused the sign-in%1\n\n%2")
                            .arg(why.isEmpty() ? QString() : QStringLiteral(": ") + why,
                                 registrationHint()),
                        name());
                }, Qt::QueuedConnection);
                return;
            }
            QMetaObject::invokeMethod(this, [this, grant]() {
                storeToken(grant);
                fetchViewer();
            }, Qt::QueuedConnection);
        });
    });
    QDesktopServices::openUrl(QUrl(
        QStringLiteral("https://myanimelist.net/v1/oauth2/authorize?response_type=code"
                       "&client_id=%1&code_challenge=%2&code_challenge_method=plain"
                       "&redirect_uri=http://127.0.0.1:%3&state=%4")
            .arg(clientId(), m_verifier).arg(kRedirectPort).arg(loopback->state())));
}

void Mal::fetchViewer() {
    lookUpAccount([this](Client &client) {
        const QString token = tokenToCheck(&client);
        return client.get(Tracker::api(kApi) + QStringLiteral("/users/@me"),
                          {{"Authorization", QStringLiteral("Bearer ") + token}}, {{"fields", "name"}})
            .toJsonObject().value("name").toString();
    });
}

Tracker::Grant Mal::refreshGrant(Client *client, const QString &refreshToken) {
    QMap<QString, QString> form{
        {"client_id", clientId()},
        {"grant_type", "refresh_token"},
        {"refresh_token", refreshToken},
    };
    if (const QString secret = clientSecret(); !secret.isEmpty()) form.insert("client_secret", secret);
    return grantOf(client->post(QStringLiteral("https://myanimelist.net/v1/oauth2/token"), form).toJsonObject());
}

QList<Tracker::Result> Mal::search(Client *client, const QString &query) {
    const QString token = freshToken(client);
    if (token.isEmpty()) return {};
    const auto response = client->withSession(QStringLiteral("mal"))
        .get(Tracker::api(kApi) + QStringLiteral("/anime"),
             {{"Authorization", QStringLiteral("Bearer ") + token}},
             {{"q", query}, {"limit", "20"}, {"fields", "num_episodes,start_date,start_season,main_picture,alternative_titles"}});

    QList<Result> results;
    for (const QJsonValue &value : response.toJsonObject().value("data").toArray()) {
        const QJsonObject node = value.toObject().value("node").toObject();
        Result result;
        result.remoteId = QString::number(node.value("id").toInt());
        result.title = node.value("title").toString();
        const QJsonObject alternative = node.value("alternative_titles").toObject();
        result.otherTitles << alternative.value("en").toString() << alternative.value("ja").toString();
        result.otherTitles.removeAll(QString());
        result.cover = node.value("main_picture").toObject().value("medium").toString();
        result.episodes = node.value("num_episodes").toInt();
        int year = node.value("start_date").toString().left(4).toInt();
        if (year <= 0) year = node.value("start_season").toObject().value("year").toInt();
        if (year > 0) result.year = QString::number(year);
        results.append(result);
    }
    return results;
}

QList<Tracker::Season> Mal::seasonsWith(Client *client, const QString &remoteId) {
    auto *aniList = qobject_cast<AniList *>(TrackerList::byName(QStringLiteral("AniList")));
    QList<Season> seasons;
    if (!aniList) return seasons;
    for (Season season : aniList->seasonsWith(client, "idMal", remoteId)) {
        season.id = season.malId;
        season.read = false;
        season.status.clear();
        season.score = season.progress = 0;
        if (!season.id.isEmpty()) seasons << season;
    }
    return seasons;
}

Tracker::Entry Mal::entryFor(Client *client, const QString &remoteId) {
    Entry entry;
    entry.remoteId = remoteId;
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken(entry, unanswered);
    const auto response = client->withSession(QStringLiteral("mal"))
        .get(Tracker::api(kApi) + QStringLiteral("/anime/") + remoteId,
             {{"Authorization", QStringLiteral("Bearer ") + token}},
             {{"fields", "title,alternative_titles,num_episodes,my_list_status{status,is_rewatching,score,num_episodes_watched,"
                         "num_times_rewatched,start_date,finish_date,comments}"}});
    const QJsonObject anime = response.toJsonObject();
    if (anime.isEmpty()) return failed(entry, *client);
    entry.valid = true;
    entry.title = anime.value("title").toString();
    entry.original = anime.value("alternative_titles").toObject().value("ja").toString();
    entry.siteUrl = QStringLiteral("https://myanimelist.net/anime/") + remoteId;
    entry.total = anime.value("num_episodes").toInt();
    const QJsonObject status = anime.value("my_list_status").toObject();
    if (status.isEmpty()) return entry;
    entry.onList = true;
    entry.status = status.value("is_rewatching").toBool() ? QLatin1String(kRewatching) : status.value("status").toString();
    entry.score = status.value("score").toDouble();
    entry.progress = entry.remoteProgress = status.value("num_episodes_watched").toInt();
    entry.repeat = status.value("num_times_rewatched").toInt();
    entry.started = status.value("start_date").toString();
    entry.finished = status.value("finish_date").toString();
    entry.notes = status.value("comments").toString();
    return entry;
}

QString Mal::remove(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    Client session = client->withSession(QStringLiteral("mal"));
    const auto response = session.erase(Tracker::api(kApi) + QStringLiteral("/anime/") + entry.remoteId + QStringLiteral("/my_list_status"),
                                        {{"Authorization", QStringLiteral("Bearer ") + token}});
    // a 404 means it is on no list
    return (response.code >= 200 && response.code < 300) || response.code == 404 ? QString() : session.lastError();
}

// read as num_episodes_watched, written as num_watched_episodes
QString Mal::update(Client *client, const Entry &entry) {
    bool unanswered = false;
    const QString token = freshToken(client, &unanswered);
    if (token.isEmpty()) return noToken({}, unanswered).error;
    const bool again = entry.status == QLatin1String(kRewatching);
    QMap<QString, QString> form{
        {"status", again ? QStringLiteral("completed") : entry.status},
        {"is_rewatching", again ? QStringLiteral("true") : QStringLiteral("false")},
        {"score", QString::number(qRound(entry.score))},
        {"num_watched_episodes", QString::number(entry.progress)},
        {"num_times_rewatched", QString::number(entry.repeat)},
        {"comments", entry.notes},
    };
    if (!entry.started.isEmpty()) form["start_date"] = entry.started;
    if (!entry.finished.isEmpty()) form["finish_date"] = entry.finished;
    Client session = client->withSession(QStringLiteral("mal"));
    const auto response = session.put(Tracker::api(kApi) + QStringLiteral("/anime/") + entry.remoteId
                                          + QStringLiteral("/my_list_status"), form,
                                      {{"Authorization", QStringLiteral("Bearer ") + token}});
    if (response.code >= 200 && response.code < 300) return {};
    const QJsonObject error = QJsonDocument::fromJson(response.errorBody.toUtf8()).object();
    const QString message = error.value("message").toString(error.value("error").toString());
    return message.isEmpty() ? session.lastError() : message;
}
