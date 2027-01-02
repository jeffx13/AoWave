#include "library/trackers/tracker.h"
#include "app/logger.h"
#include "app/mainwindow.h"
#include "app/settings.h"
#include "providers/showdata.h"
#include "system/platform.h"
#include <QClipboard>
#include <QDateTime>
#include <QDeadlineTimer>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QThread>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTimer>
#include <QUrlQuery>
#include <memory>
#include <numeric>
#include <QtConcurrent/QtConcurrentRun>

QString Tracker::settingsGroup() const { return QStringLiteral("trackers/") + name(); }

Tracker::Grant Tracker::grantOf(const QJsonObject &answer) {
    return {answer.value("access_token").toString(), answer.value("refresh_token").toString(),
            QDateTime::currentSecsSinceEpoch() + answer.value("expires_in").toInt()};
}

void Tracker::storeToken(const Grant &grant) {
    Settings &s = Settings::instance();
    const QString sealed = Platform::protect(grant.token);
    const QString sealedRefresh = Platform::protect(grant.refresh);
    if (!grant.token.isEmpty() && sealed.isEmpty()) {
        // no plain-text fallback, as an unnoticed exposed token is worse
        logWarn() << "Sync" << name() + QLatin1Char(':') << "could not protect the token; not storing it. "
                               "Sign-in will not survive a restart.";
        // an older grant left on disk would come back after a restart
        for (const char *key : {"/tokenEnc", "/refreshEnc", "/expires"}) s.remove(settingsGroup() + QLatin1String(key));
    } else {
        s.setValue(settingsGroup() + QStringLiteral("/tokenEnc"), sealed);
        s.setValue(settingsGroup() + QStringLiteral("/refreshEnc"), sealedRefresh);
        s.setValue(settingsGroup() + QStringLiteral("/expires"), grant.expiresAt);
    }
    {
        QMutexLocker lock(&m_authMutex);
        // a check still out used the token before, so its answer is for that one
        if (grant.token != m_token) ++m_signOuts;
        if (m_token.isEmpty() && !grant.token.isEmpty()) m_announce = true;
        m_token = grant.token;
        m_refreshToken = grant.refresh;
        m_expiresAt = grant.expiresAt;
        m_unsaved.reset();
    }
    m_refused = false;
    emit authChanged();
}

void Tracker::saveUnsaved() {
    Grant grant;
    {
        QMutexLocker lock(&m_authMutex);
        if (!m_unsaved) return;
        grant = *m_unsaved;
        m_unsaved.reset();
    }
    storeToken(grant);
}

void Tracker::loadToken() {
    Settings &s = Settings::instance();
    m_accountName = s.value(settingsGroup() + QStringLiteral("/account")).toString();
    QMutexLocker lock(&m_authMutex);
    m_clientId = s.value(settingsGroup() + QStringLiteral("/clientId")).toString().trimmed();
    m_clientSecret = Platform::unprotect(
        s.value(settingsGroup() + QStringLiteral("/clientSecretEnc")).toString());
    m_expiresAt = s.value(settingsGroup() + QStringLiteral("/expires")).toLongLong();
    m_token = Platform::unprotect(s.value(settingsGroup() + QStringLiteral("/tokenEnc")).toString());
    m_refreshToken = Platform::unprotect(s.value(settingsGroup() + QStringLiteral("/refreshEnc")).toString());
}

QString Tracker::accessToken() const {
    QMutexLocker lock(&m_authMutex);
    return m_token;
}

Tracker::Entry Tracker::signInAgain(Entry entry) const {
    entry.signInNeeded = true;
    entry.error = tr("Sign in to %1 again.").arg(name());
    return entry;
}

Tracker::Entry Tracker::noToken(Entry entry, bool unanswered) const {
    if (!unanswered) return signInAgain(std::move(entry));
    entry.error = tr("%1 did not respond.").arg(name());
    return entry;
}

Tracker::Entry Tracker::failed(Entry entry, const Client &client) const {
    if (client.lastStatus() == 401) return signInAgain(std::move(entry));
    entry.error = client.lastError();
    return entry;
}

QString Tracker::clientId() const {
    QMutexLocker lock(&m_authMutex);
    return m_clientId;
}

QString Tracker::clientSecret() const {
    QMutexLocker lock(&m_authMutex);
    return m_clientSecret;
}

QString Tracker::freshToken(Client *client, bool *unanswered) {
    QMutexLocker refreshing(&m_refreshMutex);
    QString refresh, current;
    quint64 signOuts = 0;
    qint64 expiresAt = 0;
    {
        QMutexLocker lock(&m_authMutex);
        const bool expiring = m_expiresAt > 0 && QDateTime::currentSecsSinceEpoch() > m_expiresAt - 300;
        if (m_token.isEmpty() || !expiring || m_refreshToken.isEmpty()) return m_token;
        refresh = m_refreshToken;
        signOuts = m_signOuts;
        current = m_token;
        expiresAt = m_expiresAt;
    }
    Grant grant = refreshGrant(client, refresh);
    if (grant.token.isEmpty()) {
        // a dead grant gets 400 or 401; a timeout or server error says nothing of the sign-in
        const int status = client->lastStatus();
        if (status >= 400 && status < 500 && status != 408 && status != 429) {
            logWarn() << "Sync" << name() + QLatin1Char(':') << "token refresh refused; sign in again";
            return {};
        }
        logWarn() << "Sync" << name() + QLatin1Char(':') << "token refresh got no answer";
        if (QDateTime::currentSecsSinceEpoch() < expiresAt) return current;
        if (unanswered) *unanswered = true;
        return {};
    }
    // OAuth may answer without a new refresh token, and the one sent then stays good
    if (grant.refresh.isEmpty()) grant.refresh = refresh;
    {
        QMutexLocker lock(&m_authMutex);
        if (signOuts != m_signOuts) return {};
        m_token = grant.token;
        m_refreshToken = grant.refresh;
        m_expiresAt = grant.expiresAt;
        m_unsaved = grant;
    }
    QMetaObject::invokeMethod(this, [this]() { saveUnsaved(); }, Qt::QueuedConnection);
    return grant.token;
}

void Tracker::shutdown() {
    m_cancel.cancel();
    m_runs.waitAll("Tracker request");
    saveUnsaved();
}

void Tracker::setClientId(const QString &id) {
    const QString trimmed = id.trimmed();
    {
        QMutexLocker lock(&m_authMutex);
        if (trimmed == m_clientId) return;
        m_clientId = trimmed;
    }
    Settings::instance().setValue(settingsGroup() + QStringLiteral("/clientId"), trimmed);
    if (isAuthenticated()) signOut();
    else                   emit authChanged();
}

void Tracker::setClientSecret(const QString &secret) {
    const QString trimmed = secret.trimmed();
    {
        QMutexLocker lock(&m_authMutex);
        if (trimmed == m_clientSecret) return;
        m_clientSecret = trimmed;
    }
    Settings::instance().setValue(settingsGroup() + QStringLiteral("/clientSecretEnc"),
                                  Platform::protect(trimmed));
    if (isAuthenticated()) signOut();
    else                   emit authChanged();
}

quint64 Tracker::signOutCount() const {
    QMutexLocker lock(&m_authMutex);
    return m_signOuts;
}

void Tracker::lookUpAccount(std::function<QString(Client &)> ask) {
    runInBackground([this, ask = std::move(ask), signOuts = signOutCount()](const CancelToken &cancel) {
        Client client(cancel);
        const QString name = ask(client);
        const bool refused = client.lastStatus() == 401;
        QMetaObject::invokeMethod(this, [=, this]() { viewerChecked(name, refused, signOuts); }, Qt::QueuedConnection);
    });
}

void Tracker::signInBy(std::function<Grant(Client &, QString &)> ask, const QString &refusal) {
    if (m_checking) return;
    m_checking = true;
    emit authChanged();
    runInBackground([this, ask = std::move(ask), refusal](const CancelToken &cancel) {
        Client client(cancel);
        QString account;
        const Grant grant = ask(client, account);
        if (cancel.isCancelled()) return;
        const int status = client.lastStatus();
        const QString error = status >= 400 && status < 500 ? refusal
                            : client.lastError().isEmpty() ? tr("%1 did not respond.").arg(name()) : client.lastError();
        QMetaObject::invokeMethod(this, [this, grant, account, status, error] {
            if (grant.token.isEmpty()) {
                m_checking = false;
                emit authChanged();
                logWarn() << "Sync" << name() + QLatin1Char(':') << "sign-in failed:" << status;
                MainWindow::instance().reportError(error, name());
                return;
            }
            storeToken(grant);
            viewerChecked(account, false, signOutCount());
        }, Qt::QueuedConnection);
    });
}

QString Tracker::userOf(const QString &token, const std::function<QString()> &ask) {
    {
        QMutexLocker lock(&m_authMutex);
        if (m_user.first == token) return m_user.second;
    }
    const QString user = ask();
    if (user.isEmpty()) return {};
    QMutexLocker lock(&m_authMutex);
    m_user = {token, user};
    return user;
}

void Tracker::check() {
    if (!isAuthenticated() || m_checking) return;
    m_checking = true;
    emit authChanged();
    fetchViewer();
}

void Tracker::viewerChecked(const QString &account, bool refused, quint64 signOuts) {
    m_checking = false;
    if (signOuts == signOutCount()) {
        if (refused || !account.isEmpty()) m_refused = refused;
        if (!account.isEmpty()) {
            m_checkedAt = QDateTime::currentMSecsSinceEpoch();
            setAccountName(account);
            if (std::exchange(m_announce, false)) MainWindow::instance().reportDone(tr("Signed in to %1.").arg(name()));
        }
    }
    emit authChanged();
}

void Tracker::setAccountName(const QString &accountName) {
    if (accountName == m_accountName) return;
    m_accountName = accountName;
    Settings::instance().setValue(settingsGroup() + QStringLiteral("/account"), accountName);
    emit authChanged();
}

void Tracker::signOut() {
    Settings &s = Settings::instance();
    for (const char *key : {"/tokenEnc", "/refreshEnc", "/expires", "/account"})
        s.setValue(settingsGroup() + QLatin1String(key), QString());
    {
        QMutexLocker lock(&m_authMutex);
        m_token.clear();
        m_refreshToken.clear();
        m_expiresAt = 0;
        ++m_signOuts;
        m_unsaved.reset();
    }
    m_accountName.clear();
    m_refused = false;
    m_checkedAt = 0;
    emit authChanged();
}


QStringList Tracker::statusLabels() const {
    return statusVocabulary();
}

bool Tracker::advance(Entry &entry, int episode, const QStringList &vocabulary, QDate today) {
    if (episode <= 0 || vocabulary.size() < 3) return false;
    const QString &watching = vocabulary.at(0), &planning = vocabulary.at(1), &completed = vocabulary.at(2);
    const bool rewatch = vocabulary.size() > 5 && entry.status == vocabulary.at(5);
    const int reached = entry.total > 0 ? qMin(episode, entry.total) : episode;
    if (entry.onList && (reached <= entry.progress || entry.status == completed)) return false;

    entry.progress = reached;
    if (!entry.onList || entry.status.isEmpty() || entry.status == planning) {
        entry.status = watching;
        if (entry.started.isEmpty()) entry.started = today.toString(Qt::ISODate);
    }
    entry.onList = true;
    if (entry.total > 0 && reached >= entry.total) {
        if (rewatch) ++entry.repeat;
        entry.status = completed;
        if (entry.finished.isEmpty()) entry.finished = today.toString(Qt::ISODate);
    }
    return true;
}

bool Tracker::replay(Entry &entry, int episode, const QStringList &vocabulary, QDate today) {
    if (vocabulary.size() < 6 || entry.status != vocabulary.at(2)) return false;
    entry.status = vocabulary.at(5);
    entry.progress = 0;
    return advance(entry, episode, vocabulary, today);
}

int Tracker::numberIn(const Entry &entry, const Place &place) {
    const int counted = place.through - place.begins + 1;
    if (place.begins != 1 || place.season < 1 || place.season > entry.seasons.size()) return counted;
    // where both sites cut the show alike, its season says it even if an earlier one is longer there
    return place.number > 0 && place.number <= entry.seasons.at(place.season - 1)
               ? std::accumulate(entry.seasons.cbegin(), entry.seasons.cbegin() + place.season - 1, place.number) : counted;
}

std::pair<int, int> Tracker::seasonOf(const QList<int> &seasons, int episode) {
    for (int i = 0; i < seasons.size() && episode > 0; episode -= seasons.at(i++))
        if (episode <= seasons.at(i)) return {i + 1, episode};
    return {0, 0};
}

CodeTracker::PollOutcome CodeTracker::pollOutcome(int code, const QString &error, bool hasToken) {
    if (code == 200 && hasToken) return PollOutcome::SignedIn;
    // Trakt says it with the status, Simkl with a word beside a 400
    if (code == 429 || error == QLatin1String("slow_down")) return PollOutcome::SlowDown;
    if (code <= 0 || code >= 500 || (code == 400 && (error.isEmpty() || error == QLatin1String("authorization_pending"))))
        return PollOutcome::Pending;
    return PollOutcome::Refused;
}

void CodeTracker::authenticate() {
    if (!canAuthenticate()) {
        MainWindow::instance().reportError(registrationHint(), name());
        return;
    }
    runInBackground([this, id = clientId()](const CancelToken &cancel) {
        Client client(cancel);
        const auto response = askForCode(client, id);
        const QJsonObject json = response.toJsonObject();
        const QString deviceCode = json.value("device_code").toString();
        const QString userCode = json.value("user_code").toString();
        const QString url = json.value("verification_uri_complete").toString(json.value("verification_url").toString());
        const int interval = qMax(1, json.value("interval").toInt(5));
        const int expires = json.value("expires_in").toInt(600);
        if (deviceCode.isEmpty()) {
            if (cancel.isCancelled()) return;
            logWarn() << "Sync" << name() + QLatin1Char(':') << "device code request failed:" << response.code << response.error;
            const bool refused = response.code > 0 && response.code < 500;
            MainWindow::instance().reportError(
                refused ? tr("Could not start the %1 sign-in (HTTP %2). Check the Client ID.").arg(name()).arg(response.code)
                : client.lastError().isEmpty() ? tr("%1 did not respond.").arg(name()) : client.lastError(), name());
            return;
        }

        QMetaObject::invokeMethod(this, [this, deviceCode, userCode, url, interval, expires]() {
            // the address can bring the code along
            if (!url.contains(userCode)) QGuiApplication::clipboard()->setText(userCode);
            setPendingCode(userCode);
            QDesktopServices::openUrl(QUrl(url));
            pollForToken(deviceCode, interval, expires);
        }, Qt::QueuedConnection);
    });
}

void CodeTracker::pollForToken(const QString &deviceCode, int intervalSecs, int expiresIn) {
    m_poll.stop();
    m_poll.setInterval(intervalSecs * 1000);
    m_polling = false;
    const qint64 deadline = QDateTime::currentSecsSinceEpoch() + expiresIn;

    disconnect(&m_poll, nullptr, this, nullptr);
    connect(&m_poll, &QTimer::timeout, this, [this, deviceCode, deadline, intervalSecs]() {
        if (QDateTime::currentSecsSinceEpoch() > deadline) {
            m_poll.stop();
            setPendingCode({});
            logWarn() << "Sync" << name() + QLatin1Char(':') << "sign-in expired";
            MainWindow::instance().reportError(tr("The %1 code expired. Sign in again.").arg(name()), name());
            return;
        }
        if (std::exchange(m_polling, true)) return;
        runInBackground([this, deviceCode, intervalSecs, id = clientId()](const CancelToken &cancel) {
            Client client(cancel);
            const auto response = askForToken(client, id, deviceCode);
            const QJsonObject answer = response.toJsonObject();
            const PollOutcome outcome = pollOutcome(
                response.code, QJsonDocument::fromJson(response.errorBody.toUtf8()).object().value("error").toString(),
                !answer.value("access_token").toString().isEmpty());
            QMetaObject::invokeMethod(this, [this, outcome, answer, intervalSecs]() {
                m_polling = false;
                if (!m_poll.isActive() || outcome == PollOutcome::Pending) return;
                if (outcome == PollOutcome::SlowDown) {
                    m_poll.setInterval(m_poll.interval() + intervalSecs * 1000);
                    return;
                }
                m_poll.stop();
                setPendingCode({});
                if (outcome == PollOutcome::Refused) {
                    logWarn() << "Sync" << name() + QLatin1Char(':') << "sign-in refused";
                    MainWindow::instance().reportError(tr("%1 refused the sign-in.").arg(name()), name());
                    return;
                }
                storeToken(grantOf(answer));
                fetchViewer();
            }, Qt::QueuedConnection);
        });
    });
    m_poll.start();
}

void CodeTracker::cancelSignIn() {
    m_poll.stop();
    setPendingCode({});
}

LoopbackAuth *LoopbackAuth::start(QObject *parent, QPointer<LoopbackAuth> &pending, int port,
                                  const QString &service) {
    if (pending) {
        delete pending.data();
        pending = nullptr;
    }
    auto *loopback = new LoopbackAuth(parent);
    pending = loopback;
    connect(loopback, &LoopbackAuth::failed, loopback, [loopback, service](const QString &why) {
        logWarn() << "Sync" << service + QLatin1Char(':') << "sign-in failed:" << why;
        MainWindow::instance().reportError(
            tr("%1 sign-in did not complete (%2).").arg(service, why), service);
        loopback->deleteLater();
    });
    if (loopback->listen(port) == 0) {
        loopback->deleteLater();
        return nullptr;
    }
    return loopback;
}

LoopbackAuth::LoopbackAuth(QObject *parent) : QObject(parent) {
    quint32 words[4];
    QRandomGenerator::system()->fillRange(words);
    m_state = QString::fromLatin1(QByteArray(reinterpret_cast<const char *>(words), sizeof words).toHex());
}

void LoopbackAuth::serve(QTcpSocket *socket, const QByteArray &contentType,
                         const QByteArray &body) {
    socket->write("HTTP/1.1 200 OK\r\nContent-Type: " + contentType
                  + "\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: "
                  + QByteArray::number(body.size()) + "\r\n\r\n" + body);
    socket->disconnectFromHost();
}

namespace {

// the URL fragment with the token is never sent, so the page reposts it as a query
QByteArray bridgePage() {
    return QByteArrayLiteral(
        "<!doctype html><meta charset=\"utf-8\"><title>" APP_NAME "</title>"
        "<body style=\"font:16px system-ui;padding:3rem;text-align:center\">"
        "<p>") + QObject::tr("Finishing sign-in…").toHtmlEscaped().toUtf8() + QByteArrayLiteral("</p><p hidden>")
        + QObject::tr("The site sent no sign-in along. You can close this tab.").toHtmlEscaped().toUtf8() + QByteArrayLiteral("</p><script>"
        "var h=location.hash.slice(1),p=document.getElementsByTagName('p');"
        "if(h){location.replace('/?'+h);}"
        "else{p[0].hidden=true;p[1].hidden=false;}"
        "</script></body>");
}

QByteArray donePage(const QString &message) {
    return QByteArrayLiteral("<!doctype html><meta charset=\"utf-8\"><title>" APP_NAME "</title>"
                             "<body style=\"font:16px system-ui;padding:3rem;text-align:center\"><p>")
           + message.toHtmlEscaped().toUtf8() + QByteArrayLiteral("</p></body>");
}

QUrl targetOf(const QByteArray &request) {
    const QString text = QString::fromUtf8(request);
    const int start = text.indexOf(QLatin1String("GET "));
    const int end = text.indexOf(QLatin1String(" HTTP"), start);
    if (start < 0 || end <= start) return {};
    return QUrl(QStringLiteral("http://127.0.0.1") + text.mid(start + 4, end - start - 4));
}

}

int LoopbackAuth::listen(int port, int timeoutMs) {
    auto *server = new QTcpServer(this);
    if (!server->listen(QHostAddress::LocalHost, quint16(port))) {
        emit failed(port == 0
                        ? tr("could not open a local port")
                        : tr("port %1 is in use by another sign-in or program").arg(port));
        server->deleteLater();
        return 0;
    }
    port = server->serverPort();

    connect(server, &QTcpServer::newConnection, this, [this, server]() {
        QTcpSocket *socket = server->nextPendingConnection();
        auto buffer = std::make_shared<QByteArray>();
        connect(socket, &QTcpSocket::readyRead, this, [this, socket, server, buffer]() {
            buffer->append(socket->readAll());
            if (!buffer->contains('\n')) return;
            // the rest of the request would be answered as a second one
            disconnect(socket, &QTcpSocket::readyRead, this, nullptr);

            const QUrl target = targetOf(*buffer);
            // browsers also fetch /favicon.ico, which read as an empty redirect would end the sign-in
            const QString path = target.path();
            if (!path.isEmpty() && path != QLatin1String("/")) {
                socket->write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n"
                              "Connection: close\r\n\r\n");
                socket->disconnectFromHost();
                return;
            }

            const QUrlQuery query(target);
            const QString code  = query.queryItemValue(QStringLiteral("code"));
            const QString token = query.queryItemValue(QStringLiteral("access_token"));
            QString error = query.queryItemValue(QStringLiteral("error_description"),
                                                 QUrl::FullyDecoded);
            if (error.isEmpty()) error = query.queryItemValue(QStringLiteral("error"));

            if ((!code.isEmpty() || !token.isEmpty() || !error.isEmpty())
                && query.queryItemValue(QStringLiteral("state")) != m_state) {
                socket->write("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n"
                              "Connection: close\r\n\r\n");
                socket->disconnectFromHost();
                return;
            }
            if (!code.isEmpty() || !token.isEmpty()) {
                serve(socket, "text/html; charset=utf-8",
                      donePage(tr("Signed in. You can close this tab and return to %1.").arg(QStringLiteral(APP_NAME))));
                server->close();
                if (!code.isEmpty()) emit codeReceived(code);
                else emit tokenReceived(token,
                                        query.queryItemValue(QStringLiteral("expires_in")).toLongLong());
                return;
            }
            if (!error.isEmpty()) {
                serve(socket, "text/html; charset=utf-8",
                      donePage(tr("The sign-in was refused. You can close this tab.")));
                server->close();
                emit failed(error);
                return;
            }
            if (!m_servedBridge) {
                m_servedBridge = true;
                serve(socket, "text/html; charset=utf-8", bridgePage());
                return;
            }
            serve(socket, "text/html; charset=utf-8",
                  donePage(tr("The site sent no sign-in along. You can close this tab.")));
            server->close();
            emit failed(tr("the redirect carried no code or token"));
        });
        connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    });

    QTimer::singleShot(timeoutMs, server, [this, server, timeoutMs]() {
        if (!server->isListening()) return;
        server->close();
        emit failed(tr("the browser did not return to %2 within %1 minutes")
                        .arg(qMax(1, timeoutMs / 60000)).arg(QStringLiteral(APP_NAME)));
    });
    return port;
}

// nobody is told here, as the links may be gone by now
TrackerList::~TrackerList() {
    stop();
}

void TrackerList::finish() {
    stop();
    QCoreApplication::sendPostedEvents(this, QEvent::MetaCall);
    for (const auto &tell : std::exchange(m_retries, {})) tell();
}

void TrackerList::stop() {
    m_cancel.cancel();
    const QDeadlineTimer grace = m_quitGrace.isForever() ? QDeadlineTimer(quitGraceMs) : m_quitGrace;
    while (!m_pushes.finished() && !grace.hasExpired())
        QThread::msleep(20);
    m_pushCancel.cancel();
    m_pushes.waitAll("Tracker push");
    m_runs.waitAll("TrackerList request");
    for (Tracker *tracker : std::as_const(m_trackers)) tracker->shutdown();
}

void TrackerList::setTrackers(QList<Tracker *> &&trackers) {
    beginResetModel();
    m_trackers = std::move(trackers);
    s_byName.clear();
    for (Tracker *tracker : std::as_const(m_trackers)) {
        tracker->setParent(this);
        s_byName.insert(tracker->name(), tracker);
        connect(tracker, &Tracker::authChanged, this, [this]() {
            emit changed();
            if (!m_trackers.isEmpty())
                emit dataChanged(index(0), index(int(m_trackers.size()) - 1));
        });
    }
    endResetModel();
    emit changed();
}

int TrackerList::authenticatedCount() const {
    int n = 0;
    for (Tracker *tracker : m_trackers) if (tracker->isAuthenticated()) ++n;
    return n;
}

QStringList TrackerList::names() const {
    QStringList names;
    for (Tracker *tracker : m_trackers) names << tracker->name();
    return names;
}

QStringList TrackerList::authenticatedNames() const {
    QStringList names;
    for (Tracker *tracker : m_trackers) if (tracker->isAuthenticated()) names << tracker->name();
    return names;
}

void TrackerList::authenticate(const QString &name) {
    if (Tracker *tracker = byName(name)) tracker->authenticate();
}

QString TrackerList::signInWith(const QString &name) const {
    const Tracker *tracker = byName(name);
    return tracker ? tracker->signInWith() : QString{};
}

void TrackerList::signIn(const QString &name, const QString &account, const QString &secret) {
    if (Tracker *tracker = byName(name)) tracker->signIn(account.trimmed(), secret);
}

void TrackerList::signOut(const QString &name) {
    if (Tracker *tracker = byName(name)) tracker->signOut();
}

void TrackerList::cancelSignIn(const QString &name) {
    if (Tracker *tracker = byName(name)) tracker->cancelSignIn();
}

void TrackerList::check(const QString &name) {
    if (Tracker *tracker = byName(name)) tracker->check();
}

void TrackerList::checkIfOld() {
    const qint64 old = QDateTime::currentMSecsSinceEpoch() - 10 * 60 * 1000;
    for (Tracker *tracker : std::as_const(m_trackers))
        if (tracker->checkedAt() < old) tracker->check();
}

QVariantMap TrackerList::features(const QString &name) const {
    Tracker *tracker = byName(name);
    if (!tracker) return {};
    QVariantMap out = tracker->features();
    out["statuses"] = tracker->statusVocabulary();
    out["labels"] = tracker->statusLabels();
    out["filmStatuses"] = tracker->filmStatuses();
    out["removable"] = tracker->canRemove();
    out["scale"] = scoreScale(name);
    return out;
}

QVariantMap TrackerList::toMap(const Tracker::Result &result) {
    return {{"remoteId", result.remoteId}, {"title", result.title}, {"otherTitles", result.otherTitles}, {"cover", result.cover},
            {"episodes", result.episodes}, {"year", result.year}, {"film", result.film ? QVariant(*result.film) : QVariant()}};
}

QVariantMap TrackerList::toMap(const Tracker::Entry &entry) {
    return {{"remoteId", entry.remoteId}, {"listId", entry.listId}, {"valid", entry.valid}, {"onList", entry.onList}, {"film", entry.film},
            {"title", entry.title}, {"siteUrl", entry.siteUrl}, {"total", entry.total},
            {"status", entry.status}, {"remoteStatus", entry.remoteStatus}, {"score", entry.score}, {"progress", entry.progress},
            {"remoteProgress", entry.remoteProgress}, {"remoteScore", entry.remoteScore}, {"repeat", entry.repeat},
            {"started", entry.started}, {"finished", entry.finished}, {"notes", entry.notes},
            {"favourite", entry.favourite}, {"remoteFavourite", entry.remoteFavourite},
            {"malId", entry.malId}, {"original", entry.original}, {"seasons", QVariant::fromValue(entry.seasons)}, {"numbers", QVariant::fromValue(entry.numbers)},
            {"error", entry.error}};
}

Tracker::Entry TrackerList::fromMap(const QVariantMap &map) {
    Tracker::Entry entry;
    entry.remoteId = map.value("remoteId").toString();
    entry.listId = map.value("listId").toString();
    entry.valid = map.value("valid").toBool();
    entry.onList = map.value("onList").toBool();
    entry.film = map.value("film").toBool();
    entry.title = map.value("title").toString();
    entry.siteUrl = map.value("siteUrl").toString();
    entry.total = map.value("total").toInt();
    entry.status = map.value("status").toString();
    entry.remoteStatus = map.value("remoteStatus").toString();
    entry.score = map.value("score").toDouble();
    entry.progress = map.value("progress").toInt();
    entry.repeat = map.value("repeat").toInt();
    entry.remoteProgress = map.value("remoteProgress").toInt();
    entry.remoteScore = map.value("remoteScore").toDouble();
    entry.started = map.value("started").toString();
    entry.finished = map.value("finished").toString();
    entry.notes = map.value("notes").toString();
    entry.favourite = map.value("favourite").toBool();
    entry.remoteFavourite = map.value("remoteFavourite").toBool();
    entry.malId = map.value("malId").toString();
    entry.original = map.value("original").toString();
    entry.seasons = map.value("seasons").value<QList<int>>();
    entry.numbers = map.value("numbers").value<QList<QList<int>>>();
    return entry;
}

QString TrackerList::clientId(const QString &name) const {
    Tracker *tracker = byName(name);
    return tracker ? tracker->clientId() : QString{};
}

void TrackerList::setClientId(const QString &name, const QString &id) {
    if (Tracker *tracker = byName(name)) tracker->setClientId(id);
}

bool TrackerList::takesClientSecret(const QString &name) const {
    Tracker *tracker = byName(name);
    return tracker && tracker->takesClientSecret();
}

QString TrackerList::clientSecret(const QString &name) const {
    Tracker *tracker = byName(name);
    return tracker ? tracker->clientSecret() : QString{};
}

void TrackerList::setClientSecret(const QString &name, const QString &secret) {
    if (Tracker *tracker = byName(name)) tracker->setClientSecret(secret);
}

bool TrackerList::canAuthenticate(const QString &name) const {
    Tracker *tracker = byName(name);
    return tracker && tracker->canAuthenticate();
}

QString TrackerList::registrationUrl(const QString &name) const {
    const Tracker *tracker = byName(name);
    return tracker ? tracker->registrationUrl() : QString{};
}

QString TrackerList::registrationHint(const QString &name) const {
    const Tracker *tracker = byName(name);
    return tracker ? tracker->registrationHint() : QString{};
}

QVariantMap TrackerList::scoreScale(const QString &name) const {
    Tracker *tracker = byName(name);
    if (!tracker) return {{"max", 10}, {"step", 1}, {"decimals", 0}};
    switch (tracker->scoreFormat()) {
    case Tracker::ScoreFormat::Point100:       return {{"max", 100}, {"step", 1},  {"decimals", 0}};
    case Tracker::ScoreFormat::Point5:         return {{"max", 5},   {"step", 1},  {"decimals", 0}};
    case Tracker::ScoreFormat::Point3:         return {{"max", 3},   {"step", 1},  {"decimals", 0}};
    case Tracker::ScoreFormat::Point10Decimal: return {{"max", 10},  {"step", 1},  {"decimals", 1}};
    case Tracker::ScoreFormat::Point10:        break;
    }
    return {{"max", 10}, {"step", 1}, {"decimals", 0}};
}

void TrackerList::sendEpisode(const Episode &sent, int attempt) {
    Tracker *tracker = byName(sent.tracker);
    if (!tracker || !tracker->isAuthenticated() || sent.remoteId.isEmpty()) return;
    const bool automatic = bool(sent.stands);
    run(true, [=, this](const CancelToken &cancel) {
        const QString &name = sent.tracker;
        Client client(cancel, false);
        Tracker::Entry entry = tracker->entryFor(&client, sent.remoteId);
        if (cancel.isCancelled()) return;
        const QStringList vocabulary = tracker->statusVocabulary();
        const int number = Tracker::numberIn(entry, sent.place), listed = Tracker::listed(entry);
        QString error;
        bool changed = false, retry = true;
        if (!entry.valid) {
            error = entry.error.isEmpty() ? tr("%1 did not respond.").arg(name) : entry.error;
            retry = !entry.signInNeeded;
        } else if (automatic && number == 1 && vocabulary.size() > 5 && entry.status == vocabulary.at(2)) {
            QMetaObject::invokeMethod(this, [=, this] { emit seenAgain(name, sent.showLink, sent.remoteId); }, Qt::QueuedConnection);
            return;
        } else if (automatic && listed > 0 && number > listed) {
            // of a season that is not linked, it would complete this one
            Tracker::Entry probe = entry;
            if (!Tracker::advance(probe, number, vocabulary, QDate::currentDate())) return;
            error = tr("%1 lists only %2 episodes.").arg(name).arg(listed);
            retry = false;
        } else if ((changed = Tracker::advance(entry, number, vocabulary, QDate::currentDate()))) {
            if (const int within = Tracker::seasonOf(entry.seasons, entry.progress).second; within > 0) entry.from = entry.progress - within + 1;
            error = tracker->update(&client, entry);
        }
        if (cancel.isCancelled() || (automatic && error.isEmpty() && !changed)) return;
        logInfo() << "Sync" << name + QLatin1Char(':') << (automatic ? "auto-sync episode" : "sync episode") << number
                  << "for" << sent.remoteId << (error.isEmpty() ? QStringLiteral("saved") : error);
        QVariantMap out = toMap(entry);
        out.insert(QStringLiteral("through"), sent.place.through);
        QMetaObject::invokeMethod(this, [=, this]() {
            static constexpr int kRetryMinutes[] = {1, 5};
            const auto tell = [=, this] { emit pushFinished(name, sent.showLink, error.isEmpty(), error, out, automatic); };
            if (!automatic || error.isEmpty() || !retry || attempt >= int(std::size(kRetryMinutes))) return tell();
            const int id = ++m_lastRetry;
            m_retries.insert(id, [=] { if (sent.stands()) tell(); });
            QTimer::singleShot(kRetryMinutes[attempt] * retryMinuteMs, this, [=, this] {
                m_retries.remove(id);
                if (sent.stands()) sendEpisode(sent, attempt + 1);
            });
        }, Qt::QueuedConnection);
    });
}

void TrackerList::replay(const Episode &seen) {
    Tracker *tracker = byName(seen.tracker);
    if (!tracker || !tracker->isAuthenticated()) return;
    run(true, [=, this](const CancelToken &cancel) {
        Client client(cancel, false);
        Tracker::Entry entry = tracker->entryFor(&client, seen.remoteId);
        QString error = entry.valid ? QString() : entry.error.isEmpty() ? tr("%1 did not respond.").arg(seen.tracker) : entry.error;
        if (entry.valid) {
            if (!Tracker::replay(entry, Tracker::numberIn(entry, seen.place), tracker->statusVocabulary(), QDate::currentDate())) return;
            error = tracker->update(&client, entry);
        }
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [=, this, out = toMap(entry)] {
            emit pushFinished(seen.tracker, seen.showLink, error.isEmpty(), error, out, false);
        }, Qt::QueuedConnection);
    });
}

QString TrackerList::plain(const QString &text) {
    QString out;
    bool latin = false;
    for (const QChar c : text.normalized(QString::NormalizationForm_D)) {
        if (c.category() != QChar::Mark_NonSpacing) latin = c.script() == QChar::Script_Latin;
        else if (latin) continue;
        out += c;
    }
    return out.normalized(QString::NormalizationForm_C);
}

int TrackerList::seasonIn(const QString &title) {
    static const QRegularExpression said(QStringLiteral(R"(第\s*(?<cn>\d{1,2}|[一二三四五六七八九十]{1,3})\s*[季期部]|\bseason\s*(?<en>\d{1,2})\b)"
                                                        R"(|\b(?<nth>\d{1,2})(?:st|nd|rd|th)\s+season\b|\s(?<end>[2-9])$)"),
                                         QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression roman(QStringLiteral(R"(\s(II|III|IV|V|VI|VII|VIII|IX)$)"));
    static const QStringList romans{"II", "III", "IV", "V", "VI", "VII", "VIII", "IX"};
    const QString bare = title.trimmed();
    if (const auto match = said.match(bare); match.hasMatch())
        for (const char *way : {"cn", "en", "nth", "end"})
            if (const QString text = match.captured(QLatin1String(way)); !text.isEmpty()) return VarietyTitle::countOf(text);
    const auto match = roman.match(bare);
    return match.hasMatch() ? int(romans.indexOf(match.captured(1))) + 2 : 0;
}

QString TrackerList::searchTitle(const QString &title) const {
    static const QRegularExpression remark(QStringLiteral(R"([(\[【（][^)\]】）]*[)\]】）])")), bracket(QStringLiteral(R"([()\[\]【】（）])")),
        season(QStringLiteral(R"(^((season|part|cour)\s*\d+|\d+(st|nd|rd|th)\s+season|第?\s*[\d一二三四五六七八九十]+\s*[季期部])?$)"),
               QRegularExpression::CaseInsensitiveOption);
    const QString bare = QString(title).replace(remark, QStringLiteral(" ")).simplified();
    // [Oshi no Ko] Season 2 has its name in brackets
    return season.match(bare).hasMatch() ? QString(title).replace(bracket, QStringLiteral(" ")).simplified() : bare;
}

QList<int> TrackerList::sameTitle(const QString &title, const QVariantList &results) const {
    const auto key = [](const QString &name) {
        static const QRegularExpression ordinal(QStringLiteral(R"((\d+)(?:st|nd|rd|th)\s+season)"));
        QString bare = plain(name.normalized(QString::NormalizationForm_KC)).toLower();
        bare.replace(ordinal, QStringLiteral("season \\1"));
        bare.removeIf([](QChar c) { return !c.isLetterOrNumber(); });
        return bare;
    };
    const QString wanted = key(title);
    QList<int> main, other;
    for (int row = 0; !wanted.isEmpty() && row < results.size(); ++row) {
        const QVariantMap result = results[row].toMap();
        const QStringList names = result.value("otherTitles").toStringList();
        if (key(result.value("title").toString()) == wanted) main << row;
        else if (std::ranges::any_of(names, [&](const QString &name) { return key(name) == wanted; })) other << row;
    }
    return main.isEmpty() ? other : main;
}

void TrackerList::search(const QString &name, const QString &query) {
    Tracker *tracker = byName(name);
    if (!tracker || query.trimmed().isEmpty()) return;
    m_runs.add(QtConcurrent::run([this, tracker, name, query, cancel = m_cancel]() {
        Client client(cancel, false);
        QVariantList out;
        for (const Tracker::Result &result : tracker->search(&client, plain(query))) out.append(toMap(result));
        if (cancel.isCancelled()) return;
        const QString error = !out.isEmpty() ? QString()
                            : client.lastStatus() == 401 ? tr("Sign in to %1 again.").arg(name)
                                                         : client.lastError();
        QMetaObject::invokeMethod(this, [this, name, query, out, error]() {
            emit searchFinished(name, query, out, error);
        }, Qt::QueuedConnection);
    }));
}

void TrackerList::load(const QString &name, const QString &showLink, const QString &remoteId) {
    Tracker *tracker = byName(name);
    if (!tracker) return;
    m_runs.add(QtConcurrent::run([this, tracker, name, showLink, remoteId, cancel = m_cancel]() {
        Client client(cancel, false);
        const Tracker::Entry entry = tracker->entryFor(&client, remoteId);
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, name, showLink, out = toMap(entry)]() {
            emit entryLoaded(name, showLink, out);
        }, Qt::QueuedConnection);
    }));
}

void TrackerList::pushEntry(const QString &name, const QString &showLink, const QVariantMap &changes) {
    Tracker *tracker = byName(name);
    if (!tracker) return;
    if (!m_quitGrace.isForever()) m_quitGrace.setRemainingTime(quitGraceMs);
    m_pushes.add(QtConcurrent::run(&m_pushPool, [this, tracker, name, showLink, changes, cancel = m_pushCancel]() {
        Client client(cancel, false);
        // the edits go over the entry as it is now, so a push that ran first is kept
        Tracker::Entry entry = tracker->entryFor(&client, changes.value("remoteId").toString());
        QString error = entry.valid ? QString() : entry.error.isEmpty() ? tr("%1 did not respond.").arg(name) : entry.error;
        if (entry.valid) {
            QVariantMap merged = toMap(entry);
            merged.insert(changes);
            const int had = entry.progress;
            if (had > changes.value("seen", had).toInt()) {
                error = tr("%1 is at episode %2 now. Check the number and save again.").arg(name).arg(had);
                QMetaObject::invokeMethod(this, [this, name, showLink, now = toMap(entry)] { emit entryLoaded(name, showLink, now); }, Qt::QueuedConnection);
            } else {
                entry = fromMap(merged);
                if (changes.value("atLeast").toBool()) entry.progress = qMax(entry.progress, had);
                error = tracker->update(&client, entry);
            }
        }
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, name, showLink, error, saved = toMap(entry)]() {
            emit pushFinished(name, showLink, error.isEmpty(), error, saved, false);
        }, Qt::QueuedConnection);
    }));
}

void TrackerList::remove(const QString &name, const QString &remoteId, std::function<void(const QString &error)> then) {
    Tracker *tracker = byName(name);
    if (!tracker) return;
    run(true, [=, this](const CancelToken &cancel) {
        Client client(cancel, false);
        const Tracker::Entry entry = tracker->entryFor(&client, remoteId);
        QString error = entry.valid ? tracker->remove(&client, entry) : entry.error;
        // a request the quit cuts off names no error
        if (error.isEmpty() && (!entry.valid || cancel.isCancelled())) error = tr("%1 did not respond.").arg(name);
        logInfo() << "Sync" << name + QLatin1Char(':') << "remove" << remoteId << (error.isEmpty() ? QStringLiteral("done") : error);
        QMetaObject::invokeMethod(this, [then, error] { then(error); }, Qt::QueuedConnection);
    });
}

int TrackerList::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_trackers.size());
}

QVariant TrackerList::data(const QModelIndex &index, int role) const {
    if (index.row() < 0 || index.row() >= m_trackers.size()) return {};
    Tracker *tracker = m_trackers.at(index.row());
    switch (role) {
    case NameRole:          return tracker->name();
    case AuthenticatedRole: return tracker->isAuthenticated();
    case AccountRole:       return tracker->accountName();
    case CheckingRole:      return tracker->checking();
    case RefusedRole:       return tracker->refused();
    case CheckedAtRole:     return double(tracker->checkedAt());
    case PendingCodeRole:   return tracker->pendingCode();
    default:                return {};
    }
}

QHash<int, QByteArray> TrackerList::roleNames() const {
    return {{NameRole, "name"}, {AuthenticatedRole, "authenticated"}, {AccountRole, "account"},
            {CheckingRole, "checking"}, {RefusedRole, "refused"}, {CheckedAtRole, "checkedAt"},
            {PendingCodeRole, "pendingCode"}};
}
