#include "providers/sites/bilibili.h"
#include "app/mainwindow.h"
#include "app/async.h"
#include "media/player/danmaku.h"
#include <QtConcurrent/QtConcurrentRun>
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "system/platform.h"
#include "providers/showdata.h"
#include "net/client.h"
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QEventLoop>
#include <QHostInfo>
#include <QLocale>
#include <QMutex>
#include <QCryptographicHash>
#include <QMessageAuthenticationCode>
#include <QNetworkCookie>
#include <QRegularExpression>
#include <QUrlQuery>
#include <QPointer>
#include <QBuffer>
#include <QClipboard>
#include <QCoreApplication>
#include <QDeadlineTimer>
#include <QGuiApplication>
#include <QImage>
#include <QThread>
#include <QTimer>
#include <algorithm>
#include <cstdint>
#include <memory>
#include <optional>
#include <qrcodegen.hpp>

namespace {
QPointer<Bilibili> g_instance;

// the stored cookies as one header, a lapsed ticket left out
QString cookieHeader(const QMap<QString, QString> &cookies) {
    const qint64 expires = cookies.value(QStringLiteral("bili_ticket_expires")).toLongLong();
    const bool lapsed = expires > 0 && expires <= QDateTime::currentSecsSinceEpoch();
    QStringList parts;
    for (auto it = cookies.constBegin(); it != cookies.constEnd(); ++it) {
        if (it.value().isEmpty() || (lapsed && it.key().startsWith(QLatin1String("bili_ticket")))) continue;
        QString value = it.value();
        value.replace(QLatin1Char(','), QLatin1String("%2C")).replace(QLatin1Char('*'), QLatin1String("%2A"));
        parts << it.key() + QLatin1Char('=') + value;
    }
    return parts.join(QStringLiteral("; "));
}

// the API hands out image links as http:// or scheme-relative //, and its hosts answer https too
QString secure(QString url) {
    if (url.startsWith(QLatin1String("//"))) url.prepend(QLatin1String("https:"));
    else if (url.startsWith(QLatin1String("http://"))) url.insert(4, QLatin1Char('s'));
    return url;
}
}

Bilibili::Bilibili(QObject *parent) : Provider(parent), m_account(new BilibiliAccount(this)) {
    g_instance = this;
    reloadCredentials();
    connect(m_account, &Account::sessionChanged, this, [this]() { reloadCredentials(); });

    connect(&Settings::instance(), &Settings::settingsChanged, this, [this]() {
        if (reloadCredentials()) logInfo() << "Sources" << QStringLiteral("Bilibili:") << "credentials refreshed";
    });
}

Account *Bilibili::account() { return m_account; }

bool Bilibili::reloadCredentials() {
    QMutexLocker lock(&m_credentialsMutex);
    m_proxyApi = Settings::instance().get(Config::BilibiliProxy);
    m_cdnHost = Settings::instance().get(Config::BilibiliCdnHost).trimmed();

    const QString previousCookie = m_headers.value(QStringLiteral("Cookie"));

    m_headers = {
                 {"Referer",    "https://www.bilibili.com/"},
                 {"Origin",     "https://www.bilibili.com"},
                 {"User-Agent", kFirefoxUserAgent},
                 {"Accept",     "application/json, text/plain, */*"},
                 };

    const auto cookieMap = m_account->fields();
    if (!cookieMap.isEmpty()) {
        const qint64 ticketExpires = cookieMap.value(QStringLiteral("bili_ticket_expires")).toLongLong();
        static std::atomic_bool told = false;
        if (ticketExpires > 0 && ticketExpires <= QDateTime::currentSecsSinceEpoch() && !told.exchange(true))
            logInfo() << "Sources" << QStringLiteral("Bilibili:") << "the stored bili_ticket expired on"
                      << QDateTime::fromSecsSinceEpoch(ticketExpires).toString(Qt::ISODate)
                      << "- renewing and saving it";
        m_headers["Cookie"] = cookieHeader(cookieMap);
        m_csrf = cookieMap.value(QStringLiteral("bili_jct"));
    } else {
        m_csrf.clear();
    }

    const QString cookie = m_headers.value(QStringLiteral("Cookie"));
    const bool first = !m_credentialsLoaded;
    m_credentialsLoaded = true;
    if (cookie == previousCookie && !first) return false;

    if (previousCookie.isEmpty()) {
        if (cookieMap.isEmpty())
            logInfo() << "Sources" << QStringLiteral("Bilibili:") << "no account signed in";
        else
            logInfo() << "Sources" << QStringLiteral("Bilibili:") << "cookies loaded:" << cookieMap.size() << "entries";
    }
    m_syncRefused.store(false, std::memory_order_relaxed);
    return !previousCookie.isEmpty();
}

bool Bilibili::isSignedIn() const {
    QMutexLocker lock(&m_credentialsMutex);
    return !m_csrf.isEmpty();
}

QString Bilibili::proxyApi() const {
    QMutexLocker lock(&m_credentialsMutex);
    return m_proxyApi;
}

QString Bilibili::cdnHost() const {
    QMutexLocker lock(&m_credentialsMutex);
    return m_cdnHost;
}

QMap<QString, QString> Bilibili::headers() const {
    QMutexLocker lock(&m_credentialsMutex);
    return m_headers;
}

QString Bilibili::csrf() const {
    QMutexLocker lock(&m_credentialsMutex);
    return m_csrf;
}

// bare clients get refused: unsigned view 412, stale ticket silences danmaku

namespace {

constexpr char kTicketHmacKey[] = "XgwSnGZ1p";

constexpr int kMixinTable[] = {
    46, 47, 18,  2, 53,  8, 23, 32, 15, 50, 10, 31, 58,  3, 45, 35,
    27, 43,  5, 49, 33,  9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
    37, 48,  7, 16, 24, 55, 40, 61, 26, 17,  0,  1, 60, 51, 30,  4,
    22, 25, 54, 21, 56, 59,  6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
};

constexpr qint64 kWbiKeyTtlMs = 6LL * 60 * 60 * 1000;
constexpr qint64 kRetryAfterMs = 60000;

struct WebSession {
    QString buvid3, buvid4, bNut;
    QString ticket;
    qint64  ticketExpiresAt = 0;
    QString imgKey, subKey;
    qint64  keysAt = 0;
    qint64  lastAttemptMs = 0;
};

WebSession &webSession() {
    static WebSession state;
    return state;
}

QMutex g_webSessionMutex;
bool g_minting = false;

QString wbiKeyOf(const QString &url) {
    return url.section(QLatin1Char('/'), -1).section(QLatin1Char('.'), 0, 0);
}

QMap<QString, QString> bootstrapHeaders() {
    return {
        {QStringLiteral("User-Agent"), QString::fromLatin1(kFirefoxUserAgent)},
        {QStringLiteral("Referer"),    QStringLiteral("https://www.bilibili.com/")},
        {QStringLiteral("Origin"),     QStringLiteral("https://www.bilibili.com")},
        {QStringLiteral("Accept"),     QStringLiteral("application/json, text/plain, */*")},
    };
}

Client bootstrapClient(Client *client) {
    Client scoped = client ? *client : Client({}, false);
    scoped.setVerbose(false).setBypassEnabled(false);
    return scoped.withSession(QStringLiteral("bilibili"));
}

void fetchFingerprint(Client *client, WebSession &state) {
    if (!state.buvid3.isEmpty()) return;
    Client scoped = bootstrapClient(client);
    const QJsonObject data =
        scoped.get(QStringLiteral("https://api.bilibili.com/x/frontend/finger/spi"),
                   bootstrapHeaders()).toJsonObject().value("data").toObject();
    state.buvid3 = data.value(QStringLiteral("b_3")).toString();
    state.buvid4 = data.value(QStringLiteral("b_4")).toString();
    if (!state.buvid3.isEmpty())
        state.bNut = QString::number(QDateTime::currentSecsSinceEpoch());
}

void keepTicketLater(const QString &ticket, qint64 expiresAt) {
    QMetaObject::invokeMethod(QCoreApplication::instance(), [ticket, expiresAt] {
        if (g_instance) static_cast<BilibiliAccount *>(g_instance->account())->keepTicket(ticket, expiresAt);
    }, Qt::QueuedConnection);
}

void fetchTicket(Client *client, WebSession &state) {
    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    const bool ticketLive = !state.ticket.isEmpty() && state.ticketExpiresAt > nowSec + 300;
    const bool keysLive   = !state.imgKey.isEmpty()
                            && QDateTime::currentMSecsSinceEpoch() - state.keysAt < kWbiKeyTtlMs;
    if (ticketLive && keysLive) return;

    const QString signature = QString::fromLatin1(
        QMessageAuthenticationCode::hash(QByteArrayLiteral("ts") + QByteArray::number(nowSec),
                                         QByteArrayLiteral(kTicketHmacKey),
                                         QCryptographicHash::Sha256).toHex());
    Client scoped = bootstrapClient(client);
    const QString url = Client::urlWithParams(
        QStringLiteral("https://api.bilibili.com/bapis/bilibili.api.ticket.v1.Ticket/GenWebTicket"),
        {{QStringLiteral("key_id"),      QStringLiteral("ec02")},
         {QStringLiteral("hexsign"),     signature},
         {QStringLiteral("context[ts]"), QString::number(nowSec)},
         {QStringLiteral("csrf"),        QString()}});
    const QJsonObject data =
        scoped.post(url, QByteArray(), bootstrapHeaders()).toJsonObject().value("data").toObject();

    if (const QString issued = data.value(QStringLiteral("ticket")).toString(); !issued.isEmpty()) {
        state.ticket = issued;
        const qint64 ttl = data.value(QStringLiteral("ttl")).toInteger(259200);
        state.ticketExpiresAt = data.value(QStringLiteral("created_at")).toInteger(nowSec) + ttl;
        keepTicketLater(state.ticket, state.ticketExpiresAt);
    }
    const QJsonObject nav = data.value(QStringLiteral("nav")).toObject();
    const QString img = wbiKeyOf(nav.value(QStringLiteral("img")).toString());
    const QString sub = wbiKeyOf(nav.value(QStringLiteral("sub")).toString());
    if (img.size() == 32 && sub.size() == 32) {
        state.imgKey = img;
        state.subKey = sub;
        state.keysAt = QDateTime::currentMSecsSinceEpoch();
    }
}

void fetchWbiKeys(Client *client, WebSession &state) {
    if (!state.imgKey.isEmpty()
        && QDateTime::currentMSecsSinceEpoch() - state.keysAt < kWbiKeyTtlMs) return;
    Client scoped = bootstrapClient(client);
    const QJsonObject wbi =
        scoped.get(QStringLiteral("https://api.bilibili.com/x/web-interface/nav"), bootstrapHeaders())
            .toJsonObject().value("data").toObject().value(QStringLiteral("wbi_img")).toObject();
    const QString img = wbiKeyOf(wbi.value(QStringLiteral("img_url")).toString());
    const QString sub = wbiKeyOf(wbi.value(QStringLiteral("sub_url")).toString());
    if (img.size() != 32 || sub.size() != 32) return;
    state.imgKey = img;
    state.subKey = sub;
    state.keysAt = QDateTime::currentMSecsSinceEpoch();
}

QString mixinKey(const QString &imgKey, const QString &subKey) {
    const QString raw = imgKey + subKey;
    if (raw.size() < 64) return {};
    QString mixed;
    mixed.reserve(32);
    for (int i = 0; i < 32; ++i) mixed.append(raw.at(kMixinTable[i]));
    return mixed;
}

QString sessionCookie(const WebSession &state) {
    QStringList parts;
    if (!state.buvid3.isEmpty()) parts << QStringLiteral("buvid3=") + state.buvid3;
    if (!state.buvid4.isEmpty()) parts << QStringLiteral("buvid4=") + state.buvid4;
    if (!state.bNut.isEmpty())   parts << QStringLiteral("b_nut=") + state.bNut;
    if (!state.ticket.isEmpty()) {
        parts << QStringLiteral("bili_ticket=") + state.ticket;
        parts << QStringLiteral("bili_ticket_expires=") + QString::number(state.ticketExpiresAt);
    }
    return parts.join(QStringLiteral("; "));
}

QString mergeCookies(const QString &existing, const QString &extra) {
    if (extra.isEmpty()) return existing;
    if (existing.isEmpty()) return extra;
    QSet<QString> have;
    for (const QString &pair : existing.split(QLatin1Char(';'), Qt::SkipEmptyParts))
        have.insert(pair.section(QLatin1Char('='), 0, 0).trimmed());
    QStringList merged{existing};
    for (const QString &pair : extra.split(QLatin1Char(';'), Qt::SkipEmptyParts))
        if (!have.contains(pair.section(QLatin1Char('='), 0, 0).trimmed()))
            merged << pair.trimmed();
    return merged.join(QStringLiteral("; "));
}

}

void Bilibili::primeWebSession(Client *client) {
    WebSession &shared = webSession();
    WebSession state;
    for (;;) {
        {
            QMutexLocker lock(&g_webSessionMutex);
            const qint64 nowMs  = QDateTime::currentMSecsSinceEpoch();
            const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
            const bool complete = !shared.buvid3.isEmpty() && !shared.imgKey.isEmpty()
                                  && !shared.ticket.isEmpty() && shared.ticketExpiresAt > nowSec + 300
                                  && nowMs - shared.keysAt < kWbiKeyTtlMs;
            if (complete) return;
            if (!g_minting) {
                if (nowMs - shared.lastAttemptMs < kRetryAfterMs) return;
                shared.lastAttemptMs = nowMs;
                g_minting = true;
                state = shared;
                break;
            }
        }
        if (client && client->isCancelled()) return;
        QThread::msleep(50);
    }

    try {
        fetchFingerprint(client, state);
        fetchTicket(client, state);
        fetchWbiKeys(client, state);
    } catch (...) {
        QMutexLocker lock(&g_webSessionMutex);
        g_minting = false;
        throw;
    }
    // a cancelled caller's empty answers say nothing about the site, so the next request mints again
    const bool cancelled = client && client->isCancelled();
    {
        QMutexLocker lock(&g_webSessionMutex);
        const qint64 attempted = cancelled ? 0 : shared.lastAttemptMs;
        shared = state;
        shared.lastAttemptMs = attempted;
        g_minting = false;
    }
    if (!cancelled && (state.buvid3.isEmpty() || state.imgKey.isEmpty()))
        logWarn() << "Sources" << QStringLiteral("Bilibili:") << "could not mint a browser session; risk control may refuse "
                                   "listings and danmaku";
}

QMap<QString, QString> Bilibili::withWebSession(Client *client, QMap<QString, QString> headers) {
    primeWebSession(client);
    WebSession &state = webSession();
    QMutexLocker lock(&g_webSessionMutex);
    if (const QString merged = mergeCookies(headers.value(QStringLiteral("Cookie")),
                                            sessionCookie(state));
        !merged.isEmpty())
        headers[QStringLiteral("Cookie")] = merged;
    return headers;
}

QMap<QString, QString> Bilibili::anonymousHeaders(Client *client) {
    primeWebSession(client);
    WebSession &state = webSession();
    QMap<QString, QString> headers = bootstrapHeaders();
    QMutexLocker lock(&g_webSessionMutex);
    if (const QString cookie = sessionCookie(state); !cookie.isEmpty())
        headers[QStringLiteral("Cookie")] = cookie;
    return headers;
}

// QUrl leaves + and , unescaped, breaking the signature
static QString encodeComponent(const QString &text) {
    return QString::fromLatin1(QUrl::toPercentEncoding(text));
}

QString Bilibili::signedQuery(Client *client, QMap<QString, QString> params) {
    primeWebSession(client);

    QString imgKey, subKey;
    {
        WebSession &state = webSession();
        QMutexLocker lock(&g_webSessionMutex);
        imgKey = state.imgKey;
        subKey = state.subKey;
    }
    return signQuery(std::move(params), imgKey, subKey, QDateTime::currentSecsSinceEpoch());
}

QString Bilibili::signQuery(QMap<QString, QString> params, const QString &imgKey, const QString &subKey, qint64 wts) {
    static const QRegularExpression unencodable(QStringLiteral("[!'()*]"));
    if (const QString mixin = mixinKey(imgKey, subKey); !mixin.isEmpty()) {
        params[QStringLiteral("wts")] = QString::number(wts);
        for (auto it = params.begin(); it != params.end(); ++it) it.value().remove(unencodable);

        QStringList signedPairs;
        signedPairs.reserve(params.size());
        for (auto it = params.constBegin(); it != params.constEnd(); ++it)
            signedPairs << encodeComponent(it.key()) + QLatin1Char('=') + encodeComponent(it.value());
        params[QStringLiteral("w_rid")] = QString::fromLatin1(
            QCryptographicHash::hash((signedPairs.join(QLatin1Char('&')) + mixin).toUtf8(),
                                     QCryptographicHash::Md5).toHex());
    }

    QStringList pairs;
    pairs.reserve(params.size());
    for (auto it = params.constBegin(); it != params.constEnd(); ++it)
        pairs << encodeComponent(it.key()) + QLatin1Char('=') + encodeComponent(it.value());
    return pairs.join(QLatin1Char('&'));
}

Client::Response Bilibili::apiGet(Client *client, const QString &url,
                                  const QMap<QString, QString> &params) const {
    Client scoped = client->withSession(QStringLiteral("bilibili"));
    auto requestHeaders = withWebSession(client, headers());
    const QString relay = proxyApi();
    if (relay.isEmpty())
        return scoped.get(url, requestHeaders, params);

    requestHeaders["X-Proxy-Url"] = Client::urlWithParams(url, params);
    return scoped.get(relay, requestHeaders);
}

Client::Response Bilibili::apiGetSigned(Client *client, const QString &url,
                                        QMap<QString, QString> params) const {
    const QString query = signedQuery(client, std::move(params));
    return apiGet(client, query.isEmpty() ? url : url + QLatin1Char('?') + query);
}

QList<ShowData> Bilibili::videos(const QJsonArray &items) const {
    QList<ShowData> shows;
    for (const QJsonValue &v : items) {
        const QJsonObject o = v.toObject();
        const QString bvid = o["bvid"].toString();
        if (!bvid.startsWith(QLatin1String("BV")) || (o.contains("goto") && o["goto"].toString() != "av")) continue;
        static const QRegularExpression tag(QStringLiteral("<[^>]+>"));
        // search answers its titles HTML-escaped
        const QString title = decodeEntities(o["title"].toString().remove(tag));
        QString cover = secure(o["pic"].toString());
        if (!cover.isEmpty() && !cover.contains(QLatin1Char('@'))) cover += QStringLiteral("@480w_270h_1c.jpg");
        int secs = o["duration"].toInt();
        if (secs <= 0)
            for (const QString &part : o["duration"].toString().split(QLatin1Char(':'), Qt::SkipEmptyParts))
                secs = secs * 60 + part.toInt();
        const QString length = secs <= 0 ? QString()
            : secs >= 3600 ? QStringLiteral("%1:%2:%3").arg(secs / 3600).arg(secs / 60 % 60, 2, 10, QLatin1Char('0'))
                                                        .arg(secs % 60, 2, 10, QLatin1Char('0'))
                           : QStringLiteral("%1:%2").arg(secs / 60).arg(secs % 60, 2, 10, QLatin1Char('0'));
        const QJsonObject owner = o["owner"].toObject();
        shows.emplaceBack(title, bvid, cover, const_cast<Bilibili *>(this), length, ShowData::Video);
        shows.last().coverAspect = 9.0 / 16;
        shows.last().subtitle = o.contains("owner") ? owner["name"].toString() : o["author"].toString();
        // search gives a play count, the feed and popular a stat object
        shows.last().viewCount = o["stat"].toObject()["view"].toInteger(o["play"].toInteger(-1));
        shows.last().uploadedAt = o["pubdate"].toInteger();
        shows.last().duration = secs;
        if (const qint64 mid = owner["mid"].toInteger(o["mid"].toInteger(o["upMid"].toInteger())); mid > 0)
            shows.last().uploaderId = QString::number(mid);
    }
    return shows;
}

// Bilibili's code and message, and what to do where that is known
static QString refusal(const QString &opening, const QJsonObject &json) {
    const int code = json["code"].toInt();
    const QString message = json["message"].toString();
    QString hint;
    switch (code) {
    case -101: case -403:
        hint = Bilibili::tr("Sign in under Settings > Accounts, or use an account with access."); break;
    case -10403: case 6002003:
        hint = Bilibili::tr("Bilibili offers it only in mainland China. Set bilibili/proxy to a mainland relay."); break;
    case -404: case 6002001: case 6002004:
        hint = Bilibili::tr("It may not be out yet, or Bilibili took it down."); break;
    case -352: case -412:
        hint = Bilibili::tr("Bilibili's risk control blocked the request. Try again in a minute."); break;
    }
    // -352's message is the code itself
    const QString what = message.isEmpty() || message == QString::number(code)
                             ? QString::number(code) : QStringLiteral("%1: %2").arg(code).arg(message);
    return opening.arg(what) + (hint.isEmpty() ? QString() : QStringLiteral("\n\n") + hint);
}

// a refusal answers 200, so the client has no error of its own to show
static void noteRefusal(Client *client, const QJsonObject &json,
                        const QString &opening = Bilibili::tr("Bilibili refused this show (%1).")) {
    if (!client->isCancelled() && json.contains("code") && json["code"].toInt() != 0)
        client->setLastError(refusal(opening, json));
}

// signed out the space search answers HTTP 412; the series list stands in
QList<ShowData> Bilibili::uploads(Client *client, const QString &mid, int page) const {
    if (isSignedIn()) {
        QString refused;
        try {
            const Client::Response response = apiGetSigned(client, "https://api.bilibili.com/x/space/wbi/arc/search",
                {{"mid", mid}, {"ps", "20"}, {"tid", "0"}, {"pn", QString::number(page)}, {"keyword", ""},
                 {"order", "pubdate"}, {"platform", "web"}, {"web_location", "1550101"}, {"order_avoided", "true"},
                 {"dm_img_list", "[]"}, {"dm_img_str", "V2ViR0wgMS4wIChPcGVuR0wgRVMgMi4wIENocm9taXVtKQ"},
                 {"dm_cover_img_str", "QU5HTEUgKE5WSURJQSwgTlZJRElBIEdlRm9yY2UgUlRYIDQwNzAgKDB4MDAwMDI3ODYpIERpcmVjdDNEMTEgdnNf"
                                      "NV8wIHBzXzVfMCwgRDNEMTEpR29vZ2xlIEluYy4gKE5WSURJQS"},
                 {"dm_img_inter", R"({"ds":[],"wh":[0,0,0],"of":[0,0,0]})"}});
            const QJsonObject reply = response.toJsonObject();
            if (reply["code"].toInt(-1) == 0) {
                QJsonArray found;
                for (const QJsonValue &value : reply["data"].toObject()["list"].toObject()["vlist"].toArray()) {
                    QJsonObject video = value.toObject();
                    video["duration"] = video["length"];
                    video["pubdate"] = video["created"];
                    found.append(video);
                }
                return videos(found);
            }
            refused = reply.contains("code")
                ? QString::number(reply["code"].toInt()) + QLatin1Char(' ') + reply["message"].toString()
                : QStringLiteral("HTTP %1").arg(response.code);
        } catch (const std::exception &e) {
            refused = QString::fromUtf8(e.what());
        }
        logInfo() << "Sources" << QStringLiteral("Bilibili:") << "the space search refused uploader" << mid << refused;
    }

    QJsonObject reply;
    QString unanswered;
    try {
        // empty keywords lists every upload, newest first; leaving it out answers -400
        const Client::Response response = apiGet(client, "https://api.bilibili.com/x/series/recArchivesByKeywords",
                                                 {{"mid", mid}, {"keywords", ""}, {"pn", QString::number(page)}, {"ps", "20"}});
        reply = response.toJsonObject();
        if (reply.isEmpty()) unanswered = response.error;
    } catch (const std::exception &e) {
        if (isSignedIn()) throw;
        logInfo() << "Sources" << QStringLiteral("Bilibili:") << "the series list failed for uploader" << mid << e.what();
    }
    if (reply["code"].toInt(-1) == 0) return videos(reply["data"].toObject()["archives"].toArray());
    // no answer at all is a network failure, which signing in would not mend
    if (!unanswered.isEmpty()) throw AppException(unanswered, name());
    throw AppException(isSignedIn() ? tr("Bilibili's risk control blocked this search. Signing in under Settings > "
                                         "Accounts usually helps.")
                                    : tr("Sign in to Bilibili to see this uploader's videos."), name());
}

QList<ShowData> Bilibili::search(Client *client, const QString &query, int page, int typeIndex) {
    return find(client, {query, typeIndex}, page);
}

QList<ShowData> Bilibili::find(Client *client, const BrowseRequest &request, int page) const {
    const int typeIndex = request.typeIndex;
    QString searchType = typeIndex == kVideoType ? "video" : (typeIndex <= 1) ? "media_bangumi" : "media_ft";
    QMap<QString, QString> params = {
                                     {"search_type", searchType},
                                     {"keyword",     request.query},
                                     {"page",        QString::number(page)},
                                     {"page_size",   "20"},
                                     {"platform",    "pc"},
                                     };
    if (typeIndex == kVideoType) {
        static const QHash<QString, QString> durations{{"0-600", "1"}, {"600-1800", "2"}, {"1800-3600", "3"}, {"3600-", "4"}};
        if (const QString order = request.filter("order"); !order.isEmpty()) params["order"] = order;
        if (const QString category = request.filter("category"); !category.isEmpty()) params["tids"] = category;
        if (const QString duration = durations.value(request.filter("duration")); !duration.isEmpty())
            params["duration"] = duration;
        if (const auto [from, to] = timeRange(request.filter("date")); from > 0 || to > 0) {
            params["pubtime_begin_s"] = QString::number(from);
            params["pubtime_end_s"] = QString::number(to > 0 ? to : QDateTime::currentSecsSinceEpoch());
        }
    }

    const auto resultsOf = [&](int sitePage) {
        params["page"] = QString::number(sitePage);
        const QJsonObject json =
            apiGetSigned(client, "https://api.bilibili.com/x/web-interface/wbi/search/type", params).toJsonObject();
        noteRefusal(client, json, tr("Bilibili refused this list (%1)."));
        const QJsonObject data = json["data"].toObject();
        if (data.contains(QStringLiteral("v_voucher")))
            throw AppException(tr("Bilibili's risk control blocked this search. Signing in under Settings > Accounts "
                                  "usually helps."), name());
        return data["result"].toArray();
    };
    QJsonArray results = resultsOf(page);
    if (typeIndex == kVideoType) return videos(results);

    // one search serves Anime and Donghua, another films, series, variety and documentaries; an empty page
    // ends the list, so a full page of only the other types reads on, twice at most (repeats are dropped)
    const int wanted = kSeasonTypes[qBound(0, typeIndex, int(std::size(kSeasonTypes)) - 1)];
    QList<ShowData> shows;
    for (int ahead = 1;; ++ahead) {
        for (const auto &v : std::as_const(results)) {
            auto r = v.toObject();
            if (const int type = r["season_type"].toInt(); type > 0 && type != wanted) continue;
            const QString title = decodeEntities(r["title"].toString().remove("<em class=\"keyword\">").remove("</em>"));
            QString link = QStringLiteral("%1 %2")
                               .arg(QString::number(r["media_id"].toInt()),
                                    QString::number(r["season_id"].toInt()));
            shows.emplaceBack(title, link, r["cover"].toString(), const_cast<Bilibili *>(this),
                              r["index_show"].toString(), kShowTypes[typeIndex]);
        }
        if (!shows.isEmpty() || results.size() < 20 || ahead > 2) return shows;
        results = resultsOf(page + ahead);
    }
}

// the index's orders per season type (/pgc/season/index/condition), Latest first
QVariantList Bilibili::sorts(int typeIndex) const {
    // the site's charts are Popular's Chart filter
    if (typeIndex == kVideoType)
        return {option(QStringLiteral("recommended"), tr("Recommended")), option(QStringLiteral("popular"), tr("Popular"))};
    const int st = kSeasonTypes[qBound(0, typeIndex, int(std::size(kSeasonTypes)) - 1)];
    const QVariantMap text{{QStringLiteral("figure"), QStringLiteral("text")}};
    QVariantList sorts{option(QStringLiteral("latest"), tr("Latest"), text), option(QStringLiteral("popular"), tr("Popular"), text),
                       option(QStringLiteral("rated"), tr("Top rated"), text)};
    if (st == 1 || st == 4)
        sorts << option(QStringLiteral("played"), tr("Most played"), text)
              << option(QStringLiteral("premiered"), tr("Premiere date"), text);
    if (st == 5) sorts << option(QStringLiteral("followed"), tr("Most followed"), text);
    if (st == 2 || st == 3 || st == 7) sorts << option(QStringLiteral("released"), tr("Release date"), text);
    if (st == 3 || st == 5 || st == 7) sorts << option(QStringLiteral("danmaku"), tr("Most danmaku"), text);
    return sorts;
}

QList<ShowData> Bilibili::browse(Client *client, const BrowseRequest &request, int page) {
    if (const QString uploader = request.filter("uploader"); !uploader.isEmpty()) {
        QList<ShowData> shows = uploads(client, uploader, page);
        // a collab another account owns is listed under this uploader, as their space page lists it
        for (ShowData &show : shows) {
            show.subtitle = request.filter("uploaderName");
            show.uploaderId = uploader;
        }
        return shows;
    }
    if (!request.query.isEmpty()) return find(client, request, page);
    return request.typeIndex == kVideoType ? videoList(client, request, page) : seasonIndex(client, request, page);
}

QVariantList Bilibili::filterGroups(Client *client, int typeIndex) {
    if (typeIndex == kVideoType) return videoFilterGroups(client);
    const QJsonObject json = apiGet(client, "https://api.bilibili.com/pgc/season/index/condition",
                                    {{"season_type", QString::number(kSeasonTypes[typeIndex])}, {"type", "1"}})
                                 .toJsonObject();
    noteRefusal(client, json, tr("Bilibili refused this list (%1)."));
    const QJsonObject data = json["data"].toObject();
    static const QRegularExpression span(QStringLiteral(R"(^\[(\d{4})?[^,]*,(\d{4})?)"));
    const auto yearLabel = [](const QString &value, const QString &name) {
        const auto match = span.match(value);
        const int from = match.captured(1).toInt(), to = match.captured(2).toInt();
        if (from && to) return to - from == 1 ? QString::number(from) : QStringLiteral("%1–%2").arg(from).arg(to - 1);
        return to ? QStringLiteral("< %1").arg(to) : name;
    };
    // every field the index takes, under the site's own words; style_id is the genre a Details chip picks
    QVariantList groups;
    for (const QJsonValue &entry : data["filter"].toArray()) {
        const QString field = entry["field"].toString();
        const bool year = field == QLatin1String("year") || field == QLatin1String("release_date");
        QVariantList choices;
        for (const QJsonValue &choice : entry["values"].toArray()) {
            const QString value = choice["keyword"].toString(), name = choice["name"].toString();
            if (value != QLatin1String("-1")) choices.append(option(value, year ? yearLabel(value, name) : name));
        }
        if (!choices.isEmpty())
            groups.append(group(field == QLatin1String("style_id") ? QStringLiteral("genre") : field,
                                entry["name"].toString(), choices));
    }
    return groups;
}

QVariantList Bilibili::videoFilterGroups(Client *client) const {
    const QStringList feeds{"recommended", "popular"};
    const auto words = [](const QList<std::pair<QString, QString>> &pairs) {
        QVariantList options;
        for (const auto &[value, label] : pairs) options.append(option(value, label));
        return options;
    };
    QVariantList weekly, music;
    const QJsonObject series = apiGet(client, "https://api.bilibili.com/x/web-interface/popular/series/list").toJsonObject();
    noteRefusal(client, series, tr("Bilibili refused this list (%1)."));
    for (const QJsonValue &issue : series["data"].toObject()["list"].toArray())
        weekly.append(option(QString::number(issue["number"].toInt()), issue["name"].toString()));
    const QJsonObject periods = apiGet(client, "https://api.bilibili.com/x/copyright-music-publicity/toplist/all_period",
                                       {{"list_type", "1"}}).toJsonObject();
    noteRefusal(client, periods, tr("Bilibili refused this list (%1)."));
    const QJsonObject years = periods["data"].toObject()["list"].toObject();
    QStringList newestFirst = years.keys();
    std::sort(newestFirst.begin(), newestFirst.end(), std::greater<>());
    for (const QString &year : std::as_const(newestFirst))
        for (const QJsonValue &issue : years[year].toArray())
            music.append(option(QString::number(issue["ID"].toInteger()),
                                QStringLiteral("第%1期 · %2").arg(issue["priod"].toInt())
                                    .arg(QDateTime::fromSecsSinceEpoch(issue["publish_time"].toInteger()).date()
                                             .toString(Qt::ISODate))));
    // a group for one sort, and with a chart, only while that chart is picked
    const auto only = [](const QString &sort, const QString &none, const QString &chart = {}) {
        QVariantMap group{{"sorts", QStringList{sort}}, {"none", none}};
        if (!chart.isEmpty()) group.insert(QStringLiteral("when"), QVariantMap{{QStringLiteral("chart"), chart}});
        return group;
    };
    return {
        group(QStringLiteral("order"), tr("Order"),
              words({{"click", "最多播放"}, {"pubdate", "最新发布"}, {"dm", "最多弹幕"}, {"stow", "最多收藏"}}),
              only(QStringLiteral("search"), QStringLiteral("综合排序"))),
        group(QStringLiteral("category"), tr("Category"),
              words({{"1", "动画"}, {"13", "番剧"}, {"167", "国创"}, {"3", "音乐"}, {"129", "舞蹈"}, {"4", "游戏"},
                     {"36", "知识"}, {"188", "科技"}, {"234", "运动"}, {"223", "汽车"}, {"160", "生活"}, {"211", "美食"},
                     {"217", "动物圈"}, {"119", "鬼畜"}, {"155", "时尚"}, {"202", "资讯"}, {"5", "娱乐"}, {"181", "影视"},
                     {"177", "纪录片"}, {"23", "电影"}, {"11", "电视剧"}}),
              only(QStringLiteral("search"), QStringLiteral("全部分区"))),
        group(QStringLiteral("chart"), tr("Chart"),
              words({{"weekly", tr("Weekly picks")}, {"precious", tr("Must-watch")}, {"rank", tr("Rankings")},
                     {"music", tr("Music chart")}}),
              only(QStringLiteral("popular"), tr("Popular"))),
        // the rank tabs in the site's order, its shows' boards first
        group(QStringLiteral("board"), tr("Category"),
              words({{"pgc1", "番剧"}, {"pgc4", "国创"}, {"pgc3", "纪录片"}, {"pgc2", "电影"}, {"pgc5", "电视剧"},
                     {"pgc7", "综艺"}, {"1005", "动画"}, {"1008", "游戏"}, {"1007", "鬼畜"}, {"1003", "音乐"},
                     {"1004", "舞蹈"}, {"1001", "影视"}, {"1002", "娱乐"}, {"1010", "知识"}, {"1012", "科技数码"},
                     {"1020", "美食"}, {"1013", "汽车"}, {"1014", "时尚美妆"}, {"1018", "体育运动"}, {"1024", "动物"}}),
              only(QStringLiteral("popular"), QStringLiteral("全站"), QStringLiteral("rank"))),
        group(QStringLiteral("weeklyIssue"), tr("Issue"), weekly,
              only(QStringLiteral("popular"), tr("Newest"), QStringLiteral("weekly"))),
        group(QStringLiteral("musicIssue"), tr("Issue"), music,
              only(QStringLiteral("popular"), tr("Newest"), QStringLiteral("music"))),
        group(QStringLiteral("views"), tr("Views"),
              words({{"10000", "1万"}, {"100000", "10万"}, {"1000000", "100万"}, {"10000000", "1000万"}}),
              {{"kind", "min"}, {"local", true}}),
        group(QStringLiteral("duration"), tr("Duration"),
              words({{"0-600", tr("Under 10 min")}, {"600-1800", tr("10–30 min")}, {"1800-3600", tr("30–60 min")},
                     {"3600-", tr("Over 60 min")}}),
              {{"local", feeds}}),
        group(QStringLiteral("date"), tr("Uploaded"),
              words({{"1", tr("Past day")}, {"7", tr("Past week")}, {"180", tr("Past 6 months")}}),
              {{"kind", "range"}, {"local", feeds}}),
    };
}

QList<ShowData> Bilibili::seasonIndex(Client *client, const BrowseRequest &request, int page) const {
    const int typeIndex = qBound(0, request.typeIndex, int(std::size(kSeasonTypes)) - 1);
    const int st = kSeasonTypes[typeIndex];
    static const QHash<QString, int> orders{{"latest", 0}, {"danmaku", 1}, {"played", 2}, {"followed", 3},
                                            {"rated", 4}, {"premiered", 5}, {"released", 6}};
    const int order = request.sort == QLatin1String("popular") ? (st == 1 || st == 4 ? 3 : 2) : orders.value(request.sort, 0);
    QMap<QString, QString> params = {
                                     {"st",             QString::number(st)},
                                     {"season_type",    QString::number(st)},
                                     {"order",          QString::number(order)},
                                     {"sort",           "0"},
                                     {"page",           QString::number(page)},
                                     {"pagesize",       "20"},
                                     {"type",           "1"},
                                     {"style_id",       "-1"},
                                     {"season_version", "-1"},
                                     {"is_finish",      "-1"},
                                     {"copyright",      "-1"},
                                     {"season_status",  "-1"},
                                     {"year",           "-1"},
                                     };
    for (auto it = request.filters.cbegin(); it != request.filters.cend(); ++it)
        params[it.key() == QLatin1String("genre") ? QStringLiteral("style_id") : it.key()] = it.value().toString();

    // QUrlQuery leaves year-span brackets and spaces; the index 400s
    QStringList pairs;
    for (auto it = params.constBegin(); it != params.constEnd(); ++it)
        pairs << encodeComponent(it.key()) + QLatin1Char('=') + encodeComponent(it.value());
    const QJsonObject json =
        apiGet(client, "https://api.bilibili.com/pgc/season/index/result?" + pairs.join(QLatin1Char('&')), {}).toJsonObject();
    noteRefusal(client, json, tr("Bilibili refused this list (%1)."));
    const QJsonArray list = json["data"].toObject()["list"].toArray();

    QList<ShowData> shows;
    for (const auto &v : std::as_const(list)) {
        auto s = v.toObject();
        QString link = QStringLiteral("%1 %2")
                           .arg(QString::number(s["media_id"].toInt()),
                                QString::number(s["season_id"].toInt()));
        ShowData &show = shows.emplaceBack(s["title"].toString(), link, s["cover"].toString(),
                                           const_cast<Bilibili *>(this), s["index_show"].toString(),
                                           kShowTypes[typeIndex]);
        show.score = s["score"].toString();
        show.figure = s["order"].toString();  // the sorted figure in the site's words: 554万追番, 9.9分
    }
    return shows;
}

// a show board's entries, whose links name only the season
QList<ShowData> Bilibili::rankedSeasons(const QJsonArray &items, int seasonType) const {
    const qsizetype at = std::find(std::begin(kSeasonTypes), std::end(kSeasonTypes), seasonType) - std::begin(kSeasonTypes);
    const int type = at < qsizetype(std::size(kShowTypes)) ? kShowTypes[at] : ShowData::None;
    QList<ShowData> shows;
    for (const QJsonValue &value : items) {
        const QJsonObject item = value.toObject();
        const qint64 season = item["season_id"].toInteger();
        if (season <= 0) continue;
        const QString cover = secure(item["cover"].toString());
        ShowData &show = shows.emplaceBack(item["title"].toString(), QStringLiteral("ss %1").arg(season), cover,
                                           const_cast<Bilibili *>(this),
                                           item["new_ep"].toObject()["index_show"].toString(), type);
        show.viewCount = item["stat"].toObject()["view"].toInteger(-1);
        show.score = item["rating"].toString().remove(QStringLiteral("分"));
    }
    return shows;
}

QList<ShowData> Bilibili::videoList(Client *client, const BrowseRequest &request, int page) const {
    const QString sort = request.sort.isEmpty() ? QStringLiteral("recommended") : request.sort;
    const QString n = QString::number(page);
    const auto data = [client](const Client::Response &response) {
        const QJsonObject json = response.toJsonObject();
        noteRefusal(client, json, Bilibili::tr("Bilibili refused this list (%1)."));
        return json["data"].toObject();
    };
    const QString chart = sort == QLatin1String("popular") ? request.filter("chart") : QString();
    // 50 is the most a page of it takes (100 answers -400)
    if (sort == QLatin1String("popular") && chart.isEmpty())
        return videos(data(apiGet(client, "https://api.bilibili.com/x/web-interface/popular",
                                  {{"pn", n}, {"ps", "50"}}))["list"].toArray());
    if (sort == QLatin1String("recommended"))
        return videos(data(apiGetSigned(client, "https://api.bilibili.com/x/web-interface/wbi/index/top/feed/rcmd",
                                        {{"web_location", "1430650"}, {"y_num", "4"}, {"fresh_type", "4"},
                                         {"feed_version", "V8"}, {"fresh_idx", n}, {"fresh_idx_1h", n},
                                         {"brush", n}, {"fetch_row", "1"}, {"homepage_ver", "1"}, {"ps", "20"}}))
                          ["item"].toArray());
    // the charts come whole on one page
    if (page > 1) return {};
    if (chart == QLatin1String("weekly")) {
        QString number = request.filter("weeklyIssue");
        if (number.isEmpty())
            number = QString::number(data(apiGet(client, "https://api.bilibili.com/x/web-interface/popular/series/list"))
                                         ["list"].toArray().at(0)["number"].toInt());
        return videos(data(apiGet(client, "https://api.bilibili.com/x/web-interface/popular/series/one",
                                  {{"number", number}}))["list"].toArray());
    }
    if (chart == QLatin1String("precious"))
        return videos(data(apiGet(client, "https://api.bilibili.com/x/web-interface/popular/precious",
                                  {{"page", "1"}, {"page_size", "100"}}))["list"].toArray());
    if (chart == QLatin1String("rank")) {
        const QString board = request.filter("board");
        if (board.startsWith(QLatin1String("pgc"))) {
            const QString st = board.mid(3);
            const QJsonObject reply = apiGet(client, st == QLatin1String("1")
                                                         ? "https://api.bilibili.com/pgc/web/rank/list"
                                                         : "https://api.bilibili.com/pgc/season/rank/web/list",
                                             {{"day", "3"}, {"season_type", st}}).toJsonObject();
            noteRefusal(client, reply, tr("Bilibili refused this list (%1)."));
            // 番剧's board answers under result, the others under data
            return rankedSeasons((reply.contains("result") ? reply["result"] : reply["data"]).toObject()["list"].toArray(),
                                 st.toInt());
        }
        return videos(data(apiGet(client, "https://api.bilibili.com/x/web-interface/ranking/v2",
                                  {{"rid", board.isEmpty() ? QStringLiteral("0") : board}, {"type", "all"}}))
                          ["list"].toArray());
    }
    if (chart == QLatin1String("music")) {
        QString issue = request.filter("musicIssue");
        if (issue.isEmpty()) {
            const QJsonObject years = data(apiGet(client, "https://api.bilibili.com/x/copyright-music-publicity/toplist/all_period",
                                                  {{"list_type", "1"}}))["list"].toObject();
            QStringList keys = years.keys();
            if (!keys.isEmpty())
                issue = QString::number(years[*std::max_element(keys.begin(), keys.end())].toArray().at(0)["ID"].toInteger());
        }
        // an entry plays its video; one the site cannot play has none
        QJsonArray found;
        for (const QJsonValue &value : data(apiGet(client, "https://api.bilibili.com/x/copyright-music-publicity/toplist/music_list",
                                                   {{"list_id", issue}}))["list"].toArray()) {
            const QJsonObject entry = value.toObject();
            const bool mv = !entry["mv_bvid"].toString().isEmpty();
            const QString bvid = entry[mv ? "mv_bvid" : "creation_bvid"].toString();
            if (bvid.isEmpty()) continue;
            found.append(QJsonObject{{"bvid", bvid}, {"title", entry["music_title"].toString()},
                                     {"pic", entry[mv ? "mv_cover" : "creation_cover"].toString()},
                                     {"author", entry["singer"].toString()}});
        }
        return videos(found);
    }
    return {};
}

bool Bilibili::parseUrl(const QUrl &url, QString &showLink, int &episodeIndex) const {
    const QString host = url.host().toLower();
    if (host != QLatin1String("bilibili.com") && !host.endsWith(QLatin1String(".bilibili.com")))
        return false;

    static const QRegularExpression videoRe(QStringLiteral(R"(^/video/(BV[0-9A-Za-z]{10})/?$)"));
    static const QRegularExpression bangumiRe(QStringLiteral(R"(^/bangumi/play/(ep|ss)(\d+)/?$)"));

    if (const auto video = videoRe.match(url.path()); video.hasMatch()) {
        showLink = video.captured(1);
        const int page = QUrlQuery(url).queryItemValue(QStringLiteral("p")).toInt();
        episodeIndex = page > 0 ? page - 1 : -1;
        return true;
    }
    if (const auto bangumi = bangumiRe.match(url.path()); bangumi.hasMatch()) {
        showLink = bangumi.captured(1) + ' ' + bangumi.captured(2);
        episodeIndex = -1;
        return true;
    }
    return false;
}

int Bilibili::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    return show.link.startsWith(QLatin1String("BV")) ? loadVideo(client, show, parts)
                                                     : loadSeason(client, show, parts);
}

QString Bilibili::showUrl(const QString &link) const {
    if (link.startsWith(QLatin1String("BV"))) return hostUrl() + "video/" + link;
    const QStringList ids = link.split(' ');
    if (ids.size() < 2) return {};
    return hostUrl() + "bangumi/play/" + (ids[0] == QLatin1String("ep") ? "ep" : "ss") + ids[1];
}

QString Bilibili::episodeUrl(const PlaylistItem &episode) const {
    const QStringList ids = episode.link.split('&');
    if (episode.link.startsWith(QLatin1String("BV")))
        return hostUrl() + "video/" + ids[0] + (episode.number > 1 ? "?p=" + QString::number(int(episode.number)) : QString());
    return ids.size() > 1 && !ids[1].isEmpty() && ids[1] != QLatin1String("0") ? hostUrl() + "bangumi/play/ep" + ids[1] : QString();
}

qint64 Bilibili::regularSlotAfter(const QString &schedule, qint64 earlyAt) {
    if (earlyAt <= 0 || !schedule.contains(QStringLiteral("抢先"))) return 0;
    static const QRegularExpression slot(QStringLiteral("每周([一二三四五六日天])\\s*(\\d{1,2})[:：](\\d{2})更新"));
    const auto match = slot.match(schedule);
    if (!match.hasMatch()) return 0;
    const QString day = match.captured(1);
    const int weekday = day == QStringLiteral("天") ? 7 : int(QStringLiteral("一二三四五六日").indexOf(day)) + 1;
    const QTimeZone china = QTimeZone::fromSecondsAheadOfUtc(8 * 3600);
    const QDate from = QDateTime::fromSecsSinceEpoch(earlyAt, china).date();
    const QTime at(match.captured(2).toInt(), match.captured(3).toInt());
    for (int ahead = 0; ahead <= 7; ++ahead) {
        const QDateTime candidate(from.addDays(ahead), at, china);
        if (candidate.date().dayOfWeek() == weekday && candidate.toSecsSinceEpoch() > earlyAt)
            return candidate.toSecsSinceEpoch();
    }
    return 0;
}

int Bilibili::loadSeason(Client *client, ShowData &show, LoadParts parts) const {
    const QStringList ids = show.link.split(' ');
    if (ids.size() < 2) return 0;
    const bool fromUrl = ids[0] == QLatin1String("ep") || ids[0] == QLatin1String("ss");
    const QString startEpId = ids[0] == QLatin1String("ep") ? ids[1] : QString();

    auto json = apiGet(client, "https://api.bilibili.com/pgc/view/web/season",
                       {{ids[0] == QLatin1String("ep") ? "ep_id" : "season_id", ids[1]}}).toJsonObject();

    auto result = json["result"].toObject();
    if (result.isEmpty()) {
        if (!client->isCancelled())
            logWarn() << "Sources" << QStringLiteral("Bilibili:") << "Failed to load season" << show.link
                      << json["code"].toInt() << json["message"].toString();
        noteRefusal(client, json);
        return 0;
    }
    // the season's own type outranks the tab it was found on, since one search serves four of them
    for (int i = 0; i < int(std::size(kSeasonTypes)); ++i)
        if (kSeasonTypes[i] == result["type"].toInt()) show.type = kShowTypes[i];

    const QString seasonId = QString::number(result["season_id"].toInteger());
    if (fromUrl) {
        show.link = QString::number(result["media_id"].toInteger()) + ' ' + seasonId;
        if (show.title.isEmpty()) show.title = result["title"].toString();
    }

    auto episodeList = result["episodes"].toArray();

    int episodeCount = 0;
    for (const auto &v : std::as_const(episodeList)) {
        if (v.toObject()["badge"].toString() != QStringLiteral("预告"))
            episodeCount++;
    }

    // the count leaves trailers out and the newest label names a row, so it builds the list too
    if (parts.testFlag(Episodes) || parts.testFlag(CountOnly)) {
        const QString schedule = result["new_ep"].toObject()["desc"].toString();
        const qint64 now = QDateTime::currentSecsSinceEpoch();
        QString startLink;
        for (int i = 0; i < episodeList.size(); ++i) {
            auto ep = episodeList[i].toObject();
            bool isPreview = (ep["badge"].toString() == QStringLiteral("预告"));
            if (isPreview && i != episodeList.size() - 1) continue;

            QString epId = QString::number(ep["ep_id"].toInteger());
            QString link = seasonId + '&' + epId;
            if (const qint64 epCid = ep["cid"].toInteger(); epCid > 0) {
                link += '&' + QString::number(epCid);
                if (const qint64 aid = ep["aid"].toInteger(); aid > 0) link += '&' + QString::number(aid);
            }
            QString title = ep["title"].toString();
            QString longTitle = ep["long_title"].toString();

            QSharedPointer<PlaylistItem> added;
            if (const VarietyTitle variety = VarietyTitle::parse(title, show.hasVarietyEpisodes());
                variety.variety && !isPreview) {
                added = show.addVarietyEpisode(0, link, variety, longTitle);
            } else {
                bool ok;
                const float number = title.toFloat(&ok);
                const QString name = isPreview ? ep["show_title"].toString(QStringLiteral("(预告) ") + longTitle)
                                   : !ok && !longTitle.isEmpty() ? title + QLatin1Char(' ') + longTitle
                                   : ok ? longTitle : title;
                show.addEpisode(0, ok && !isPreview && number < 100000 ? number : -1, link, name, isPreview);
                added = show.playlist()->last();
            }
            added->thumbnail = secure(ep["cover"].toString());
            // a title's own day beats the upload time, which can fall a day either side
            const qint64 published = ep["pub_time"].toInteger();
            if (published > 0 && added->airedAt == 0) added->airedAt = published;
            if (const qint64 opens = isPreview ? 0 : regularSlotAfter(schedule, published > 0 ? published : added->airedAt);
                opens > now)
                added->availableAt = opens;
            if (epId == startEpId) startLink = link;
        }
        if (parts.testFlag(CountOnly)) return show.playlist() ? show.playlist()->episodeCount() : 0;
        if (!startLink.isEmpty()) show.playlist()->setCurrentIndex(show.playlist()->indexOf(startLink));
    }

    if (!parts.testFlag(Details)) return episodeCount;

    show.coverUrl    = result["cover"].toString();
    show.description = Html::fromPlainText(result["evaluate"].toString());
    const QJsonObject publish = result["publish"].toObject();
    const QDateTime published = QDateTime::fromString(publish["pub_time"].toString(), QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    show.releaseDate = published.isValid() ? published.date().toString(Qt::ISODate) : publish["pub_time_show"].toString();
    show.updateTime  = result["new_ep"].toObject()["desc"].toString();

    auto stat = result["stat"].toObject();
    show.views  = countText(stat["views"].toInteger(), language());
    show.status = stat["follow_text"].toString();

    // the count of ratings goes in counts, which Details shows beside the score
    const auto rating = result["rating"].toObject();
    if (!rating.isEmpty()) show.score = QString::number(rating["score"].toDouble());

    for (const QJsonValue &style : result["styles"].toArray()) {
        const QString label = style.isObject() ? style.toObject()["name"].toString() : style.toString();
        if (!label.isEmpty() && !show.genres.contains(label)) show.genres.push_back(label);
    }
    // a line of each is "role：name"
    const auto credits = [](const QString &lines, QList<Credit> &into) {
        for (const QString &line : lines.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            static const QRegularExpression colon(QStringLiteral("[：:]"));
            const qsizetype at = line.indexOf(colon);
            const QString name = (at > 0 ? line.mid(at + 1) : line).trimmed();
            if (!name.isEmpty()) into.append({name, at > 0 ? line.left(at).trimmed() : QString(), {}});
        }
    };
    credits(result["actors"].toString(), show.cast);
    credits(result["staff"].toString(), show.crew);
    QStringList names, areas;
    for (const char *key : {"jp_title", "alias"})
        if (const QString name = result[QLatin1String(key)].toString().trimmed(); !name.isEmpty()) names << name;
    for (const QJsonValue &area : result["areas"].toArray()) areas << area.toObject()["name"].toString();
    show.addFact("names", names.join(QStringLiteral(", ")));
    show.addFact("region", areas.join(QStringLiteral(" · ")));
    show.addCount("followers", stat["favorites"].toInteger());
    show.addCount("likes", stat["likes"].toInteger());
    show.addCount("coins", stat["coins"].toInteger());
    show.addCount("danmaku", stat["danmakus"].toInteger());
    show.addCount("comments", stat["reply"].toInteger());
    show.addCount("shares", stat["share"].toInteger());
    show.addCount("ratings", rating["count"].toInteger());

    // the series' other seasons are named within it (第二季), so they take its title first
    const QString series = result["series"].toObject()["series_title"].toString(result["title"].toString());
    for (const QJsonValue &value : result["seasons"].toArray()) {
        const QJsonObject season = value.toObject();
        const QString id = QString::number(season["season_id"].toInteger());
        if (id == seasonId) continue;
        const QString title = season["season_title"].toString();
        show.related.append({title.contains(series) ? title : series + QLatin1Char(' ') + title,
                             QString::number(season["media_id"].toInteger()) + QLatin1Char(' ') + id,
                             secure(season["cover"].toString()),
                             season["new_ep"].toObject()["index_show"].toString(season["badge"].toString())});
    }
    return episodeCount;
}

int Bilibili::loadVideo(Client *client, ShowData &show, LoadParts parts) const {
    const QJsonObject json = apiGetSigned(client, "https://api.bilibili.com/x/web-interface/wbi/view",
                                          {{"bvid", show.link}}).toJsonObject();
    const QJsonObject data = json["data"].toObject();
    const QJsonArray pages = data["pages"].toArray();
    if (pages.isEmpty()) {
        if (!client->isCancelled())
            logWarn() << "Sources" << QStringLiteral("Bilibili:") << "Failed to load video" << show.link
                      << json["code"].toInt() << json["message"].toString();
        noteRefusal(client, json);
        return 0;
    }
    if (parts.testFlag(CountOnly)) return pages.size();

    if (show.title.isEmpty()) show.title = data["title"].toString();
    if (show.type == ShowData::None) show.type = ShowData::Video;

    if (parts.testFlag(Episodes)) {
        for (const QJsonValue &v : pages) {
            const QJsonObject page = v.toObject();
            show.addEpisode(0, float(page["page"].toInt()),
                            show.link + '&' + QString::number(page["cid"].toInteger()),
                            pages.size() > 1 ? page["part"].toString() : QString());
        }
        if (pages.size() == 1 && show.playlist()) show.playlist()->solo = true;
    }

    if (parts.testFlag(Details)) {
        show.coverUrl    = data["pic"].toString();
        show.coverAspect = 9.0 / 16;
        show.description = Html::fromPlainText(data["desc"].toString());
        show.releaseDate = QDateTime::fromSecsSinceEpoch(data["pubdate"].toInteger()).toString("yyyy-MM-dd");
        const QJsonObject owner = data["owner"].toObject();
        show.addFact("uploader", owner["name"].toString());
        if (const qint64 mid = owner["mid"].toInteger(); mid > 0) show.uploaderId = QString::number(mid);
        const QJsonObject stat = data["stat"].toObject();
        show.views       = countText(stat["view"].toInteger(), language());
        if (const QString category = data["tname"].toString(); !category.isEmpty())
            show.genres.push_back(category);
        show.addCount("likes", stat["like"].toInteger());
        show.addCount("coins", stat["coin"].toInteger());
        show.addCount("favourites", stat["favorite"].toInteger());
        show.addCount("danmaku", stat["danmaku"].toInteger());
        show.addCount("comments", stat["reply"].toInteger());
        show.addCount("shares", stat["share"].toInteger());
        if (!client->isCancelled()) {
            const QJsonArray related = apiGet(client, "https://api.bilibili.com/x/web-interface/archive/related",
                                              {{"bvid", show.link}}).toJsonObject()["data"].toArray();
            for (const ShowData &video : videos(related))
                show.related.append({video.title, video.link, video.coverUrl, video.subtitle});
        }
    }
    return pages.size();
}

// a bvid is its aid in base 58 with two pairs of digits swapped
qint64 Bilibili::aidOf(const QString &bvid) {
    static const QString alphabet = QStringLiteral("FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf");
    if (bvid.size() != 12 || !bvid.startsWith(QLatin1String("BV1"))) return 0;
    QString digits = bvid;
    std::swap(digits[3], digits[9]);
    std::swap(digits[4], digits[7]);
    quint64 value = 0;
    for (const QChar digit : QStringView(digits).mid(3)) {
        const qsizetype at = alphabet.indexOf(digit);
        if (at < 0) return 0;
        value = value * 58 + quint64(at);
    }
    return qint64((value & 2251799813685247ULL) ^ 23442827791579ULL);
}

qint64 Bilibili::threadAid(Client *client, const CommentRequest &request) const {
    const QString link = request.episodeLink.isEmpty() ? request.showLink : request.episodeLink;
    const QStringList ids = link.split(QLatin1Char('&'));
    if (link.startsWith(QLatin1String("BV"))) return aidOf(ids[0]);
    if (ids.size() > 3) return ids[3].toLongLong();
    // an episode saved before links carried the aid
    if (ids.size() < 2 || ids[1].isEmpty()) return 0;
    const QJsonObject result = apiGet(client, "https://api.bilibili.com/pgc/view/web/season", {{"ep_id", ids[1]}})
                                   .toJsonObject()["result"].toObject();
    for (const QJsonValue &episode : result["episodes"].toArray())
        if (QString::number(episode["ep_id"].toInteger()) == ids[1]) return episode["aid"].toInteger();
    return 0;
}

static Comment biliComment(const QJsonObject &reply) {
    Comment comment;
    comment.id = QString::number(reply["rpid"].toInteger());
    const QJsonObject member = reply["member"].toObject();
    comment.author = member["uname"].toString();
    comment.avatar = secure(member["avatar"].toString());
    const QJsonObject content = reply["content"].toObject();
    comment.text = content["message"].toString();
    const QJsonObject emotes = content["emote"].toObject();
    for (auto it = emotes.constBegin(); it != emotes.constEnd(); ++it)
        comment.emotes.insert(it.key(), secure(it.value().toObject().value(QLatin1String("url")).toString()));
    for (const QJsonValue &picture : content["pictures"].toArray())
        comment.pictures.append(secure(picture["img_src"].toString()));
    comment.postedAt = reply["ctime"].toInteger();
    comment.likes = reply["like"].toInteger();
    comment.replyCount = reply["rcount"].toInt();
    return comment;
}

CommentPage Bilibili::fetchComments(Client *client, const CommentRequest &request) {
    CommentPage page;
    const qint64 aid = threadAid(client, request);
    if (aid <= 0) return page;
    // an anonymous buvid cuts the thread to 3 comments, no cookies pages it whole;
    // risk control answers -352 to the Firefox agent, not Client's default Chrome one
    client->setCookieJarEnabled(false);
    const QMap<QString, QString> plain{{"Referer", "https://www.bilibili.com/"}};
    const auto data = [&](const QString &url, const QMap<QString, QString> &params) {
        for (int attempt = 0;; ++attempt) {
            const QJsonObject json = client->get(url, plain, params).toJsonObject();
            if (json["code"].toInt(-1) == 0) return json["data"].toObject();
            // risk control turns one away now and then, and lets the same one through a moment later
            if (attempt == 0 && json["code"].toInt() == -352 && !client->isCancelled()) {
                client->sleep(1500);
                continue;
            }
            if (!client->isCancelled() && json.contains("code"))
                client->setLastError(refusal(tr("Bilibili refused the comments (%1)."), json));
            return QJsonObject();
        }
    };
    const QString oid = QString::number(aid);
    if (!request.parentId.isEmpty()) {
        const int at = qMax(1, request.cursor.toInt());
        const QJsonObject replies = data(QStringLiteral("https://api.bilibili.com/x/v2/reply/reply"),
            {{"type", "1"}, {"oid", oid}, {"root", request.parentId}, {"pn", QString::number(at)}, {"ps", "20"}});
        for (const QJsonValue &reply : replies["replies"].toArray()) page.comments.append(biliComment(reply.toObject()));
        if (at * 20 < replies["page"].toObject()["count"].toInteger()) page.next = QString::number(at + 1);
        return page;
    }
    const QJsonObject thread = data(QStringLiteral("https://api.bilibili.com/x/v2/reply/main"),
        {{"type", "1"}, {"oid", oid}, {"mode", request.newest ? "2" : "3"},
         {"next", request.cursor.isEmpty() ? QStringLiteral("0") : request.cursor}, {"ps", "20"}});
    const QJsonObject cursor = thread["cursor"].toObject();
    page.total = cursor["all_count"].toInteger(-1);
    if (!cursor["is_end"].toBool(true)) page.next = QString::number(cursor["next"].toInteger());
    QJsonArray replies;
    // the uploader's pinned comment leads the first page
    if (request.cursor.isEmpty()) {
        replies = thread["top_replies"].toArray();
        if (const QJsonObject upper = thread["top"].toObject()["upper"].toObject(); !upper.isEmpty() && replies.isEmpty())
            replies.append(upper);
    }
    const qsizetype pinned = replies.size();
    for (const QJsonValue &reply : thread["replies"].toArray()) replies.append(reply);
    for (qsizetype i = 0; i < replies.size(); ++i) {
        const QJsonObject reply = replies.at(i).toObject();
        Comment comment = biliComment(reply);
        comment.pinned = i < pinned;
        QList<Comment> sent;
        for (const QJsonValue &child : reply["replies"].toArray()) sent.append(biliComment(child.toObject()));
        if (!sent.isEmpty()) page.replies.insert(comment.id, sent);
        page.comments.append(std::move(comment));
    }
    return page;
}

QList<VideoServer> Bilibili::loadServers(Client * , const PlaylistItem *episode) const {
    return {{"Default", episode->link}};
}

bool Bilibili::reportProgress(Client *client, const QString &episodeLink, double seconds, double duration) {
    const QString token = csrf();
    if (token.isEmpty() || m_syncRefused.load(std::memory_order_relaxed)) return false;
    const QStringList parts = episodeLink.split('&');
    QMap<QString, QString> form{
        {"csrf", token}, {"dt", "2"}, {"play_type", "0"},
        {"played_time", QString::number(qint64(seconds))},
        {"video_duration", QString::number(qint64(duration))},
    };
    if (parts[0].startsWith(QLatin1String("BV"))) {
        if (parts.size() < 2) return false;
        form["bvid"] = parts[0];
        form["cid"]  = parts[1];
        form["type"] = "3";
    } else {
        if (parts.size() < 4) return false;
        form["sid"]  = parts[0];
        form["epid"] = parts[1];
        form["cid"]  = parts[2];
        form["aid"]  = parts[3];
        form["type"] = "4";
        form["sub_type"] = "1";
    }
    const auto requestHeaders = withWebSession(client, headers());
    Client scoped = client->withSession(QStringLiteral("bilibili"));
    scoped.setVerbose(false);
    const auto response = scoped.post("https://api.bilibili.com/x/click-interface/web/heartbeat", form, requestHeaders);
    if (client->isCancelled()) return false;
    noteServerClock(response.header(QStringLiteral("Date")));
    const int code = response.toJsonObject().value("code").toInt(-1);
    if (code == 0) return true;
    const bool refused = code == -101 || code == -111;
    m_syncRefused.store(refused, std::memory_order_relaxed);
    if (refused) tellEnded(m_account->fields().value(QStringLiteral("SESSDATA")));
    logWarn() << "Sync" << QStringLiteral("Bilibili:") << "progress sync refused:" << (code == -1 ? response.error : QString::number(code))
              << (refused ? "- sign in again from Settings > Accounts" : "");
    return false;
}

bool Bilibili::shouldTellEnded(const QString &sessdata) {
    static QMutex mutex;
    static QString told;
    static bool loaded = false;
    QMutexLocker lock(&mutex);
    const QString key = QStringLiteral("bilibili/toldEnded");
    const QString fingerprint = Config::linkKey("", sessdata);
    if (!loaded) {
        told = Settings::instance().value(key).toString();
        loaded = true;
    }
    if (told == fingerprint) return false;
    told = fingerprint;
    Settings &settings = Settings::instance();
    if (QThread::currentThread() == settings.thread())
        settings.setValue(key, fingerprint);
    else
        QMetaObject::invokeMethod(&settings, [key, fingerprint]() { Settings::instance().setValue(key, fingerprint); },
                                  Qt::QueuedConnection);
    return true;
}

void Bilibili::tellEnded(const QString &sessdata) {
    if (sessdata.isEmpty() || !shouldTellEnded(sessdata)) return;
    MainWindow::instance().reportWarning(tr("Your Bilibili session ended, so member content and progress sync have stopped."),
                                         QStringLiteral("Bilibili"), QStringLiteral("openAccounts"));
}

void Bilibili::noteServerClock(const QString &dateHeader) {
    if (dateHeader.isEmpty()) return;
    const QDateTime served = QDateTime::fromString(dateHeader, Qt::RFC2822Date);
    if (!served.isValid()) return;
    const qint64 sample = served.toSecsSinceEpoch() - QDateTime::currentSecsSinceEpoch();
    const qint64 previous = m_clockSkew.load(std::memory_order_relaxed);
    m_clockSkew.store(previous == 0 ? sample : (previous * 3 + sample) / 4,
                      std::memory_order_relaxed);
}

WatchHistory::RemoteProgress Bilibili::fetchProgress(Client *client, const QString &episodeLink) {
    if (csrf().isEmpty() || m_syncRefused.load(std::memory_order_relaxed)) return {};
    const QStringList parts = episodeLink.split('&');

    QMap<QString, QString> params;
    if (parts[0].startsWith(QLatin1String("BV"))) {
        if (parts.size() < 2) return {};
        params = {{"bvid", parts[0]}, {"cid", parts[1]}};
    } else {
        if (parts.size() < 4) return {};
        params = {{"ep_id", parts[1]}, {"cid", parts[2]}, {"aid", parts[3]}};
    }

    const QString query = signedQuery(client, std::move(params));
    Client scoped = client->withSession(QStringLiteral("bilibili"));
    scoped.setVerbose(false);
    const auto response =
        scoped.get(QStringLiteral("https://api.bilibili.com/x/player/wbi/v2?") + query,
                   withWebSession(client, headers()));
    if (client->isCancelled()) return {};
    noteServerClock(response.header(QStringLiteral("Date")));

    const QJsonObject json = response.toJsonObject();
    if (json.value("code").toInt(-1) != 0) {
        logWarn() << "Sync" << QStringLiteral("Bilibili:") << "progress read refused:" << json.value("code").toInt(-1);
        return {};
    }
    RemoteProgress out;
    out.answered = true;
    out.seconds = json.value("data").toObject().value("last_play_time").toDouble() / 1000.0;
    out.serverAt = QDateTime::currentSecsSinceEpoch() + clockSkew();
    out.valid = out.seconds > 0.0;
    return out;
}

namespace {

constexpr qint64 kDnsCacheMs = 60'000;
constexpr int kSurveyDeadlineMs = 3000;
constexpr int kMaxLookups = 20;

qsizetype hostStart(const QString &url) {
    const qsizetype scheme = url.indexOf(QLatin1String("://"));
    return scheme < 0 ? -1 : scheme + 3;
}

QString hostOf(const QString &url) {
    const qsizetype from = hostStart(url);
    if (from < 0) return {};
    const qsizetype end = url.indexOf(QLatin1Char('/'), from);
    return url.mid(from, (end < 0 ? url.size() : end) - from);
}

QString hostName(const QString &url) {
    QString host = hostOf(url);
    if (const qsizetype colon = host.lastIndexOf(QLatin1Char(':')); colon > 0) host.truncate(colon);
    return host;
}

// PCDN last: peers cut files off and drop out of DNS
int hostRank(const QString &host) {
    if (host.endsWith(QLatin1String(".akamaized.net"))) return 0;
    if (host.startsWith(QLatin1String("upos-")) && host.contains(QLatin1String("mirror")))
        return host.section(QLatin1Char('.'), 0, 0).endsWith(QLatin1String("ov")) ? 0 : 2;
    if (host.startsWith(QLatin1String("upos-"))) return 3;
    if (host.contains(QLatin1String("bcache")) || host.startsWith(QLatin1String("cn-"))) return 4;
    return 5;
}

QString hostReplaced(const QString &url, const QString &host) {
    const qsizetype from = hostStart(url);
    const qsizetype end = from < 0 ? -1 : url.indexOf(QLatin1Char('/'), from);
    if (end < 0) return url;
    return url.left(from) + host + url.mid(end);
}

QStringList streamMirrors(const QJsonObject &stream) {
    QStringList urls;
    for (const auto &key : {"baseUrl", "base_url", "url"}) {
        if (const QString u = stream[key].toString(); !u.isEmpty()) { urls << u; break; }
    }
    for (const auto &key : {"backupUrl", "backup_url"}) {
        const QJsonArray backups = stream[key].toArray();
        if (backups.isEmpty()) continue;
        for (const QJsonValue &v : backups)
            if (const QString u = v.toString(); !u.isEmpty()) urls << u;
        break;
    }

    QStringList perHost;
    QSet<QString> seen;
    for (const QString &url : std::as_const(urls)) {
        const QString host = hostName(url);
        if (!host.isEmpty() && !seen.contains(host)) {
            seen.insert(host);
            perHost << url;
        }
    }
    return perHost;
}

struct Stream {
    QJsonObject json;
    QStringList mirrors;
};

QList<Stream> streamsOf(const QJsonArray &group) {
    QList<Stream> streams;
    streams.reserve(group.size());
    for (const QJsonValue &v : group) {
        Stream stream{v.toObject(), {}};
        stream.mirrors = streamMirrors(stream.json);
        streams.append(std::move(stream));
    }
    return streams;
}

QStringList distinctHosts(std::initializer_list<const QList<Stream> *> groups) {
    QStringList hosts;
    QSet<QString> seen;
    for (const QList<Stream> *group : groups)
        for (const Stream &stream : *group)
            for (const QString &url : stream.mirrors)
                if (QString host = hostName(url); !host.isEmpty() && !seen.contains(host)) {
                    seen.insert(host);
                    hosts.append(std::move(host));
                }
    return hosts;
}

class MirrorPicker {
public:
    explicit MirrorPicker(const QString &own) {
        if (!own.isEmpty()) m_targets << own;
        for (const char *host : {"upos-sz-mirrorcosov.bilivideo.com", "upos-sz-mirrorcos.bilivideo.com"})
            if (!m_targets.contains(QLatin1String(host))) m_targets << QString::fromLatin1(host);
        m_own = !own.isEmpty();
    }
    const QStringList &targets() const { return m_targets; }

    void survey(const Client *client, const QStringList &hosts) {
        QStringList unknown;
        for (const QString &host : hosts) {
            if (const auto cached = cachedAnswer(host)) classify(host, *cached);
            else if (unknown.size() < kMaxLookups) unknown << host;
        }
        if (unknown.isEmpty() || client->isCancelled()) return;

        QObject context;
        QEventLoop loop;
        QHash<QString, bool> answers;
        int pending = unknown.size();
        for (const QString &host : std::as_const(unknown)) {
            QHostInfo::lookupHost(host, &context, [&, host](const QHostInfo &info) {
                answers.insert(host, info.error() == QHostInfo::NoError);
                if (--pending == 0) loop.quit();
            });
        }
        QTimer::singleShot(kSurveyDeadlineMs, &loop, &QEventLoop::quit);
        loop.exec();

        for (const QString &host : std::as_const(unknown)) {
            const auto it = answers.constFind(host);
            if (it == answers.constEnd()) { m_dead.insert(host); continue; }
            remember(host, *it);
            classify(host, *it);
        }
    }

    QStringList ranked(const QStringList &mirrors) {
        struct Option { int score; QString url; };
        QList<Option> options;
        QSet<QString> taken;
        const auto add = [&](int score, const QString &url) {
            const QString host = hostName(url);
            if (host.isEmpty() || taken.contains(host) || !m_reachable.contains(host)) return;
            taken.insert(host);
            options.append({score, url});
        };
        for (const QString &url : mirrors) add(hostRank(hostName(url)) * 10, url);
        for (const QString &url : mirrors) {
            const QString path = url.mid(hostStart(url) + hostOf(url).size());
            if (hostName(url).endsWith(QLatin1String(".akamaized.net")) || path.startsWith(QLatin1String("/v1/resource")))
                continue;
            for (int i = 0; i < m_targets.size(); ++i)
                add(m_own && i == 0 ? -1 : hostRank(m_targets[i]) * 10 + 5 + i, hostReplaced(url, m_targets[i]));
            break;
        }
        std::stable_sort(options.begin(), options.end(),
                         [](const Option &a, const Option &b) { return a.score < b.score; });
        QStringList urls;
        for (const Option &option : std::as_const(options)) {
            urls << option.url;
            if (urls.size() == 4) break;
        }
        if (urls.isEmpty() && !mirrors.isEmpty()) urls << mirrors.first();
        if (!urls.isEmpty() && !mirrors.contains(urls.first())) ++m_retargeted;
        return urls;
    }

    int reachable() const  { return m_reachable.size(); }
    int dead() const       { return m_dead.size(); }
    int retargeted() const { return m_retargeted; }

private:
    void classify(const QString &host, bool resolved) {
        if (resolved) m_reachable << host;
        else          m_dead.insert(host);
    }

    struct Answer { bool resolved = false; qint64 atMs = 0; };
    static QMutex &cacheMutex() { static QMutex mutex; return mutex; }
    static QHash<QString, Answer> &cache() { static QHash<QString, Answer> cache; return cache; }

    static std::optional<bool> cachedAnswer(const QString &host) {
        QMutexLocker locked(&cacheMutex());
        const auto it = cache().constFind(host);
        if (it == cache().constEnd() || QDateTime::currentMSecsSinceEpoch() - it->atMs >= kDnsCacheMs)
            return std::nullopt;
        return it->resolved;
    }

    static void remember(const QString &host, bool resolved) {
        QMutexLocker locked(&cacheMutex());
        cache().insert(host, {resolved, QDateTime::currentMSecsSinceEpoch()});
    }

    QStringList   m_targets;
    bool          m_own = false;
    QStringList   m_reachable;
    QSet<QString> m_dead;
    int           m_retargeted = 0;
};

QList<QUrl> urlsOf(const QStringList &urls) {
    QList<QUrl> out;
    for (const QString &url : urls) out << QUrl(url, QUrl::StrictMode);
    return out;
}

}

static qint64 findInt(const QJsonValue &value, QLatin1String key, int depth = 0) {
    if (depth > 6) return 0;
    if (value.isObject()) {
        const QJsonObject object = value.toObject();
        const auto hit = object.constFind(key);
        if (hit != object.constEnd() && hit->toInteger() > 0)
            return hit->toInteger();
        for (const QJsonValue &child : object)
            if (const qint64 found = findInt(child, key, depth + 1)) return found;
    } else if (value.isArray()) {
        for (const QJsonValue &child : value.toArray())
            if (const qint64 found = findInt(child, key, depth + 1)) return found;
    }
    return 0;
}

static QJsonObject unwrapSource(const QJsonObject &json) {
    QJsonObject root = json;
    if (root.contains("raw"))  root = root["raw"].toObject();
    if (root.contains("data")) root = root["data"].toObject();
    if (root.contains("result")) {
        auto inner = root["result"].toObject();
        if (inner.contains("video_info")) root = inner;
    }
    if (root.contains("video_info")) return root["video_info"].toObject();
    if (root.contains("dash") || root.contains("durl") || root.contains("durls")) return root;
    return {};
}

static QString audioQualityName(int id, const QString &fallback) {
    switch (id) {
    case 30216: return QStringLiteral("64K");
    case 30232: return QStringLiteral("132K");
    case 30280: return QStringLiteral("192K");
    case 30250: return QStringLiteral("杜比全景声");
    case 30251: return QStringLiteral("Hi-Res无损");
    }
    return fallback;
}

static QString videoQualityName(int qn, int height) {
    switch (qn) {
    case 6:   return QStringLiteral("240P 极速");
    case 16:  return QStringLiteral("360P 流畅");
    case 32:  return QStringLiteral("480P 清晰");
    case 64:  return QStringLiteral("720P 高清");
    case 74:  return QStringLiteral("720P60 高帧率");
    case 80:  return QStringLiteral("1080P 高清");
    case 100: return QStringLiteral("智能修复");
    case 112: return QStringLiteral("1080P 高码率");
    case 116: return QStringLiteral("1080P60 高帧率");
    case 120: return QStringLiteral("4K 超清");
    case 125: return QStringLiteral("HDR 真彩色");
    case 126: return QStringLiteral("杜比视界");
    case 127: return QStringLiteral("8K 超高清");
    case 129: return QStringLiteral("HDR Vivid");
    }
    return height > 0 ? QStringLiteral("%1P").arg(height) : QStringLiteral("Q%1").arg(qn);
}

static QString videoCodecName(int codecid) {
    switch (codecid) {
    case 7:  return QStringLiteral("AVC");
    case 12: return QStringLiteral("HEVC");
    case 13: return QStringLiteral("AV1");
    }
    return {};
}

// HDR 真彩色, 杜比视界 and HDR Vivid
static bool isHdr(int qn) { return qn == 125 || qn == 126 || qn == 129; }

static int videoRank(int qn, int codecid) {
    const int codec = codecid == 13 ? 2 : codecid == 12 ? 1 : 0;
    return (isHdr(qn) ? 0 : qn) * 10 + codec;
}

Source Bilibili::extractSource(Client *client, VideoServer server) {
    Source source;

    const QStringList parts = server.link.split('&');
    if (parts.size() < 2) return source;
    const bool upload = parts[0].startsWith(QLatin1String("BV"));
    const qint64 listedCid = upload ? parts[1].toLongLong()
                           : parts.size() > 2 ? parts[2].toLongLong() : 0;
    const qint64 listedAid = !upload && parts.size() > 3 ? parts[3].toLongLong() : 0;

    QMap<QString, QString> params = {{"fnval", "4048"}, {"fnver", "0"}, {"fourk", "1"}};
    if (upload) {
        params["bvid"] = parts[0];
        params["cid"]  = parts[1];
    } else {
        params["ep_id"] = parts[1];
    }

    const Client::Response reply = apiGet(client, upload ? "https://api.bilibili.com/x/player/playurl"
                                                         : "https://api.bilibili.com/pgc/player/web/v2/playurl", params);
    auto json = reply.toJsonObject();
    // no answer at all is a network failure, not a refusal
    if (json.isEmpty() && !reply.error.isEmpty()) throw AppException(reply.error, QStringLiteral("Bilibili"));

    auto videoInfo = unwrapSource(json);

    const int code = json["code"].toInt(-1);
    const bool isPreviewing = videoInfo["is_preview"].toInt(0) == 1;
    const int quality = videoInfo["quality"].toInt();
    logInfo() << "Sources" << QStringLiteral("Bilibili:") << "playurl: code=" << code
           << "preview=" << isPreviewing
           << "quality=" << quality
           << "dash=" << videoInfo.contains("dash")
           << "videos=" << videoInfo["dash"].toObject()["video"].toArray().size();

    if (isPreviewing) {
        logWarn() << "Sources" << QStringLiteral("Bilibili:") << "preview/trial content returned; the account cannot watch this in full";
        throw AppException(
            isSignedIn()
                ? tr("Bilibili only offers a preview of this episode to your account. "
                     "It is member-only, region-locked, or not yet released.")
                : tr("Bilibili only offers a preview of this episode when signed out. Sign in under Settings > "
                     "Accounts to watch it in full."),
            QStringLiteral("Bilibili"));
    }
    if (code != 0 && videoInfo.isEmpty())
        throw AppException(refusal(tr("Bilibili refused this episode (%1)."), json), QStringLiteral("Bilibili"));

    if (const qint64 cid = listedCid > 0 ? listedCid : findInt(json, QLatin1String("cid")); cid > 0) {
        const int durationMs = int(findInt(json, QLatin1String("timelength")));
        const qint64 aid = listedAid > 0 ? listedAid : findInt(json, QLatin1String("aid"));
        offerDanmaku(source, QStringLiteral("bili-%1").arg(cid),
                     {{"cid", cid}, {"aid", aid}, {"durationMs", durationMs}});
    }

    MirrorPicker mirrors(cdnHost());

    QHash<int, QString> qualityNames;
    for (const QJsonValue &v : videoInfo["support_formats"].toArray()) {
        const QJsonObject format = v.toObject();
        if (const QString name = format["new_description"].toString().trimmed(); !name.isEmpty())
            qualityNames.insert(format["quality"].toInt(), name);
    }
    const auto qualityName = [&qualityNames](int qn, int height) {
        return qualityNames.value(qn, videoQualityName(qn, height));
    };
    if (videoInfo.contains("dash")) {
        const QJsonObject dash = videoInfo["dash"].toObject();
        QJsonArray hiRes;
        if (const QJsonValue lossless = dash["flac"].toObject()["audio"]; lossless.isObject())
            hiRes.append(lossless);
        const QList<Stream> flac   = streamsOf(hiRes);
        const QList<Stream> dolby  = streamsOf(dash["dolby"].toObject()["audio"].toArray());
        const QList<Stream> audios = streamsOf(dash["audio"].toArray());
        const QList<Stream> videos = streamsOf(dash["video"].toArray());

        mirrors.survey(client, distinctHosts({&videos, &audios, &dolby, &flac}) + mirrors.targets());

        auto addAudio = [&](const Stream &stream, const QString &fallbackName) {
            const int bw = stream.json["bandwidth"].toInt();
            if (const QStringList urls = mirrors.ranked(stream.mirrors); !urls.isEmpty()) {
                source.audios.emplaceBack(QUrl(urls.first(), QUrl::StrictMode),
                                            audioQualityName(stream.json["id"].toInt(), fallbackName), "", bw);
                source.audios.last().alternates = urlsOf(urls.mid(1));
            }
        };
        for (const Stream &stream : flac)   addAudio(stream, QStringLiteral("Hi-Res无损"));
        for (const Stream &stream : dolby)  addAudio(stream, QStringLiteral("杜比全景声"));
        for (const Stream &stream : audios) addAudio(stream, Track::formatBitrate(stream.json["bandwidth"].toInt()));

        for (const Stream &stream : videos) {
            const int h  = stream.json["height"].toInt();
            const int bw = stream.json["bandwidth"].toInt();
            QString label = qualityName(stream.json["id"].toInt(), h);
            if (const QString codec = videoCodecName(stream.json["codecid"].toInt()); !codec.isEmpty())
                label += QStringLiteral(" · ") + codec;
            if (const QStringList urls = mirrors.ranked(stream.mirrors); !urls.isEmpty()) {
                source.videos.emplaceBack(QUrl(urls.first(), QUrl::StrictMode), label, h, bw);
                source.videos.last().alternates = urlsOf(urls.mid(1));
                source.videos.last().rank = videoRank(stream.json["id"].toInt(), stream.json["codecid"].toInt());
                source.videos.last().hdr = isHdr(stream.json["id"].toInt());
            }
        }
    }
    else if (videoInfo.contains("durl")) {
        const QList<Stream> durl = streamsOf(videoInfo["durl"].toArray());
        mirrors.survey(client, distinctHosts({&durl}) + mirrors.targets());
        for (const Stream &stream : durl) {
            if (const QStringList urls = mirrors.ranked(stream.mirrors); !urls.isEmpty()) {
                source.videos.emplaceBack(QUrl(urls.first(), QUrl::StrictMode),
                                            qualityName(videoInfo["quality"].toInt(), 0));
                source.videos.last().alternates = urlsOf(urls.mid(1));
            }
        }
    } else if (videoInfo.contains("durls")) {
        QJsonArray inner;
        QList<int> qualities;
        for (const QJsonValue &v : videoInfo["durls"].toArray()) {
            const QJsonObject item = v.toObject();
            const QJsonObject first = item["durl"].toArray().at(0).toObject();
            if (first.isEmpty()) continue;
            inner.append(first);
            qualities.append(item["quality"].toInt());
        }
        const QList<Stream> durls = streamsOf(inner);
        mirrors.survey(client, distinctHosts({&durls}) + mirrors.targets());
        for (qsizetype i = 0; i < durls.size(); ++i) {
            if (const QStringList urls = mirrors.ranked(durls[i].mirrors); !urls.isEmpty()) {
                source.videos.emplaceBack(QUrl(urls.first(), QUrl::StrictMode), qualityName(qualities[i], 0));
                source.videos.last().alternates = urlsOf(urls.mid(1));
            }
        }
    } else {
        logWarn() << "Sources" << QStringLiteral("Bilibili:") << "No video streams found in response";
        throw AppException(tr("Bilibili has no video for this episode yet. Try again later."),
                           QStringLiteral("Bilibili"));
    }

    logInfo() << "Sources" << QStringLiteral("Bilibili:") << "Extracted:" << source.videos.size() << "video,"
           << source.audios.size() << "audio streams;" << "mirrors"
           << mirrors.reachable() << "reachable," << mirrors.dead() << "unresolvable";
    if (!source.videos.isEmpty())
        logInfo() << "Sources" << QStringLiteral("Bilibili:") << "Playing from" << source.videos.first().url.host()
                  << "with" << source.videos.first().alternates.size() << "fallback host(s)";
    if (mirrors.retargeted() > 0)
        logInfo() << "Sources" << QStringLiteral("Bilibili:") << mirrors.retargeted() << "stream(s) moved onto a better mirror";
    if (mirrors.reachable() == 0)
        logWarn() << "Sources" << QStringLiteral("Bilibili:") << "no playurl mirror resolves - check DNS or the bilibili/proxy relay";

    source.addHeader("Referer", "https://www.bilibili.com/");
    source.addHeader("User-Agent", headers().value("User-Agent"));
    return source;
}

namespace {

constexpr char kGenerate[] = "https://passport.bilibili.com/x/passport-login/web/qrcode/generate";
constexpr char kPoll[]     = "https://passport.bilibili.com/x/passport-login/web/qrcode/poll";

QMap<QString, QString> loginHeaders() {
    return {
        {QStringLiteral("Referer"),    QStringLiteral("https://passport.bilibili.com/login")},
        {QStringLiteral("Origin"),     QStringLiteral("https://passport.bilibili.com")},
        {QStringLiteral("User-Agent"), QString::fromLatin1(kFirefoxUserAgent)},
        {QStringLiteral("Accept"),     QStringLiteral("application/json, text/plain, */*")},
    };
}

const QStringList &requiredCookies() {
    static const QStringList names{QStringLiteral("SESSDATA"), QStringLiteral("bili_jct"),
                                   QStringLiteral("DedeUserID")};
    return names;
}

}

BilibiliAccount::LoginTicket BilibiliAccount::beginLogin(Client *client) {
    if (!client) return {};
    Client scoped = client->withSession(QStringLiteral("bilibili"));
    const auto response = scoped.setBypassEnabled(false).get(QLatin1String(kGenerate), loginHeaders());

    const QJsonObject json = response.toJsonObject();
    if (response.code != 200 || json.value(QStringLiteral("code")).toInt(-1) != 0) {
        logWarn() << "Sources" << QStringLiteral("Bilibili:") << "could not start a sign-in:" << response.code
                  << json.value(QStringLiteral("message")).toString();
        return {};
    }

    const QJsonObject data = json.value(QStringLiteral("data")).toObject();
    LoginTicket ticket;
    ticket.qrcodeKey  = data.value(QStringLiteral("qrcode_key")).toString();
    ticket.confirmUrl = QUrl(data.value(QStringLiteral("url")).toString());
    if (!ticket.isValid()) logWarn() << "Sources" << QStringLiteral("Bilibili:") << "the sign-in ticket came back incomplete";
    return ticket;
}

BilibiliAccount::LoginPoll BilibiliAccount::pollLogin(Client *client, const LoginTicket &ticket) {
    LoginPoll result;
    if (!client || !ticket.isValid()) { result.status = LoginStatus::Failed; return result; }

    Client scoped = client->withSession(QStringLiteral("bilibili"));
    const auto response = scoped.setBypassEnabled(false).get(
        QLatin1String(kPoll), loginHeaders(),
        {{QStringLiteral("qrcode_key"), ticket.qrcodeKey}});

    const QJsonObject json = response.toJsonObject();
    if (response.code != 200 || json.isEmpty()) { result.status = LoginStatus::Failed; return result; }

    const QJsonObject data = json.value(QStringLiteral("data")).toObject();
    switch (data.value(QStringLiteral("code")).toInt(-1)) {
    case 86101: result.status = LoginStatus::Pending; return result;
    case 86090: result.status = LoginStatus::Scanned; return result;
    case 86038: result.status = LoginStatus::Expired; return result;
    case 0:     break;
    default:    result.status = LoginStatus::Failed;  return result;
    }

    // the key is spent now, so a sign-in without a session ends here
    result.cookies = sessionFrom(&scoped, data.value(QStringLiteral("url")).toString(), response.header("Set-Cookie"));
    result.status = LoginStatus::Confirmed;
    return result;
}

QMap<QString, QString> BilibiliAccount::sessionFrom(Client *client, const QString &link, const QString &setCookies) {
    QMap<QString, QString> cookies;
    const auto take = [&cookies](const QString &header) {
        for (const QNetworkCookie &cookie : QNetworkCookie::parseCookies(header.toUtf8()))
            if (!cookie.value().isEmpty()) cookies.insert(QString::fromUtf8(cookie.name()), QString::fromUtf8(cookie.value()));
    };
    take(setCookies);
    const auto missing = [&cookies] {
        QStringList names;
        for (const QString &name : requiredCookies())
            if (cookies.value(name).isEmpty()) names << name;
        return names;
    };
    QUrl url(link);
    int opened = 0;
    if (const QUrlQuery query(url); query.hasQueryItem(QStringLiteral("SESSDATA"))) {
        for (const auto &item : query.queryItems(QUrl::FullyDecoded))
            if (!item.second.isEmpty()) cookies.insert(item.first, item.second);
    } else if (client) {
        // the session lives only in settings, so signing out ends it
        Client opener = *client;
        opener.setBypassEnabled(false).setFollowRedirects(false).setCookieJarEnabled(false);
        // since 2026-08 the link is a one-time ticket whose answers set the cookies
        for (int hop = 0; hop < 5 && url.scheme() == QLatin1String("https") && !missing().isEmpty(); ++hop) {
            const auto response = opener.get(
                url.toString(QUrl::FullyEncoded),
                {{QStringLiteral("User-Agent"), QString::fromLatin1(kFirefoxUserAgent)},
                 {QStringLiteral("Referer"), QStringLiteral("https://passport.bilibili.com/")}});
            opened = response.code;
            take(response.header("Set-Cookie"));
            const QString location = response.header("Location");
            if (opened < 300 || opened > 399 || location.isEmpty()) break;
            url = url.resolved(QUrl(location));
        }
    }
    if (const QStringList gone = missing(); !gone.isEmpty()) {
        logWarn() << "Sources" << QStringLiteral("Bilibili:") << "the sign-in gave no" << gone.join(QStringLiteral(", "))
                  << "from" << url.host()
                  << QStringLiteral("(HTTP %1, cookies: %2)").arg(opened).arg(cookies.keys().join(QStringLiteral(", ")));
        return {};
    }
    return cookies;
}

namespace {
QString qrDataUrl(const QString &text) {
    const QByteArray data = text.toUtf8();
    if (data.isEmpty()) return {};
    const auto *bytes = reinterpret_cast<const std::uint8_t *>(data.constData());
    std::optional<qrcodegen::QrCode> code;
    try {
        code = qrcodegen::QrCode::encodeBinary({bytes, bytes + data.size()}, qrcodegen::QrCode::Ecc::MEDIUM);
    } catch (const qrcodegen::data_too_long &) {
        return {};
    }
    constexpr int quietZone = 4;
    const int size = code->getSize();
    QImage image(size + quietZone * 2, size + quietZone * 2, QImage::Format_RGB32);
    image.fill(Qt::white);
    for (int y = 0; y < size; ++y)
        for (int x = 0; x < size; ++x)
            if (code->getModule(x, y)) image.setPixel(x + quietZone, y + quietZone, qRgb(0, 0, 0));
    QByteArray png;
    QBuffer buffer(&png);
    buffer.open(QIODevice::WriteOnly);
    if (!image.save(&buffer, "PNG")) return {};
    return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.toBase64());
}
}

BilibiliAccount::BilibiliAccount(QObject *parent) : Account(Config::BilibiliCookies, parent) {
    look();
    QTimer::singleShot(1500, this, [this]() { refresh(); });
}

BilibiliAccount::~BilibiliAccount() {
    m_loginCancel.cancel();
    m_checkCancel.cancel();
    m_loginRuns.waitAll("Bilibili login");
    waitFor(m_accountFuture, "Bilibili account");
}

QString BilibiliAccount::label() const { return tr("Bilibili"); }

QString BilibiliAccount::hint() const {
    return tr("Sign in shows a QR code to scan with the Bilibili app. Browsing, search and free episodes work without "
              "an account.");
}

QString BilibiliAccount::offlineHint() const {
    return tr("Member content and sync need an account");
}

QStringList BilibiliAccount::required() const { return requiredCookies(); }

QDateTime BilibiliAccount::sessionEnd(const QString &sessdata) {
    const qint64 epoch = QUrl::fromPercentEncoding(sessdata.toUtf8()).section(QLatin1Char(','), 1, 1).toLongLong();
    const QDateTime end = QDateTime::fromSecsSinceEpoch(epoch);
    const QDateTime now = QDateTime::currentDateTime();
    return epoch > 0 && end > now.addYears(-2) && end < now.addYears(30) ? end : QDateTime();
}

Account::Standing BilibiliAccount::standingFrom(const QJsonObject &nav) {
    Standing standing;
    standing.signedIn = nav.value(QStringLiteral("isLogin")).toBool();
    standing.name = nav.value(QStringLiteral("uname")).toString();
    standing.asked = true;
    standing.member = nav.value(QStringLiteral("vipStatus")).toInt() == 1;
    if (standing.member) {
        standing.plan = nav.value(QStringLiteral("vip_label")).toObject().value(QStringLiteral("text")).toString();
        if (standing.plan.isEmpty())
            standing.plan = nav.value(QStringLiteral("vipType")).toInt() == 2 ? QStringLiteral("年度大会员") : QStringLiteral("大会员");
    }
    if (const qint64 due = nav.value(QStringLiteral("vip_due_date")).toInteger(); due > 0)
        standing.until = QDateTime::fromMSecsSinceEpoch(due).date();
    const auto add = [&standing](const QString &label, const QString &value) { if (!value.isEmpty()) standing.details.append({label, value}); };
    if (const qint64 mid = nav.value(QStringLiteral("mid")).toInteger(); mid > 0) add(tr("User ID"), QString::number(mid));
    const QJsonObject level = nav.value(QStringLiteral("level_info")).toObject();
    if (level.contains(QStringLiteral("current_level"))) {
        const int now = level.value(QStringLiteral("current_level")).toInt();
        const qint64 exp = level.value(QStringLiteral("current_exp")).toInteger(-1), next = level.value(QStringLiteral("next_exp")).toInteger(-1);
        add(tr("Level"), exp >= 0 && next > 0 ? tr("Lv %1 · %2 / %3 exp").arg(now).arg(exp).arg(next) : tr("Lv %1").arg(now));
    }
    if (nav.contains(QStringLiteral("money"))) add(tr("Coins"), QString::number(nav.value(QStringLiteral("money")).toDouble(), 'f', 1));
    const QJsonObject wallet = nav.value(QStringLiteral("wallet")).toObject();
    if (wallet.contains(QStringLiteral("bcoin_balance"))) add(tr("B-coins"), QString::number(wallet.value(QStringLiteral("bcoin_balance")).toDouble(), 'f', 1));
    return standing;
}

void BilibiliAccount::look() {
    const QString sessdata = fields().value(QStringLiteral("SESSDATA"));
    Standing standing;
    standing.signedIn = !sessdata.isEmpty();
    standing.name = standing.signedIn ? Settings::instance().get(Config::BilibiliAccount) : QString();
    standing.sessionEnds = sessionEnd(sessdata);
    setStanding(standing);
}

void BilibiliAccount::adopted() {
    look();
    refresh();
}

bool BilibiliAccount::keepTicket(const QString &ticket, qint64 expiresAt) {
    Fields cookies = fields();
    if (cookies.isEmpty() || ticket.isEmpty()) return false;
    const qint64 stored = cookies.value(QStringLiteral("bili_ticket_expires")).toLongLong();
    if (stored >= expiresAt || stored > QDateTime::currentSecsSinceEpoch() + 86400) return false;
    cookies.insert(QStringLiteral("bili_ticket"), ticket);
    cookies.insert(QStringLiteral("bili_ticket_expires"), QString::number(expiresAt));
    keep(cookies);
    return true;
}

void BilibiliAccount::refresh() {
    if (!signedIn()) return;
    if (m_checking) {
        m_recheck = true;
        return;
    }
    m_checking = true;
    const Fields cookies = fields();
    setBusy(true);

    m_accountFuture = QtConcurrent::run([this, cookies, cookie = cookieHeader(cookies),
                                         ends = sessionEnd(cookies.value(QStringLiteral("SESSDATA"))),
                                         cancel = m_checkCancel]() {
        Client client(cancel, false);
        client.setStrictTls(true);
        const auto response = client.setBypassEnabled(false).get(
            QStringLiteral("https://api.bilibili.com/x/web-interface/nav"),
            {{"Cookie", cookie}, {"Referer", "https://www.bilibili.com/"}});
        if (cancel.isCancelled()) return;
        const QJsonObject data = response.toJsonObject().value("data").toObject();
        const bool answered = response.code == 200 && !data.isEmpty();
        Standing standing = standingFrom(data);
        standing.sessionEnds = ends;
        standing.checkedAt = QDateTime::currentDateTime();
        QMetaObject::invokeMethod(this, [this, standing, answered, cookies]() {
            m_checking = false;
            setBusy(false);
            if (std::exchange(m_recheck, false) || fields() != cookies) {
                QTimer::singleShot(0, this, [this]() { refresh(); });
                return;
            }
            if (!answered) {
                Standing unchanged = this->standing();
                unchanged.checkedAt = standing.checkedAt;
                unchanged.problem = tr("Bilibili did not respond, so the account could not be checked.");
                setStanding(unchanged);
                return;
            }
            if (!standing.signedIn) {
                if (this->standing().problem.isEmpty()) {
                    logWarn() << "Sources" << QStringLiteral("Bilibili:") << "the stored session is no longer valid";
                    Bilibili::tellEnded(cookies.value(QStringLiteral("SESSDATA")));
                }
                Standing unchanged = this->standing();
                unchanged.checkedAt = standing.checkedAt;
                unchanged.problem = tr("Bilibili no longer accepts this session.");
                setStanding(unchanged);
                return;
            }
            Settings::instance().set(Config::BilibiliAccount, standing.name);
            setStanding(standing);
        }, Qt::QueuedConnection);
    });
}

void BilibiliAccount::copyLoginLink() const {
    if (!m_loginUrl.isEmpty()) QGuiApplication::clipboard()->setText(m_loginUrl);
}

void BilibiliAccount::showLogin(const QString &url, const QString &status) {
    setLogin(status, url.isEmpty() ? QString() : url == m_loginUrl ? loginQr() : qrDataUrl(url));
    m_loginUrl = url;
}

void BilibiliAccount::signedInWith(const Fields &cookies) {
    keep(cookies);
    showLogin({}, {});
    look();
    refresh();
    MainWindow::instance().reportDone(tr("Signed in to %1.").arg(label()));
}

void BilibiliAccount::signIn() {
    if (m_loginFuture.isRunning() && !m_loginRun.isCancelled()) return;
    showLogin({}, tr("Starting…"));

    m_loginRun = m_loginCancel;
    m_loginFuture = m_loginRuns.add(QtConcurrent::run([this, cancel = m_loginCancel]() {
        Client client(cancel, false);
        client.setStrictTls(true).setCookieJarEnabled(false);
        const LoginTicket ticket = beginLogin(&client);
        if (cancel.isCancelled()) return;
        if (!ticket.isValid()) {
            QMetaObject::invokeMethod(this, [this]() {
                showLogin({}, {});
                MainWindow::instance().reportError(
                    tr("Could not start the Bilibili sign-in. Check the connection and try again."),
                    "Bilibili");
            }, Qt::QueuedConnection);
            return;
        }

        const QString url = ticket.confirmUrl.toString();
        QMetaObject::invokeMethod(this, [this, url]() {
            showLogin(url, tr("Scan with the Bilibili app"));
            if (loginQr().isEmpty())
                MainWindow::instance().reportError(
                    tr("Could not create the QR code. Copy the link and open it on your phone."), "Bilibili");
        }, Qt::QueuedConnection);

        const QDeadlineTimer deadline(180000);
        LoginPoll result;
        while (!deadline.hasExpired() && !cancel.isCancelled()) {
            client.sleep(1000);
            if (cancel.isCancelled()) return;
            result = pollLogin(&client, ticket);
            if (result.status == LoginStatus::Confirmed || result.status == LoginStatus::Expired) break;
            if (result.status == LoginStatus::Scanned)
                QMetaObject::invokeMethod(this, [this, url]() {
                    showLogin(url, tr("Confirm on your phone"));
                }, Qt::QueuedConnection);
        }
        if (cancel.isCancelled()) return;

        const auto status = result.status;
        const auto cookies = result.cookies;
        QMetaObject::invokeMethod(this, [this, status, cookies]() {
            if (status == LoginStatus::Confirmed && !cookies.isEmpty()) {
                signedInWith(cookies);
                return;
            }
            showLogin({}, {});
            MainWindow::instance().reportError(
                status == LoginStatus::Expired     ? tr("The Bilibili QR code expired. Try again.")
                : status == LoginStatus::Confirmed ? tr("Bilibili confirmed the sign-in but sent no session. Try again.")
                                                   : tr("The Bilibili sign-in was not completed. Try again."),
                "Bilibili");
        }, Qt::QueuedConnection);
    }));
}

void BilibiliAccount::cancelLogin() {
    m_loginCancel.cancel();
    m_loginCancel = CancelToken{};
    showLogin({}, {});
}

void BilibiliAccount::signOut() {
    Account::signOut();
    Settings::instance().set(Config::BilibiliAccount, QString());
}

namespace {

constexpr int kSegmentMs   = 360000;
constexpr int kMaxSegments = 40;
constexpr int kLongestSegments = 240;

using u8 = quint8;

bool readVarint(const u8 *&p, const u8 *end, quint64 &out) {
    quint64 value = 0;
    int shift = 0;
    for (int i = 0; i < 10; ++i) {
        if (p >= end) return false;
        const u8 byte = *p++;
        value |= quint64(byte & 0x7F) << shift;
        if (!(byte & 0x80)) { out = value; return true; }
        shift += 7;
    }
    return false;
}

bool skipField(const u8 *&p, const u8 *end, int wire) {
    quint64 scratch = 0;
    switch (wire) {
    case 0: return readVarint(p, end, scratch);
    case 1: if (end - p < 8) return false; p += 8; return true;
    case 5: if (end - p < 4) return false; p += 4; return true;
    case 2: {
        if (!readVarint(p, end, scratch)) return false;
        if (scratch > quint64(end - p)) return false;
        p += scratch;
        return true;
    }
    default: return false;
    }
}

bool parseElem(const u8 *p, const u8 *end, DanmakuComment &out) {
    while (p < end) {
        quint64 key = 0;
        if (!readVarint(p, end, key)) return false;
        const int field = int(key >> 3);
        const int wire  = int(key & 7);
        quint64 v = 0;

        if (field == 2 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.timeMs = int(qMin<quint64>(v, INT_MAX));
        } else if (field == 3 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.mode = int(v);
        } else if (field == 4 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.fontSize = int(v);
        } else if (field == 5 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.color = quint32(v) & 0xFFFFFFu;
        } else if (field == 7 && wire == 2) {
            if (!readVarint(p, end, v)) return false;
            if (v > quint64(end - p)) return false;
            out.text = QString::fromUtf8(reinterpret_cast<const char *>(p), qsizetype(v));
            p += v;
        } else if (field == 9 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.weight = int(v);
            out.rated = v > 0;
        } else if (field == 11 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.pool = int(v);
        } else if (field == 13 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.attr = int(v);
        } else if (field == 24 && wire == 0) {
            if (!readVarint(p, end, v)) return false;
            out.colorful = v == 60001;
        } else if (!skipField(p, end, wire)) {
            return false;
        }
    }
    return true;
}

QList<DanmakuComment> parseSegment(const QByteArray &data) {
    QList<DanmakuComment> out;
    const u8 *p   = reinterpret_cast<const u8 *>(data.constData());
    const u8 *end = p + data.size();

    while (p < end) {
        quint64 key = 0;
        if (!readVarint(p, end, key)) break;
        const int field = int(key >> 3);
        const int wire  = int(key & 7);

        if (field == 1 && wire == 2) {
            quint64 len = 0;
            if (!readVarint(p, end, len) || len > quint64(end - p)) break;
            DanmakuComment c;
            c.weight = 10;
            if (parseElem(p, p + len, c) && !c.text.isEmpty())
                out.append(std::move(c));
            p += len;
        } else if (!skipField(p, end, wire)) {
            break;
        }
    }
    return out;
}

Client::Response fetchBytes(Client &worker, const QString &url, const QMap<QString, QString> &params,
                            const QMap<QString, QString> &headers, const QString &proxyApi) {
    if (proxyApi.isEmpty()) return worker.getBytes(url, headers, params);
    auto proxied = headers;
    proxied["X-Proxy-Url"] = Client::urlWithParams(url, params);
    return worker.getBytes(proxyApi, proxied);
}

QList<DanmakuComment> fetchLegacyXml(Client *client, qint64 cid,
                                     const QMap<QString, QString> &headers,
                                     const QString &proxyApi) {
    Client worker = *client;
    const auto response = fetchBytes(worker, QStringLiteral("https://api.bilibili.com/x/v1/dm/list.so"),
                                     {{"oid", QString::number(cid)}}, headers, proxyApi);
    if (response.code != 200 || response.bytes.isEmpty()) return {};

    QByteArray xml = Decompress::rawDeflate(response.bytes);
    if (xml.isEmpty()) xml = response.bytes;
    if (!xml.contains("<d ")) return {};

    return DanmakuAss::fromXml(xml);
}

using SegmentResult = Bilibili::DanmakuSegment;

// refusals are JSON on a 200, which protobuf decoding reads as no comments
QString danmakuRefusal(const Client::Response &response) {
    const bool looksJson = response.header("Content-Type").contains(QLatin1String("json"))
                           || response.bytes.trimmed().startsWith('{');
    if (!looksJson) return {};
    const QJsonObject json = QJsonDocument::fromJson(response.bytes).object();
    const int code = json.value("code").toInt();
    if (code == 0) return {};
    const QString message = json.value("message").toString();
    return QStringLiteral("%1%2").arg(code)
        .arg(message.isEmpty() ? QString() : QStringLiteral(": ") + message);
}

SegmentResult fetchSegmentOnce(Client *client, qint64 cid, qint64 aid, int index,
                               const QMap<QString, QString> &headers, const QString &proxyApi) {
    QMap<QString, QString> params{{"type", "1"},
                                  {"oid", QString::number(cid)},
                                  {"segment_index", QString::number(index)}};
    if (aid > 0) params["pid"] = QString::number(aid);

    Client worker = *client;
    const auto response = fetchBytes(
        worker, QStringLiteral("https://api.bilibili.com/x/v2/dm/web/seg.so"), params,
        headers, proxyApi);

    SegmentResult result;
    if (worker.isCancelled()) return result;
    if (response.code <= 0) {
        result.refusal = response.error.isEmpty()
                             ? QStringLiteral("the request did not complete")
                             : response.error;
        return result;
    }
    if (response.code == 304) return result;
    if (response.code != 200) {
        result.refusal = QStringLiteral("HTTP %1").arg(response.code);
        return result;
    }
    if (response.bytes.isEmpty()) return result;
    result.refusal = danmakuRefusal(response);
    if (result.refusal.isEmpty()) result.comments = parseSegment(response.bytes);
    return result;
}

SegmentResult fetchSegment(Client *client, qint64 cid, qint64 aid, int index,
                           const QMap<QString, QString> &headers, const QString &proxyApi) {
    SegmentResult result;
    for (int attempt = 0; attempt < 3; ++attempt) {
        if (attempt > 0) client->sleep(500 << (attempt - 1));
        result = fetchSegmentOnce(client, cid, aid, index, headers, proxyApi);
        if (result.refusal.isEmpty() || client->isCancelled()) break;
    }
    return result;
}

}

namespace {

QList<DanmakuComment> collectSegments(Client *client, qint64 cid, qint64 aid, int durationMs,
                                      const QMap<QString, QString> &headers,
                                      const QString &proxyApi, QString &refusal) {
    QStringList missing;
    const QList<DanmakuComment> all = Bilibili::walkDanmaku(
        client, durationMs,
        [client, cid, aid, headers, proxyApi](int index) {
            return fetchSegment(client, cid, aid, index, headers, proxyApi);
        },
        refusal, missing);
    if (!missing.isEmpty() && !all.isEmpty())
        logWarn() << "Danmaku" << "cid" << cid << "has no comments for" << missing.join(QStringLiteral(", "))
                  << "- the site turned those parts away:" << refusal;
    return all;
}

}

QList<DanmakuComment> Bilibili::walkDanmaku(Client *client, int durationMs,
                                            const std::function<DanmakuSegment(int index)> &fetch,
                                            QString &refusal, QStringList &missing) {
    // a known duration sets the cap; the read-on loop of an unknown one stops at kMaxSegments
    const int known = durationMs > 0 ? (durationMs + kSegmentMs - 1) / kSegmentMs : 0;
    const int cap = qBound(kMaxSegments, known, kLongestSegments);
    const int expected = qBound(1, known > 0 ? known : 4, cap);

    QList<DanmakuComment> all;
    QList<int> refused;
    int index = 1;
    while (index <= cap && !client->isCancelled()) {
        const int batch = index <= expected ? qMin(6, expected - index + 1) : 1;
        QList<QFuture<DanmakuSegment>> futures;
        futures.reserve(batch);
        for (int i = index; i < index + batch; ++i)
            futures << QtConcurrent::run([&fetch, i] { return fetch(i); });

        bool lastWasEmpty = false;
        for (int i = 0; i < futures.size(); ++i) {
            const DanmakuSegment part = futures[i].result();
            lastWasEmpty = part.comments.isEmpty();
            all.append(part.comments);
            if (!part.refusal.isEmpty() && index + i <= expected) refused << index + i;
            if (refusal.isEmpty()) refusal = part.refusal;
        }
        index += batch;
        if (lastWasEmpty && index > expected) break;
    }
    // a part turned away is asked once more; the layout orders comments by time
    for (const int part : std::as_const(refused)) {
        if (client->isCancelled()) break;
        const DanmakuSegment again = fetch(part);
        all.append(again.comments);
        if (again.refusal.isEmpty()) continue;
        const int minute = (part - 1) * kSegmentMs / 60000;
        missing << QStringLiteral("%1-%2 min").arg(minute).arg(minute + kSegmentMs / 60000);
    }
    return all;
}

QList<DanmakuComment> Bilibili::fetchDanmaku(Client *client, qint64 cid, qint64 aid, int durationMs,
                                            const QMap<QString, QString> &headers,
                                            const QString &proxyApi) {
    if (!client || cid <= 0) return {};

    struct Attempt {
        QMap<QString, QString> headers;
        QString proxy;
        const char *what;
    };
    QList<Attempt> attempts{{withWebSession(client, headers), proxyApi, "the stored session"}};
    if (const QMap<QString, QString> plain = anonymousHeaders(client);
        !proxyApi.isEmpty() || plain.value(QStringLiteral("Cookie"))
                                   != attempts.first().headers.value(QStringLiteral("Cookie")))
        attempts.append({plain, QString(), "an anonymous direct request"});

    QString refusal;
    for (qsizetype round = 0; round < attempts.size(); ++round) {
        const Attempt &attempt = attempts.at(round);
        if (client->isCancelled()) return {};
        QString why;
        QList<DanmakuComment> found =
            collectSegments(client, cid, aid, durationMs, attempt.headers, attempt.proxy, why);
        if (!found.isEmpty()) {
            if (round > 0)
                logInfo() << "Danmaku" << "cid" << cid << "answered" << attempt.what << "with"
                          << found.size() << "comments";
            return found;
        }
        if (auto legacy = fetchLegacyXml(client, cid, attempt.headers, attempt.proxy);
            !legacy.isEmpty()) {
            logInfo() << "Danmaku" << "cid" << cid << "answered on the XML endpoint:"
                      << legacy.size() << "comments";
            return legacy;
        }
        if (refusal.isEmpty()) refusal = why;
        if (!why.isEmpty())
            logWarn() << "Danmaku" << "cid" << cid << "was refused on" << attempt.what << "-" << why;
    }

    if (client->isCancelled()) return {};
    // turned away is a failure, which is retried and told, not an episode without comments
    if (!refusal.isEmpty())
        throw std::runtime_error(QStringLiteral("cid %1 returned nothing: %2").arg(cid).arg(refusal).toStdString());
    logInfo() << "Danmaku" << "cid" << cid << "has no comments on either endpoint";
    return {};
}

QList<DanmakuComment> Bilibili::comments(Client *client, const QVariantMap &ids) {
    return fetchDanmaku(client, ids.value(QStringLiteral("cid")).toLongLong(), ids.value(QStringLiteral("aid")).toLongLong(),
                        ids.value(QStringLiteral("durationMs")).toInt(), headers(), proxyApi());
}
