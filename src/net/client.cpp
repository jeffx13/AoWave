#include "net/client.h"
#include "app/mainwindow.h"
#include "app/settings.h"
#include "net/cloudflare.h"
#include "app/logger.h"
#include "system/platform.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QHostAddress>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlNetworkAccessManagerFactory>
#include <QRegularExpression>
#include <QSslError>
#include <QEventLoop>
#include <QMutex>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QHash>
#include <zlib.h>
#include <QList>
#include <algorithm>
#include <QSet>
#include <QThreadPool>
#include <QThreadStorage>
#include <atomic>
#include <future>
#include <memory>
#include <optional>

namespace {

QMutex g_pauseMutex;
QHash<QString, qint64> g_resumeAtMs;

qint64 resumeAtMs(const QString &host) {
    QMutexLocker lock(&g_pauseMutex);
    return g_resumeAtMs.value(host);
}

void pauseHost(const QString &host, qint64 untilMs) {
    QMutexLocker lock(&g_pauseMutex);
    qint64 &resume = g_resumeAtMs[host];
    resume = qMax(resume, untilMs);
}

int retryAfterMs(const QMap<QString, QString> &headers) {
    bool ok = false;
    const int seconds = Client::headerValue(headers, "retry-after").trimmed().toInt(&ok);
    return ok ? qBound(1, seconds, 3600) * 1000 : 10000;
}

QByteArray formEncoded(const QMap<QString, QString> &data) {
    QByteArrayList pairs;
    for (auto it = data.constBegin(); it != data.constEnd(); ++it)
        pairs << QUrl::toPercentEncoding(it.key()) + '=' + QUrl::toPercentEncoding(it.value());
    return pairs.join('&');
}

QMap<QString, QString> withFormType(QMap<QString, QString> headers) {
    if (!Client::headerValue(headers, "content-type").isEmpty()) return headers;
    headers.insert(QStringLiteral("Content-Type"), QStringLiteral("application/x-www-form-urlencoded"));
    return headers;
}

}

QString Client::urlWithParams(const QString &url, const QMap<QString, QString> &params) {
    if (params.isEmpty()) return url;
    QUrl fullUrl(url);
    QUrlQuery query(fullUrl);
    for (auto it = params.constBegin(); it != params.constEnd(); ++it) query.removeAllQueryItems(it.key());
    QByteArray encoded = query.query(QUrl::FullyEncoded).toUtf8();
    if (!encoded.isEmpty()) encoded += '&';
    fullUrl.setQuery(QString::fromLatin1(encoded + formEncoded(params)));
    return fullUrl.toString(QUrl::FullyEncoded);
}

Client::Response Client::get(const QString &url, const QMap<QString, QString> &headers, const QMap<QString, QString> &params) {
    return request(GET, urlWithParams(url, params), headers, {});
}

Client::Response Client::getBytes(const QString &url, const QMap<QString, QString> &headers, const QMap<QString, QString> &params) {
    return request(GET, urlWithParams(url, params), headers, {}, true);
}

Client::Response Client::post(const QString &url, const QMap<QString, QString> &data, const QMap<QString, QString> &headers) {
    return request(POST, url, withFormType(headers), formEncoded(data));
}

Client::Response Client::put(const QString &url, const QMap<QString, QString> &data, const QMap<QString, QString> &headers) {
    return request(PUT, url, withFormType(headers), formEncoded(data));
}

static const char *k_typeNames[] = {"GET", "POST", "HEAD", "PUT", "PATCH"};

// silences per host, as HTTP/2 sends the next request down the same dead connection
static QMutex g_silencesMutex;
static QHash<QString, int> g_silences;

namespace {

// each manager runs a thread of its own
struct ThreadManagers {
    struct Manager { QNetworkAccessManager *nam = nullptr; QHash<QString, int> silences; };
    QHash<std::pair<QString, bool>, Manager> all;

    ~ThreadManagers() {
        // quitting leaves them, as deleting waits for each one's thread
        // and the main thread's storage goes only as the application does
        if (Cloudflare::shutdownToken().isCancelled() || QCoreApplication::closingDown() || QThread::isMainThread()) return;
        for (const Manager &manager : std::as_const(all)) delete manager.nam;
    }
};

}

static QNetworkAccessManager *threadNetworkManager(const QString &owner, bool verified, const QString &host) {
    // no thread_local, whose destructor holds the loader lock that an ending thread needs
    static QThreadStorage<ThreadManagers> managers;
    auto &[nam, seen] = managers.localData().all[{owner, verified}];
    if (!nam) {
        nam = new QNetworkAccessManager;
        // Qt would carry ignored cert errors, a pinned address and credentials on to the next hop
        nam->setRedirectPolicy(QNetworkRequest::ManualRedirectPolicy);
        nam->setCookieJar(new Cloudflare::ProxyCookieJar(nam, owner));
    }
    int silences = 0;
    { QMutexLocker lock(&g_silencesMutex); silences = g_silences.value(host); }
    if (seen.value(host) != silences) {
        seen.insert(host, silences);
        nam->clearConnectionCache();
    }
    return nam;
}

QString Client::networkMessage(int error, const QString &host) {
    switch (QNetworkReply::NetworkError(error)) {
    case QNetworkReply::TimeoutError:
    case QNetworkReply::OperationCanceledError:
        return QObject::tr("%1 did not respond. Try again later.").arg(host);
    case QNetworkReply::ConnectionRefusedError:
    case QNetworkReply::HostNotFoundError:
    case QNetworkReply::ProxyConnectionRefusedError:
    case QNetworkReply::ProxyNotFoundError:
    case QNetworkReply::NetworkSessionFailedError:
    case QNetworkReply::TemporaryNetworkFailureError:
    case QNetworkReply::UnknownNetworkError:
        return QObject::tr("Could not reach %1. Check your connection.").arg(host);
    case QNetworkReply::RemoteHostClosedError:
        return QObject::tr("%1 closed the connection. Try again later.").arg(host);
    case QNetworkReply::SslHandshakeFailedError:
        return QObject::tr("Could not open a secure connection to %1.").arg(host);
    default:
        return QObject::tr("Could not load from %1. Try again later.").arg(host);
    }
}

QString Client::httpMessage(int code, const QString &host) {
    if (code == 429) return QObject::tr("%1 is limiting requests. Try again in a minute.").arg(host);
    if (code == 401 || code == 403) return QObject::tr("%1 refused the request (HTTP %2).").arg(host).arg(code);
    if (code == 404 || code == 410) return QObject::tr("%1 could not find that (HTTP %2).").arg(host).arg(code);
    if (code >= 520 && code <= 530) return QObject::tr("%1 is down (HTTP %2).").arg(host).arg(code);
    if (code >= 500) return QObject::tr("%1 had a problem (HTTP %2). Try again later.").arg(host).arg(code);
    return QObject::tr("%1 answered HTTP %2.").arg(host).arg(code);
}

static bool isDeadHost(QNetworkReply::NetworkError error) {
    switch (error) {
    case QNetworkReply::HostNotFoundError:
    case QNetworkReply::ConnectionRefusedError:
    case QNetworkReply::SslHandshakeFailedError:
    case QNetworkReply::ProxyNotFoundError:
    case QNetworkReply::ProxyConnectionRefusedError:
        return true;
    default:
        return false;
    }
}

struct Client::Raw {
    int code = -1;
    bool deadHost = false;
    bool hostNotFound = false;
    bool failed = false;
    int netError = 0;
    QString error;
    QString detail;
    QUrl finalUrl;
    QMap<QString, QString> headers;
    QByteArray body;
};

// where to reach a host that Windows does not find
static QString placeOf(const QString &host, const CancelToken &cancel) {
    return QThread::isMainThread() ? DnsOverHttps::cachedAddress(host) : DnsOverHttps::addressIfSystemFails(host, cancel);
}

// the page a request to the relay is for
static const QString kThroughRelay = QStringLiteral("X-Proxy-Url");

// as in relay.py, but for the sign-in pages, whose answers are cookies
static bool relayed(const QUrl &url) {
    static const QStringList sites{"bilibili.com", "video.qq.com", "iqiyi.com", "youku.com", "mgtv.com", "acfun.cn",
                                   "sohu.com", "le.com", "ixigua.com", "360kan.com"};
    const QString host = url.host();
    return url.scheme() == QLatin1String("https") && !host.startsWith(QLatin1String("passport."))
           && std::ranges::any_of(sites, [&host](const QString &site) { return host == site || host.endsWith(QLatin1Char('.') + site); });
}

Client::Raw Client::fetchViaQt(int type, const QString &urlStr, const QMap<QString, QString> &headersMap,
                               const QByteArray &postData, const QString &address, int redirects) {
    const QUrl parsedUrl(urlStr);
    const QString owner = Cloudflare::ownerOf(parsedUrl.host(), m_session);
    QNetworkRequest request{parsedUrl};
    request.setTransferTimeout(m_timeoutMs);
    if (!address.isEmpty()) DnsOverHttps::pin(request, address);

    bool hasUserAgent = false, hasAccept = false, hasAuthorization = false;
    QString callerCookies;
    for (auto it = headersMap.constBegin(); it != headersMap.constEnd(); ++it) {
        request.setRawHeader(it.key().toUtf8(), it.value().toUtf8());
        const QString lower = it.key().toLower();
        if (lower == "user-agent")         hasUserAgent = true;
        else if (lower == "accept")        hasAccept = true;
        else if (lower == "cookie")        callerCookies = it.value();
        else if (lower == "authorization") hasAuthorization = true;
    }

    if (!m_cookieJar) {
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    } else if (!callerCookies.isEmpty() || !address.isEmpty()) {
        const QByteArray merged = Cloudflare::CookieStore::instance().cookieHeader(parsedUrl, callerCookies, owner);
        request.setRawHeader("Cookie", merged);
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    }

    if (const QString hostUa = Cloudflare::hostUserAgent(parsedUrl.host(), owner); !hostUa.isEmpty()) {
        request.setRawHeader("User-Agent", hostUa.toUtf8());
        hasUserAgent = true;
    }

    if (!hasUserAgent)
        request.setRawHeader("User-Agent", kChromeUserAgent);
    if (!hasAccept)
        request.setRawHeader("Accept", "*/*");

    // no lenient TLS with a credential, one in the query too (iyf's signature, SubDL's key)
    static const QRegularExpression sessionInQuery(QStringLiteral("(?:^|&)(?:token|sign|autologin|api_key)=[^&]"));
    const bool verified = m_strictTls || !Settings::lenientTls() || type == POST || type == PUT || type == PATCH || hasAuthorization
                          || !callerCookies.isEmpty() || sessionInQuery.match(parsedUrl.query()).hasMatch()
                          || !Cloudflare::CookieStore::instance().cookiesForUrl(parsedUrl, owner).isEmpty();
    if (!verified) {
        static QMutex lenientMutex;
        static QSet<QString> lenientHosts;
        QMutexLocker lock(&lenientMutex);
        if (!lenientHosts.contains(parsedUrl.host())) {
            lenientHosts.insert(parsedUrl.host());
            logInfo() << "Web" << parsedUrl.host() << "lenient TLS";
        }
    }
    // per session, as its jar keys cookies by host and a manager per CDN host would pile up
    QNetworkAccessManager &manager = *threadNetworkManager(m_session, verified, parsedUrl.host());
    QNetworkReply *reply = nullptr;
    switch (type) {
    case GET:  reply = manager.get(request); break;
    case POST: reply = manager.post(request, postData); break;
    case HEAD: reply = manager.head(request); break;
    case PUT:  reply = manager.put(request, postData); break;
    case PATCH: reply = manager.sendCustomRequest(request, "PATCH", postData); break;
    default:   return {};
    }
    if (!verified)
        QObject::connect(reply, &QNetworkReply::sslErrors, reply,
                         [reply](const QList<QSslError> &) { reply->ignoreSslErrors(); });

    QEventLoop loop;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);

    QByteArray capped;
    bool truncated = false;
    if (m_maxBodyBytes > 0) {
        QObject::connect(reply, &QNetworkReply::readyRead, reply, [&, reply]() {
            capped += reply->read(qMax<qint64>(0, m_maxBodyBytes - capped.size()));
            if (capped.size() >= m_maxBodyBytes && !truncated) { truncated = true; reply->abort(); }
        });
    }

    int streamCode = 0;
    bool sinkClosed = false;
    QMap<QString, QString> streamHeaders;
    const auto feedSink = [&, reply]() {
        if (sinkClosed) return;
        if (!streamCode) {
            const int code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (code < 200 || code >= 300) return;
            streamCode = code;
            for (const QByteArray &header : reply->rawHeaderList())
                streamHeaders[QString::fromUtf8(header)] = QString::fromUtf8(reply->rawHeader(header));
        }
        if (const QByteArray chunk = reply->readAll(); !chunk.isEmpty() && !m_sink(streamCode, streamHeaders, chunk)) {
            sinkClosed = true;
            reply->abort();
        }
    };
    if (m_sink) QObject::connect(reply, &QNetworkReply::readyRead, reply, feedSink);

    QTimer cancelTimer;
    cancelTimer.setInterval(50);
    QObject::connect(&cancelTimer, &QTimer::timeout, reply, [reply, this]() {
        if (isCancelled()) reply->abort();
    });
    QObject::connect(reply, &QNetworkReply::finished, &cancelTimer, &QTimer::stop);
    cancelTimer.start();
    if (!reply->isFinished()) loop.exec();

    Raw raw;
    raw.finalUrl = reply->url();
    if (!address.isEmpty() && raw.finalUrl.host() == address) raw.finalUrl.setHost(parsedUrl.host());
    const QString asked = headersMap.value(kThroughRelay);
    const QUrl page = asked.isEmpty() ? parsedUrl : QUrl(asked);
    if (!asked.isEmpty()) raw.finalUrl = page;
    if (isCancelled()) { reply->deleteLater(); return raw; }

    if (const QVariant target = m_followRedirects ? reply->attribute(QNetworkRequest::RedirectionTargetAttribute) : QVariant();
        target.isValid()) {
        // the reply's own url names the pinned address, not the host
        const QUrl next = page.resolved(target.toUrl());
        const bool sameHost = next.host() == page.host();
        const bool throughRelay = !asked.isEmpty() && relayed(next);
        const QString nextAddress = throughRelay || (sameHost && asked.isEmpty()) ? address : placeOf(next.host(), m_cancel);
        // only a 307 or a 308 sends a POST on as it was; the others ask for a GET
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool resend = status == 307 || status == 308 || type == GET || type == HEAD;
        reply->deleteLater();
        constexpr int kMaxRedirects = 5;
        const bool web = next.scheme() == QLatin1String("https") || next.scheme() == QLatin1String("http");
        const bool downgrade = page.scheme() == QLatin1String("https") && next.scheme() != QLatin1String("https");
        if (redirects < kMaxRedirects && web && !downgrade) {
            // credentials are for this host or the relay only; the store adds the next host's own cookies
            QMap<QString, QString> nextHeaders;
            for (auto it = headersMap.cbegin(); it != headersMap.cend(); ++it) {
                const QString name = it.key().toLower();
                if (!sameHost && name == QLatin1String("cookie")) continue;
                if (name == QLatin1String("authorization") && !(asked.isEmpty() ? sameHost : throughRelay)) continue;
                if (!resend && name == QLatin1String("content-type")) continue;
                if (it.key() != kThroughRelay) nextHeaders.insert(it.key(), it.value());
            }
            if (throughRelay) nextHeaders.insert(kThroughRelay, next.toString(QUrl::FullyEncoded));
            return fetchViaQt(resend ? type : GET, throughRelay ? urlStr : next.toString(QUrl::FullyEncoded), nextHeaders,
                              resend ? postData : QByteArray(), nextAddress, redirects + 1);
        }
        raw.failed = true;
        raw.detail = redirects >= kMaxRedirects ? QStringLiteral("Too many redirects")
                                                : QStringLiteral("Redirect to %1 refused").arg(next.scheme());
        raw.error = redirects >= kMaxRedirects ? QObject::tr("Too many redirects from %1.").arg(page.host())
                                               : QObject::tr("%1 redirected to an address that cannot be used.").arg(page.host());
        return raw;
    }

    if (const QVariant status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute); status.isValid())
        raw.code = status.toInt();

    for (const QByteArray &header : reply->rawHeaderList())
        raw.headers[QString::fromUtf8(header)] = QString::fromUtf8(reply->rawHeader(header));
    raw.body = std::move(capped);
    if (m_sink && reply->isOpen()) feedSink();
    if (reply->isOpen() && !truncated && !streamCode) raw.body += reply->readAll();

    const QNetworkReply::NetworkError error = truncated ? QNetworkReply::NoError : reply->error();
    raw.failed = error != QNetworkReply::NoError;
    raw.deadHost = isDeadHost(error);
    raw.hostNotFound = error == QNetworkReply::HostNotFoundError;
    raw.netError = int(error);
    if (error == QNetworkReply::TimeoutError) {
        DnsOverHttps::doubt(parsedUrl.host());
        QMutexLocker lock(&g_silencesMutex);
        ++g_silences[parsedUrl.host()];
    }
    raw.detail = reply->errorString();
    if (raw.failed)
        raw.error = raw.code >= 400 ? httpMessage(raw.code, parsedUrl.host()) : networkMessage(int(error), parsedUrl.host());
    reply->deleteLater();
    return raw;
}

Client::Raw Client::fetchInBrowser(const QString &urlStr, bool binary, const QMap<QString, QString> &headers) {
    const Cloudflare::PageFetch page =
        Cloudflare::fetchInBrowser(QUrl(urlStr), m_cancel, Cloudflare::kSolveTimeoutMs, binary,
                                   headers, m_session);
    Raw raw;
    if (page.code == 0) {
        raw.detail = page.detail;
        raw.error = page.error.isEmpty() ? QObject::tr("Could not reach %1 through the web engine.").arg(QUrl(urlStr).host())
                                         : page.error;
        raw.failed = true;
        return raw;
    }
    raw.code = page.code;
    raw.failed = page.code >= 400;
    raw.headers = page.headers;
    raw.finalUrl = page.finalUrl;
    raw.error = raw.failed && page.error.isEmpty() ? httpMessage(page.code, QUrl(urlStr).host()) : page.error;
    raw.body = binary ? page.bytes : page.body.toUtf8();
    return raw;
}

static QMutex g_relayMutex;
static QString g_relay;
static std::atomic<qint64> g_relayRestsUntil = 0;

void Client::setRelay(const QString &address) {
    QMutexLocker lock(&g_relayMutex);
    g_relay = address;
    g_relayRestsUntil = 0;
}

QString Client::relay() {
    QMutexLocker lock(&g_relayMutex);
    return g_relay;
}

// with the secret in the first request, which Qt would send only after a refusal
static QString addressedToRelay(const QString &relay, const QString &target, QMap<QString, QString> &headers) {
    QUrl url(relay);
    headers[kThroughRelay] = target;
    if (!url.userInfo().isEmpty())
        headers[QStringLiteral("Authorization")] = QStringLiteral("Basic ") + QString::fromLatin1((url.userName(QUrl::FullyDecoded) + QLatin1Char(':') + url.password(QUrl::FullyDecoded)).toUtf8().toBase64());
    url.setUserInfo({});
    return url.toString(QUrl::FullyEncoded);
}

static bool refusedByRelay(const Client::Response &response) {
    return response.code == 401 && response.header("WWW-Authenticate").contains(QLatin1String("relay"));
}

QString Client::relayStanding() const {
    const QString address = relay();
    if (address.isEmpty()) return {};
    QMap<QString, QString> headers{{"User-Agent", kFirefoxUserAgent}};
    // a page that tells the country it is asked from
    const QString url = addressedToRelay(address, QStringLiteral("https://api.bilibili.com/x/web-interface/zone"), headers);
    const Response answer = Client(m_cancel, false).get(url, headers);
    if (isCancelled()) return {};
    if (answer.code <= 0) return QObject::tr("The relay did not respond");
    if (refusedByRelay(answer)) return QObject::tr("The relay refused the secret in the address");
    const QJsonObject place = answer.toJsonObject()["data"].toObject();
    if (place.isEmpty()) return QObject::tr("The relay answered with an error (%1)").arg(answer.code);
    g_relayRestsUntil = 0;
    return place["country_code"].toInt() == 86 ? QObject::tr("The relay works") : QObject::tr("The relay works, but stands outside mainland China");
}

Client::Response Client::request(int type, const QString &urlStr, const QMap<QString, QString> &headersMap, const QByteArray &postData, bool binary) {
    const QString relay = Client::relay();
    if (relay.isEmpty() || m_sink || !relayed(QUrl(urlStr)) || QDateTime::currentMSecsSinceEpoch() < g_relayRestsUntil)
        return ask(type, urlStr, headersMap, postData, binary);
    // nothing from a relay that is down or was given another secret
    const auto throughIt = [&]() -> std::optional<Response> {
        QMap<QString, QString> headers = headersMap;
        const QString address = addressedToRelay(relay, urlStr, headers);
        Response response = ask(type, address, headers, postData, binary);
        const bool down = response.code <= 0;
        if (isCancelled() || (!down && !refusedByRelay(response))) return response;
        logWarn() << "Web" << "The relay in China" << (down ? "did not respond." : "refused its secret.") << "Its sites are asked directly for a minute.";
        g_relayRestsUntil = QDateTime::currentMSecsSinceEpoch() + 60000;
        return {};
    };
    if (m_relayFirst) {
        const std::optional<Response> answer = throughIt();
        return answer ? *answer : ask(type, urlStr, headersMap, postData, binary);
    }
    const Response direct = ask(type, urlStr, headersMap, postData, binary);
    // one that got no answer may still have acted, so only a GET is asked again
    const bool refused = direct.code == 403 || direct.code == 451 || (type == GET && direct.code <= 0);
    if (!refused || isCancelled()) return direct;
    const QString why = lastError();
    if (const std::optional<Response> answer = throughIt(); answer && answer->code >= 200 && answer->code < 400) return *answer;
    setLastError(why, direct.code);
    return direct;
}

Client::Response Client::ask(int type, const QString &urlStr, const QMap<QString, QString> &headersMap, const QByteArray &postData, bool binary) {
    if (!standIn.isEmpty() && !urlStr.startsWith(standIn) && QUrl(urlStr).host() != QLatin1String("127.0.0.1"))
        return ask(type, standIn + QLatin1Char('/') + urlStr.section(QStringLiteral("://"), 1), headersMap, postData, binary);
    constexpr qint64 kMaxWaitMs = 60000;
    const QString host = QUrl(urlStr).host();
    const bool mayWait = !QThread::isMainThread();
    const CancelToken &shutdown = Cloudflare::shutdownToken();
    QElapsedTimer waited;
    waited.start();
    bool retried = false;
    for (;;) {
        while (mayWait && !isCancelled() && !shutdown.isCancelled()
               && QDateTime::currentMSecsSinceEpoch() < resumeAtMs(host))
            QThread::msleep(50);
        bool transient = false;
        Response response = requestOnce(type, urlStr, headersMap, postData, binary, &transient, retried, !retried && mayWait);
        if (transient && !retried && mayWait && !isCancelled() && !shutdown.isCancelled()) {
            retried = true;
            for (int slept = 0; slept < retryDelayMs && !isCancelled() && !shutdown.isCancelled(); slept += 50)
                QThread::msleep(50);
            continue;
        }
        if (response.code != 429 || isCancelled()) return response;
        const int waitMs = retryAfterMs(response.headers);
        if (!mayWait || shutdown.isCancelled() || waited.elapsed() + waitMs > kMaxWaitMs) {
            response.error = setLastError(httpMessage(429, host), 429);
            if (m_verbose && !shutdown.isCancelled()) logWarn() << "Web" << host << "is still rate limiting; giving up";
            return response;
        }
        const qint64 at = QDateTime::currentMSecsSinceEpoch();
        // one toast a pause, however many requests it holds, only where the user waits
        if (m_verbose && resumeAtMs(host) <= at)
            MainWindow::instance().reportInfo(QObject::tr("%1 is limiting requests. Trying again in %2 s.")
                                                  .arg(m_provider.isEmpty() ? host : m_provider).arg(waitMs / 1000));
        pauseHost(host, at + waitMs + 250);
        logInfo() << "Web" << host << "is rate limiting; trying again in" << waitMs / 1000 << "s";
    }
}

Client::Response Client::requestOnce(int type, const QString &urlStr, const QMap<QString, QString> &headersMap, const QByteArray &postData,
                                     bool binary, bool *transient, bool retrying, bool mayRetry) {
    if (urlStr.isEmpty() || isCancelled()) return {};

    const QUrl parsedUrl(urlStr);
    const QString host = parsedUrl.host();
    if (!parsedUrl.isValid() || host.isEmpty() || (parsedUrl.scheme() != "https" && parsedUrl.scheme() != "http")) {
        Response response;
        response.error = setLastError(QObject::tr("Invalid web address."));
        return response;
    }

    auto blocked = [this](const Raw &raw) {
        return m_bypass && Cloudflare::servedByProtectedEdge(raw.headers)
            && Cloudflare::isBlocked(raw.code, raw.headers,
                                     QString::fromUtf8(raw.body.left(Cloudflare::kBodyScanBytes)));
    };
    QElapsedTimer clock;
    clock.start();
    QStringList codes;
    auto logged = [&](Raw raw) {
        if (isCancelled()) return raw;
        ProviderHealth::record(m_provider, raw.code >= 200 && raw.code < 400 && !raw.failed,
                               clock.elapsed());
        codes << QString::number(raw.code);
        return raw;
    };

    const bool viaBrowser = m_bypass && type == GET && Cloudflare::browserBound(host, m_session);
    bool usedBrowser = viaBrowser;
    const QString pinned = viaBrowser ? QString() : placeOf(host, m_cancel);
    if (isCancelled()) return {};
    Raw raw = logged(viaBrowser ? fetchInBrowser(urlStr, binary, headersMap)
                                : fetchViaQt(type, urlStr, headersMap, postData, pinned));
    if (isCancelled()) return {};

    if (!viaBrowser && raw.hostNotFound && QHostAddress(host).isNull()) {
        if (const QString address = DnsOverHttps::resolve(host, m_cancel); !address.isEmpty()) {
            raw = logged(fetchViaQt(type, urlStr, headersMap, postData, address));
            if (isCancelled()) return {};
        }
    }

    if (!viaBrowser && blocked(raw)) {
        Cloudflare::markBlocked(host);
        // solve and request in one go, as a new TLS fingerprint is challenged again
        const QUrl challengeUrl = raw.finalUrl.isEmpty() ? parsedUrl : raw.finalUrl;
        if (type == GET) {
            usedBrowser = true;
            raw = logged(fetchInBrowser(challengeUrl.toString(), binary, headersMap));
            if (isCancelled()) return {};
        } else if (!Cloudflare::solveChallenge(challengeUrl, m_cancel, Cloudflare::kSolveTimeoutMs,
                                               m_session).isEmpty()) {
            raw = logged(fetchViaQt(type, urlStr, headersMap, postData, pinned));
            if (isCancelled()) return {};
        }
        if (blocked(raw)) {
            raw.failed = true;
            if (raw.error.isEmpty())
                raw.error = QObject::tr("%1 still blocks access after the check passed.").arg(host);
        }
    }

    // OleVod says too many requests with a 401, AllAnime with a 200
    if ((raw.code == 401 && raw.body.contains("请求太频繁"))
        || (raw.code == 200 && raw.body.startsWith(R"({"errors":[{"message":"Too many requests)"))) raw.code = 429;

    const bool retryable = (type == GET || (type == POST && m_postsAsk)) && raw.failed && !m_sink && !usedBrowser
                           && !(m_bypass && Cloudflare::servedByProtectedEdge(raw.headers))
                           // a request given longer than usual has had its second try
                           && ((raw.netError == QNetworkReply::TimeoutError && m_timeoutMs <= usualTimeoutMs)
                               || raw.netError == QNetworkReply::RemoteHostClosedError
                               || raw.code == 502 || raw.code == 503 || raw.code == 504);
    if (transient) *transient = retryable;

    if (m_verbose) {
        // one log line a request; a retry or a 429 wait is the caller's to report
        const bool failed = raw.failed || raw.code >= 400;
        const bool settled = !failed || raw.code == 429 || (retryable && mayRetry);
        QString line = QStringLiteral("%1 %2 %3").arg(QLatin1String(k_typeNames[type])).arg(raw.code)
                                                    .arg(parsedUrl.toString(QUrl::RemoveUserInfo));
        if (codes.size() > 1) line += QStringLiteral(" (tried %1)").arg(codes.join(QStringLiteral(", ")));
        if (usedBrowser) line += QStringLiteral(" via the browser");
        if (retrying) line += QStringLiteral(" after a retry");
        if (failed && !(raw.detail.isEmpty() ? raw.error : raw.detail).isEmpty())
            line += QStringLiteral(" · ") + (raw.detail.isEmpty() ? raw.error : raw.detail);
        if (retryable && mayRetry) line += QStringLiteral("; trying once more");
        Log(settled ? LogListModel::Debug : LogListModel::Warning) << "Web" << line;
    }

    Response response;
    response.code = raw.code;
    response.deadHost = raw.deadHost;
    response.error = raw.failed ? raw.error : QString();
    setLastError(!response.error.isEmpty() || raw.code < 400 ? response.error : httpMessage(raw.code, host), raw.code);
    response.finalUrl = raw.finalUrl;
    response.headers = raw.headers;
    if (raw.failed) {
        if (!binary) response.errorBody = QString::fromUtf8(raw.body.left(8192));
        return response;
    }
    if (binary) response.bytes = raw.body;
    else        response.body  = QString::fromUtf8(raw.body);
    return response;
}

namespace {
QByteArray run(const QByteArray &input, int windowBits) {
    if (input.isEmpty()) return {};
    z_stream stream{};
    if (inflateInit2(&stream, windowBits) != Z_OK) return {};
    stream.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(input.constData()));
    stream.avail_in = uInt(input.size());

    QByteArray out;
    QByteArray chunk(64 * 1024, Qt::Uninitialized);
    int status = Z_OK;
    do {
        stream.next_out = reinterpret_cast<Bytef *>(chunk.data());
        stream.avail_out = uInt(chunk.size());
        status = inflate(&stream, Z_NO_FLUSH);
        if (status != Z_OK && status != Z_STREAM_END && status != Z_BUF_ERROR) break;
        out.append(chunk.constData(), chunk.size() - qsizetype(stream.avail_out));
        if (out.size() > 32 * 1024 * 1024) { status = Z_DATA_ERROR; break; }
        // a full chunk may still hold back the end of the stream
    } while (status != Z_STREAM_END && (stream.avail_in > 0 || stream.avail_out == 0));
    inflateEnd(&stream);
    return status == Z_STREAM_END ? out : QByteArray();
}
}

QByteArray Decompress::rawDeflate(const QByteArray &input) { return run(input, -MAX_WBITS); }

namespace {

constexpr int kWindow = 60;

struct Record {
    QList<bool>   outcomes;
    QList<qint64> latencies;
};

QMutex g_mutex;
QHash<QString, Record> g_records;

template <typename T>
void push(QList<T> &list, T value) {
    list.append(value);
    if (list.size() > kWindow) list.removeFirst();
}

}

void ProviderHealth::record(const QString &owner, bool ok, qint64 elapsedMs) {
    if (owner.isEmpty()) return;
    QMutexLocker lock(&g_mutex);
    Record &entry = g_records[owner];
    push(entry.outcomes, ok);
    if (ok && elapsedMs >= 0) push(entry.latencies, elapsedMs);
}

QVariantMap ProviderHealth::statsFor(const QString &owner) {
    QMutexLocker lock(&g_mutex);
    const auto it = g_records.constFind(owner);
    if (it == g_records.constEnd() || it->outcomes.isEmpty()) return {};

    const int total = int(it->outcomes.size());
    qint64 median = 0;
    if (!it->latencies.isEmpty()) {
        QList<qint64> sorted = it->latencies;
        std::sort(sorted.begin(), sorted.end());
        median = sorted.at(sorted.size() / 2);
    }

    // judged by the last few, so an outage shows at once and clears as soon
    const QList<bool> recent = it->outcomes.last(qMin(total, 5));
    return {
        {QStringLiteral("failing"), total >= 3 && recent.count(false) * 2 > recent.size()},
        {QStringLiteral("requests"), total},
        {QStringLiteral("failures"), it->outcomes.count(false)},
        {QStringLiteral("medianMs"), median},
    };
}

void ProviderHealth::reset(const QString &owner) {
    QMutexLocker lock(&g_mutex);
    if (owner.isEmpty()) g_records.clear();
    else                 g_records.remove(owner);
}

namespace {

struct Entry {
    QString address;
    qint64  expiresAt = 0;
};

QMutex g_dnsMutex;
QHash<QString, Entry> g_overHttps;
QHash<QString, Entry> g_systemChecks;
QSet<QString> g_filteredDomains;

// roughly the registrable domain, taking a suffix such as co.uk as one
QString domainOf(const QString &host) {
    static const QSet<QString> generic{"ac", "co", "com", "edu", "go", "gov", "ne", "net", "or", "org"};
    const QStringList labels = host.split(QLatin1Char('.'));
    const qsizetype n = labels.size();
    const bool countrySuffix = n >= 3 && labels[n - 1].size() == 2 && generic.contains(labels[n - 2]);
    return labels.mid(qMax<qsizetype>(0, n - (countrySuffix ? 3 : 2))).join(QLatin1Char('.'));
}

bool lookup(const QHash<QString, Entry> &cache, const QString &host, QString &address) {
    QMutexLocker lock(&g_dnsMutex);
    const auto it = cache.constFind(host);
    if (it == cache.constEnd() || it->expiresAt <= QDateTime::currentMSecsSinceEpoch()) return false;
    address = it->address;
    return true;
}

void remember(QHash<QString, Entry> &cache, const QString &host, const QString &address, int minutes) {
    QMutexLocker lock(&g_dnsMutex);
    cache.insert(host, {address, QDateTime::currentMSecsSinceEpoch() + minutes * 60 * 1000});
}

}

QString DnsOverHttps::resolve(const QString &host, const CancelToken &cancel) {
    QString address;
    if (lookup(g_overHttps, host, address)) return address;

    Client resolver(cancel, false);
    // a healthy one answers in a tenth of a second
    resolver.setBypassEnabled(false).setStrictTls(true).setTimeout(3000);
    for (const char *endpoint : {"https://1.1.1.1/dns-query", "https://8.8.8.8/resolve"}) {
        const auto answer = resolver.get(QLatin1String(endpoint), {{"Accept", "application/dns-json"}},
                                         {{"name", host}, {"type", "A"}});
        for (const QJsonValue &record : answer.toJsonObject().value("Answer").toArray())
            if (record.toObject().value("type").toInt() == 1) {
                address = record.toObject().value("data").toString();
                break;
            }
        if (!address.isEmpty() || resolver.isCancelled()) break;
    }
    if (resolver.isCancelled()) return {};
    if (!address.isEmpty()) {
        logInfo() << "Web" << host << "does not resolve here; reaching it at" << address
                  << "from DNS over HTTPS";
        QMutexLocker lock(&g_dnsMutex);
        g_filteredDomains.insert(domainOf(host));
    }
    remember(g_overHttps, host, address, address.isEmpty() ? 1 : 10);
    return address;
}

QString DnsOverHttps::cachedAddress(const QString &host) {
    QString address;
    return lookup(g_overHttps, host, address) ? address : QString();
}

namespace {

QThreadPool &lookupPool() {
    static QThreadPool pool;
    static const bool ready = [] {
        pool.setMaxThreadCount(8);
        pool.setExpiryTimeout(kIdleThreadMs);
        return true;
    }();
    Q_UNUSED(ready);
    return pool;
}

// off QML's image thread, whose wait loop deletes the job; one lookup a host
QString resolveElsewhere(const QString &host, const CancelToken &cancel) {
    static QHash<QString, std::shared_future<QString>> running;
    std::shared_future<QString> address;
    {
        const QMutexLocker lock(&g_dnsMutex);
        address = running.value(host);
        if (!address.valid()) {
            auto task = std::make_shared<std::packaged_task<QString()>>([host] {
                const QString found = DnsOverHttps::resolve(host, Cloudflare::shutdownToken());
                const QMutexLocker lock(&g_dnsMutex);
                running.remove(host);
                return found;
            });
            address = task->get_future().share();
            running.insert(host, address);
            lookupPool().start([task] { (*task)(); });
        }
    }
    while (address.wait_for(std::chrono::milliseconds(25)) != std::future_status::ready)
        if (cancel.isCancelled()) return {};
    return address.get();
}

// a proxy resolves hosts itself
bool viaProxy(const QString &host) {
    const QList<QNetworkProxy> ways = QNetworkProxyFactory::proxyForQuery(QNetworkProxyQuery(QUrl(QStringLiteral("https://%1/").arg(host))));
    return !ways.isEmpty() && ways.constFirst().type() != QNetworkProxy::NoProxy && ways.constFirst().type() != QNetworkProxy::DefaultProxy;
}

}

bool DnsOverHttps::waitForLookups(QDeadlineTimer deadline) {
    return lookupPool().waitForDone(deadline);
}

QString DnsOverHttps::addressIfSystemFails(const QString &host, const CancelToken &cancel) {
    if (host.isEmpty() || !QHostAddress(host).isNull()) return {};
    QString address;
    if (lookup(g_systemChecks, host, address)) return address.isEmpty() || viaProxy(host) ? QString() : address;
    if (viaProxy(host)) return {};
    bool filtered = false;
    {
        QMutexLocker lock(&g_dnsMutex);
        filtered = g_filteredDomains.contains(domainOf(host));
    }
    // a name server can take 11 s to say it knows nothing, longer than a request waits
    constexpr int kPatientMs = 1200;
    if (!filtered && Platform::resolves(host, kPatientMs, [&cancel] { return cancel.isCancelled(); })) {
        remember(g_systemChecks, host, {}, 10);
        return {};
    }
    if (cancel.isCancelled()) return {};
    address = resolveElsewhere(host, cancel);
    if (cancel.isCancelled()) return {};
    remember(g_systemChecks, host, address, address.isEmpty() ? 1 : 10);
    return address;
}

void DnsOverHttps::doubt(const QString &host) {
    QMutexLocker lock(&g_dnsMutex);
    if (const auto it = g_systemChecks.constFind(host); it != g_systemChecks.cend() && it->address.isEmpty()) g_systemChecks.erase(it);
}

void DnsOverHttps::pin(QNetworkRequest &request, const QString &address) {
    QUrl target = request.url();
    const QString host = target.host();
    const QByteArray authority = target.authority(QUrl::FullyEncoded).toUtf8();
    target.setHost(address);
    request.setUrl(target);
    request.setPeerVerifyName(host);
    request.setRawHeader("Host", authority);
    // HTTP/2 sends the address as :authority; hdslb 403s
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
}

void Client::sleep(int ms) const {
    QElapsedTimer clock;
    clock.start();
    for (qint64 left = ms; !isCancelled() && left > 0; left = ms - clock.elapsed())
        QThread::msleep(uint(std::min<qint64>(50, left)));
}

static QNetworkRequest imageRequest(const QNetworkRequest &request) {
    QNetworkRequest image(request);
    const QString host = request.url().host();
    if (host.endsWith("youtube-anime.com") && !request.hasRawHeader("Referer"))
        image.setRawHeader("Referer", "https://youtu-chan.com/");

    if (const QString clearedAgent = Cloudflare::hostUserAgent(host); !clearedAgent.isEmpty())
        image.setRawHeader("User-Agent", clearedAgent.toUtf8());
    else if (!request.hasRawHeader("User-Agent"))
        image.setRawHeader("User-Agent", kChromeUserAgent);
    if (!request.hasRawHeader("Accept"))
        image.setRawHeader("Accept", "*/*");

    if (Cloudflare::behindCloudflare(host))
        image.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::PreferCache);

    if (const QString address = DnsOverHttps::addressIfSystemFails(host, Cloudflare::shutdownToken()); !address.isEmpty())
        DnsOverHttps::pin(image, address);
    return image;
}

namespace {

class ImageAccessManager : public QNetworkAccessManager {
public:
    using QNetworkAccessManager::QNetworkAccessManager;

protected:
    QNetworkReply *createRequest(Operation op, const QNetworkRequest &req, QIODevice *outgoingData) override {
        if (op == GetOperation && Cloudflare::browserBound(req.url().host())) {
            // a poster the engine fetched before comes from the disk cache
            if (const QNetworkCacheMetaData meta = cache() ? cache()->metaData(req.url()) : QNetworkCacheMetaData();
                meta.isValid() && meta.expirationDate() > QDateTime::currentDateTimeUtc()) {
                QNetworkRequest cached(req);
                cached.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysCache);
                return QNetworkAccessManager::createRequest(op, cached, outgoingData);
            }
            return Cloudflare::createBrowserReply(req, this);
        }
        return QNetworkAccessManager::createRequest(op, imageRequest(req), outgoingData);
    }
};

class ImageAccessManagerFactory : public QQmlNetworkAccessManagerFactory {
public:
    QNetworkAccessManager *create(QObject *parent) override {
        auto *manager = new ImageAccessManager(parent);
        manager->setCookieJar(new Cloudflare::ProxyCookieJar(manager));

        const QString cacheDir = Settings::tempDir() + QStringLiteral("/images");
        QDir().mkpath(cacheDir);
        auto *diskCache = new QNetworkDiskCache(manager);
        diskCache->setCacheDirectory(cacheDir);
        diskCache->setMaximumCacheSize(300LL * 1024 * 1024);
        manager->setCache(diskCache);
        return manager;
    }
};

}

QQmlNetworkAccessManagerFactory *imageNetworkFactory() {
    static ImageAccessManagerFactory factory;
    return &factory;
}
