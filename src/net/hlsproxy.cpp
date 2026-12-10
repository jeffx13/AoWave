#include "net/hlsproxy.h"
#include "app/logger.h"
#include "system/platform.h"
#include "net/cloudflare.h"
#include "net/client.h"
#include <QCoreApplication>
#include <QTcpSocket>
#include <QUrl>
#include <QUrlQuery>
#include <QDateTime>
#include <QHash>
#include <QElapsedTimer>
#include <QRandomGenerator>
#include <QCryptographicHash>
#include <QMessageAuthenticationCode>
#include <QRegularExpression>

HlsProxy *HlsProxy::s_instance = nullptr;

static const QByteArray kUserAgent = kFirefoxUserAgent;

HlsProxy::HlsProxy(QObject *parent) : QTcpServer(parent) {
    s_instance = this;
    m_secret.resize(32);
    auto *words = reinterpret_cast<quint32 *>(m_secret.data());
    QRandomGenerator::system()->generate(words, words + 8);
    start(16);
    m_downloads.reset(new HlsProxy(m_secret, false));
    m_checks.reset(new HlsProxy(m_secret, true));
}

// a piece that waits for its turn keeps its worker, and so does a server that does not answer
HlsProxy::HlsProxy(const QByteArray &secret, bool forChecks) : m_secret(secret), m_forChecks(forChecks) { start(48); }

void HlsProxy::start(int workers) {
    m_pool.setMaxThreadCount(workers);
    m_pool.setExpiryTimeout(kIdleThreadMs);
    if (listen(QHostAddress::LocalHost, 0))
        m_port.store(serverPort());
    else
        logWarn() << "Player" << "The stream relay could not listen:" << errorString();

    QObject::connect(qApp, &QCoreApplication::aboutToQuit, this, [this] {
        close();
        m_cancel.cancel();
    });
}

HlsProxy::~HlsProxy() {
    close();
    m_cancel.cancel();
    m_pool.waitForDone();
    if (s_instance == this) s_instance = nullptr;
}

static QString pct(const QString &s) { return QString::fromUtf8(QUrl::toPercentEncoding(s)); }

// any program can reach loopback, so only signed URLs are served
static QByteArray sign(const QByteArray &secret, const QString &url, const QString &ref, const QString &origin) {
    QMessageAuthenticationCode mac(QCryptographicHash::Sha256, secret);
    mac.addData(url.toUtf8());
    mac.addData("\x1f");
    mac.addData(ref.toUtf8());
    mac.addData("\x1f");
    mac.addData(origin.toUtf8());
    return mac.result().left(16).toHex();
}

static bool sameSignature(const QByteArray &expected, const QByteArray &given) {
    if (expected.size() != given.size()) return false;
    char diff = 0;
    for (qsizetype i = 0; i < expected.size(); ++i) diff |= char(expected[i] ^ given[i]);
    return diff == 0;
}

// gapMs, the pace between two pieces, travels with the addresses of the stream that asked for it
static QString proxyUrl(quint16 port, const QByteArray &secret, const char *endpoint,
                        const QString &url, const QString &ref, const QString &origin, int gapMs = 0) {
    QString out = QString("http://127.0.0.1:%1/%2?u=%3&r=%4").arg(port).arg(QLatin1String(endpoint), pct(url), pct(ref));
    if (!origin.isEmpty()) out += "&o=" + pct(origin);
    if (gapMs > 0) out += "&g=" + QString::number(gapMs);
    return out + "&s=" + QString::fromLatin1(sign(secret, url, ref, origin));
}

QString HlsProxy::playlistUrl(const QString &m3u8Url, const QString &referer, const QString &origin) {
    quint16 p = m_port.load();
    if (p == 0) return m3u8Url;
    return proxyUrl(p, m_secret, "p.m3u8", m3u8Url, referer, origin);
}

QString HlsProxy::byLane(const QString &url, const HlsProxy *lane) const {
    const auto address = [](const HlsProxy &relay) { return QStringLiteral("http://127.0.0.1:%1/").arg(relay.m_port.load()); };
    const QString mine = address(*this);
    return lane && lane->m_port.load() != 0 && url.startsWith(mine) ? address(*lane) + url.mid(mine.size()) : url;
}

QString HlsProxy::forDownload(const QString &url, int piecesPerSecond) {
    QString out = byLane(url, m_downloads.get());
    if (out != url && piecesPerSecond > 0) out += "&g=" + QString::number(1000 / piecesPerSecond);
    return out;
}

QString HlsProxy::hostOf(const QString &url) {
    const QUrl parsed(url);
    const QString relayed = parsed.host() == QLatin1String("127.0.0.1") ? QUrlQuery(parsed).queryItemValue(QStringLiteral("u"), QUrl::FullyDecoded) : QString();
    return relayed.isEmpty() ? parsed.host() : QUrl(relayed).host();
}

QDeadlineTimer HlsProxy::takeTurn(int gap) {
    if (gap <= 0) return {};
    QMutexLocker lock(&m_paceMutex);
    const QDeadlineTimer turn = qMax(QDeadlineTimer::current(), m_nextTurn);
    m_nextTurn = turn + gap;
    return turn;
}

// a stream's qualities, and each piece mapped to the same stretch in all of them
struct Stream {
    QStringList qualities;
    QString ref, origin;
    int triesLeft = 3;  // at reading every quality's list
    QHash<QString, QStringList> twins;
};
static QMutex g_streamsMutex;
static QList<Stream> g_streams;  // the last few, newest first

static QString rewritePlaylist(const QString &content, const QString &base, const QString &ref,
                               const QString &origin, int gap, quint16 port, const QByteArray &secret) {
    static const QRegularExpression uriRe(QStringLiteral(R"RX(URI="([^"]+)")RX"));
    const QUrl baseUrl(base);
    QStringList out, qualities;
    bool variant = false;
    for (const QString &line : content.split('\n')) {
        QString t = line.trimmed();
        if (t.isEmpty()) continue;
        if (t.startsWith('#')) {
            if (t.startsWith("#EXT-X-STREAM-INF")) variant = true;
            // keys, init segments and renditions 403 without our Referer
            const bool media = t.startsWith("#EXT-X-MEDIA");
            if (media || t.startsWith("#EXT-X-KEY") || t.startsWith("#EXT-X-SESSION-KEY") || t.startsWith("#EXT-X-MAP")) {
                const auto m = uriRe.match(t);
                if (m.hasMatch()) {
                    const QString abs = baseUrl.resolved(QUrl(m.captured(1))).toString();
                    const char *endpoint = media && abs.split('?').first().endsWith(".m3u8") ? "p.m3u8" : "k.bin";
                    t.replace(m.capturedStart(1), m.capturedLength(1), proxyUrl(port, secret, endpoint, abs, ref, origin, gap));
                }
            }
            out << t;
            continue;
        }
        const QString abs = baseUrl.resolved(QUrl(t)).toString();
        const QString path = abs.split('?').first();
        // a variant is a playlist even where a host drops the .m3u8
        const char *endpoint = variant || path.endsWith(".m3u8")                 ? "p.m3u8"
                             : (path.endsWith(".m4s") || path.endsWith(".mp4"))  ? "k.bin"
                                                                                 : "s.ts";
        if (variant) qualities << abs;
        variant = false;
        out << proxyUrl(port, secret, endpoint, abs, ref, origin, gap);
    }
    if (qualities.size() > 1) {
        QMutexLocker lock(&g_streamsMutex);
        if (std::none_of(g_streams.cbegin(), g_streams.cend(), [&](const Stream &known) { return known.qualities == qualities; }))
            g_streams.prepend({qualities, ref, origin});
        if (g_streams.size() > 4) g_streams.removeLast();
    }
    return out.join('\n');
}

static int tsOffset(const QByteArray &d) {
    const int lim = std::min<int>(int(d.size()) - 188 * 3, 8192);
    for (int o = 0; o < lim; ++o) {
        if (quint8(d[o]) == 0x47 && quint8(d[o + 188]) == 0x47 &&
            quint8(d[o + 376]) == 0x47 && quint8(d[o + 564]) == 0x47)
            return o;
    }
    return 0;
}

struct Fetched {
    int code = 0;
    QByteArray data;
    QByteArray contentRange;
    bool failed = false;
    qint64 expected = -1;
    // where a redirect led, which a playlist's relative addresses are read against
    QUrl finalUrl;
    // video pieces kept on an image host, as pictures
    bool disguised = false;
    QString error;
};

static bool cutOff(const Fetched &f, qint64 received) {
    if (!f.failed) return false;
    return f.expected >= 0 ? received < f.expected : true;
}

static QMutex g_goneMutex;
static QHash<QString, qint64> g_gone;

static bool isGone(const QString &url) {
    QMutexLocker lock(&g_goneMutex);
    const auto it = g_gone.constFind(url);
    return it != g_gone.cend() && QDateTime::currentMSecsSinceEpoch() < it.value();
}

static void markGone(const QString &url) {
    QMutexLocker lock(&g_goneMutex);
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    g_gone.removeIf([now](const auto &entry) { return entry.value() < now; });
    g_gone.insert(url, now + 60000);
}

static Fetched fetch(const QString &url, const QString &referer, const QString &origin,
                     const QByteArray &range = {}, int timeoutMs = 0,
                     const CancelToken &cancel = {}, Client::Sink sink = {}) {
    QMap<QString, QString> headers{{QStringLiteral("User-Agent"), QString::fromLatin1(kUserAgent)}};
    if (!referer.isEmpty()) headers[QStringLiteral("Referer")] = referer;
    if (!origin.isEmpty())  headers[QStringLiteral("Origin")] = origin;
    if (!range.isEmpty())   headers[QStringLiteral("Range")] = QString::fromLatin1(range);
    Cloudflare::applyClearanceHeaders(QUrl(url), headers);

    Client client(cancel, false);
    if (timeoutMs > 0) client.setTimeout(timeoutMs);
    if (sink) client.setSink(std::move(sink));
    const Client::Response response = client.getBytes(url, headers);

    Fetched f;
    f.code = response.code;
    f.data = response.bytes;
    f.contentRange = response.header("Content-Range").toLatin1();
    f.error = response.error;
    f.failed = !f.error.isEmpty();
    f.disguised = response.header("Content-Type").startsWith(QLatin1String("image/"), Qt::CaseInsensitive);
    f.finalUrl = response.finalUrl;
    bool known = false;
    f.expected = response.header("Content-Length").toLongLong(&known);
    if (!known) f.expected = -1;
    return f;
}

static Fetched fetchPlaylist(const QString &url, const QString &referer, const QString &origin,
                             const CancelToken &cancel) {
    constexpr int kBuildTimeoutMs = 45000;
    struct Entry { QByteArray data; int code = 0; qint64 at = 0; QUrl finalUrl; };
    static QMutex mutex;
    static QHash<QString, Entry> cache;
    constexpr qint64 kTtlMs = 90000;

    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    {
        QMutexLocker lock(&mutex);
        const auto it = cache.constFind(url);
        if (it != cache.constEnd() && now - it->at < kTtlMs) return {it->code, it->data, {}, false, -1, it->finalUrl};
    }

    const Fetched f = fetch(url, referer, origin, {}, kBuildTimeoutMs, cancel);
    const bool cacheable = f.code >= 200 && f.code < 400 && !f.data.isEmpty()
                           && (f.data.contains("#EXT-X-ENDLIST") || f.data.contains("#EXT-X-STREAM-INF"));
    if (cacheable) {
        QMutexLocker lock(&mutex);
        if (cache.size() > 32) cache.clear();
        cache.insert(url, {f.data, f.code, now, f.finalUrl});
    }
    return f;
}

// each quality loses pieces of its own, so the same stretch is looked up in all
static QStringList twinsOf(const QString &piece, const CancelToken &cancel) {
    // one reads the lists at a time, while a stream just opened can still be added
    static QMutex reading;
    QMutexLocker turn(&reading);
    const QList<Stream> streams = [] { QMutexLocker lock(&g_streamsMutex); return g_streams; }();
    for (Stream stream : streams) {
        if (stream.triesLeft > 0) {
            QHash<QString, QStringList> places;  // by start and length, since a quality may be cut elsewhere
            bool whole = true;
            for (const QString &quality : std::as_const(stream.qualities)) {
                const Fetched list = fetchPlaylist(quality, stream.ref, stream.origin, cancel);
                whole = whole && !list.data.isEmpty();
                // these pieces need more than their own address
                if (list.data.contains("#EXT-X-KEY") || list.data.contains("#EXT-X-MAP") || list.data.contains("#EXT-X-BYTERANGE")) continue;
                const QUrl base = list.finalUrl.isValid() ? list.finalUrl : QUrl(quality);
                double at = 0;
                QString length;
                for (const QString &line : QString::fromUtf8(list.data).split(QLatin1Char('\n'))) {
                    const QString entry = line.trimmed();
                    if (entry.startsWith(QLatin1String("#EXTINF:"))) length = entry.mid(8).section(QLatin1Char(','), 0, 0);
                    if (entry.isEmpty() || entry.startsWith(QLatin1Char('#'))) continue;
                    places[QString::number(at, 'f', 2) + QLatin1Char('+') + length] << base.resolved(QUrl(entry)).toString();
                    at += length.toDouble();
                }
            }
            for (const QStringList &same : std::as_const(places))
                for (const QString &one : same) stream.twins.insert(one, same);
            if (cancel.isCancelled()) return {};
            stream.triesLeft = whole ? 0 : stream.triesLeft - 1;
            QMutexLocker lock(&g_streamsMutex);
            for (Stream &kept : g_streams)
                if (kept.qualities == stream.qualities) kept = stream;
        }
        if (const auto found = stream.twins.constFind(piece); found != stream.twins.cend()) return *found;
    }
    return {};
}

static void finish(QTcpSocket &sock, const CancelToken &gone, const std::atomic<bool> *held = nullptr) {
    QDeadlineTimer stall(10000);
    while (sock.bytesToWrite() > 0 && sock.state() == QAbstractSocket::ConnectedState && !gone.isCancelled()) {
        // a download tool that stands back reads the rest later
        if (sock.waitForBytesWritten(200) || (held && *held)) stall.setRemainingTime(10000);
        else if (stall.hasExpired()) break;
    }
    if (sock.state() == QAbstractSocket::ConnectedState && !gone.isCancelled()) {
        sock.disconnectFromHost();
        if (sock.state() != QAbstractSocket::UnconnectedState)
            sock.waitForDisconnected(3000);
    }
}

static void reply(QTcpSocket &sock, const CancelToken &gone, int code, const QByteArray &ctype,
                  const QByteArray &body, bool headOnly = false,
                  const QByteArray &contentRange = {}, const QByteArray &disguised = {},
                  const std::atomic<bool> *held = nullptr) {
    const char *phrase = code == 200 ? "OK"
                       : code == 206 ? "Partial Content"
                       : code == 400 ? "Bad Request"
                       : code == 403 ? "Forbidden"
                       : code == 404 ? "Not Found"
                       : code == 405 ? "Method Not Allowed"
                       : code == 502 ? "Bad Gateway" : "Error";
    QByteArray head = "HTTP/1.1 " + QByteArray::number(code) + " " + phrase + "\r\n";
    if (!ctype.isEmpty())        head += "Content-Type: " + ctype + "\r\n";
    if (!contentRange.isEmpty()) head += "Content-Range: " + contentRange + "\r\n";
    if (!disguised.isEmpty())    head += "X-Disguised: " + disguised + "\r\n";
    head += "Accept-Ranges: bytes\r\n";
    head += "Content-Length: " + QByteArray::number(headOnly ? 0 : body.size()) + "\r\n"
            "Connection: close\r\n\r\n";

    if (sock.state() != QAbstractSocket::ConnectedState) return;
    sock.write(head);
    if (!headOnly) sock.write(body);
    finish(sock, gone, held);
}

void HlsProxy::incomingConnection(qintptr handle) {
    const quint16 port = m_port.load();
    const QByteArray secret = m_secret;
    const CancelToken proxyGone = m_cancel;
    m_pool.start([this, handle, port, secret, proxyGone]() {
        QTcpSocket sock;
        if (!sock.setSocketDescriptor(handle)) {
            Platform::closeSocket(handle);
            return;
        }

        QByteArray req;
        QElapsedTimer age;
        age.start();
        while (!req.contains("\r\n\r\n")) {
            if (req.size() > 8192 || age.elapsed() > 5000) return;
            if (!sock.waitForReadyRead(1000)) {
                if (sock.state() != QAbstractSocket::ConnectedState) return;
                continue;
            }
            req += sock.readAll();
        }

        const QList<QByteArray> parts = req.left(req.indexOf("\r\n")).split(' ');
        if (parts.size() < 2) { reply(sock, proxyGone, 400, {}, {}); return; }
        const QByteArray method = parts[0];
        const QUrl target(QString::fromUtf8(parts[1]));
        const QUrlQuery q(target.query());
        const QString url = q.queryItemValue("u", QUrl::FullyDecoded);
        const QString ref = q.queryItemValue("r", QUrl::FullyDecoded);
        const QString origin = q.queryItemValue("o", QUrl::FullyDecoded);
        const int gap = q.queryItemValue("g").toInt();
        const bool isPlaylist = target.path().endsWith(".m3u8");
        const QByteArray ctype = isPlaylist ? "application/vnd.apple.mpegurl" : "video/mp2t";

        if (method != "GET" && method != "HEAD") { reply(sock, proxyGone, 405, {}, {}); return; }
        if (!sameSignature(sign(secret, url, ref, origin), q.queryItemValue("s").toLatin1())) {
            reply(sock, proxyGone, 403, {}, {});
            return;
        }
        const QString scheme = QUrl(url).scheme();
        if (scheme != "http" && scheme != "https") { reply(sock, proxyGone, 400, {}, {}); return; }
        if (method == "HEAD") { reply(sock, proxyGone, 200, ctype, {}, true); return; }

        QByteArray range;
        for (const QByteArray &line : req.split('\n'))
            if (line.left(6).toLower() == "range:") range = line.mid(6).trimmed();

        const CancelToken hungUp;
        QObject::connect(&sock, &QAbstractSocket::disconnected, [hungUp] { hungUp.cancel(); });

        const auto stillAsked = [&](qint64 afterMs) {
            sock.waitForReadyRead(int(qBound(qint64(1), afterMs, qint64(200))));
            return !hungUp.isCancelled() && !proxyGone.isCancelled();
        };
        while (m_held)
            if (!stillAsked(200)) return;
        if (!isPlaylist)
            for (const QDeadlineTimer turn = takeTurn(gap); !turn.hasExpired();)
                if (!stillAsked(turn.remainingTime())) return;

        constexpr qsizetype kJunkScanBytes = 8192 + 188 * 4;
        const bool streamed = !isPlaylist && range.isEmpty() && !target.path().endsWith(".bin");
        QByteArray held;
        bool started = false;
        qint64 streamedBytes = 0;
        qint64 upstreamLength = -1;
        const auto start = [&] {
            started = true;
            const qsizetype junk = tsOffset(held);
            QByteArray head = "HTTP/1.1 200 OK\r\nContent-Type: " + ctype + "\r\n";
            if (upstreamLength > junk) head += "Content-Length: " + QByteArray::number(upstreamLength - junk) + "\r\n";
            sock.write(head + "Connection: close\r\n\r\n");
            sock.write(held.mid(junk));
            held.clear();
        };
        Client::Sink sink;
        if (streamed)
            sink = [&](int, const QMap<QString, QString> &headers, const QByteArray &chunk) {
                if (sock.state() != QAbstractSocket::ConnectedState) return false;
                if (!streamedBytes && Client::headerValue(headers, "content-encoding").isEmpty()) {
                    bool known = false;
                    const qint64 length = Client::headerValue(headers, "content-length").toLongLong(&known);
                    if (known) upstreamLength = length;
                }
                streamedBytes += chunk.size();
                if (started) { sock.write(chunk); return true; }
                held += chunk;
                if (held.size() >= kJunkScanBytes) start();
                return true;
            };

        if (isPlaylist) m_flows = false;
        const bool patient = m_flows && !m_forChecks;
        const auto ask = [&](const QString &address) {
            Fetched f;
            f.code = 404;
            if (isGone(address)) return f;
            QElapsedTimer waited;
            waited.start();
            // the player skips a piece refused 3 times in a moment, so a bad line is waited out here
            for (int pauseMs = Client::retryDelayMs;; pauseMs = qMin(pauseMs * 2, 5000)) {
                held.clear();
                streamedBytes = 0;
                upstreamLength = -1;
                f = fetch(address, ref, origin, range, 0, hungUp.composeWith(proxyGone), sink);
                if (f.failed && !hungUp.isCancelled() && !proxyGone.isCancelled())
                    logDebug() << "Web" << "relay:" << f.error << (streamedBytes > 0 ? QStringLiteral("(after %1 bytes)").arg(streamedBytes) : QString());
                const bool passing = f.code >= 500 || (f.code < 400 && cutOff(f, qMax<qint64>(streamedBytes, f.data.size())));
                if (!patient || started || !passing || waited.elapsed() > (f.code >= 500 ? 10000 : 300000)) break;
                for (const QDeadlineTimer pause(pauseMs); !pause.hasExpired();)
                    if (!stillAsked(pause.remainingTime())) return f;
            }
            // an image host answers 200 with a tiny picture for a piece it deleted
            const qint64 whole = f.contentRange.isEmpty() ? qMax<qint64>(streamedBytes, f.data.size())
                                                          : f.contentRange.mid(f.contentRange.lastIndexOf('/') + 1).toLongLong();
            if (f.disguised && !f.failed && whole > 0 && whole < 188 * 4) f.code = 404;
            if (f.code == 404 || f.code == 410) {
                markGone(address);
                held.clear();
            }
            return f;
        };
        Fetched f = isPlaylist ? fetchPlaylist(url, ref, origin, proxyGone) : ask(url);
        bool filled = false;
        if (!isPlaylist && (f.code == 404 || f.code == 410)) {
            const QStringList twins = twinsOf(url, proxyGone);
            for (auto twin = twins.cbegin(); twin != twins.cend() && !filled; ++twin) {
                if (*twin == url) continue;
                Fetched other = ask(*twin);
                filled = other.code >= 200 && other.code < 300;
                if (filled) f = std::move(other);
            }
        }
        const QByteArray disguised = filled ? "filled" : f.disguised ? "1" : "";
        if (started || !held.isEmpty()) {
            if (cutOff(f, streamedBytes)) {
                Platform::resetOnClose(sock.socketDescriptor());
                sock.abort();
                return;
            }
            if (!started) start();
            m_flows = true;
            finish(sock, proxyGone, &m_held);
            return;
        }
        if (f.code < 200 || f.code >= 400) { reply(sock, proxyGone, f.code > 0 ? f.code : 502, {}, {}, false, {}, disguised); return; }
        if (cutOff(f, f.data.size())) { reply(sock, proxyGone, 502, {}, {}); return; }

        QByteArray body = f.data;
        if (isPlaylist)
            body = rewritePlaylist(QString::fromUtf8(f.data), f.finalUrl.isValid() ? f.finalUrl.toString(QUrl::FullyEncoded) : url,
                                   ref, origin, gap, port, secret).toUtf8();
        else if (!target.path().endsWith(".bin"))
            if (const int junk = tsOffset(f.data); junk > 0) body = f.data.mid(junk);

        // a piece, not a key or a header
        if (!isPlaylist && body.size() > (64 << 10)) m_flows = true;
        const bool partial = !isPlaylist && f.code == 206;
        reply(sock, proxyGone, partial ? 206 : 200, ctype, body, false, partial ? f.contentRange : QByteArray(), disguised, &m_held);
    });
}
