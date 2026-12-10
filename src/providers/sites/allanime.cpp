#include "providers/sites/allanime.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "net/cloudflare.h"
#include <QDateTime>
#include <QFileInfo>
#include <QMap>
#include <QMessageAuthenticationCode>
#include <QMutex>
#include <QSet>
#include <QUrl>
#include <QUrlQuery>
#include <QCryptographicHash>
#include <QRegularExpression>
#include "system/platform.h"
#include "net/html.h"

namespace {
constexpr const char *kSearchHash  = "a24c500a1b765c68ae1d8dd85174931f661c71369c89b92b88b75a725afc471c";
constexpr const char *kShowHash    = "043448386c7a686bc2aabfbb6b80f6074e795d350df48015023b079527b0848a";
constexpr const char *kEpisodeHash = "d405d0edd690624b66baba3068e0edc3ac90f1597d898a1ec8db4e5c43c00fec";

QByteArray b64urlDecode(const QString &s) {
    return QByteArray::fromBase64(s.toLatin1(), QByteArray::Base64UrlEncoding);
}

constexpr const char *kSigningKey = "allanime/signing";
constexpr const char *kBakedSigning = R"({
    "build_id": "194",
    "api_url": "https://api.mkissa.net/api",
    "bootstrap_url": "https://api.mkissa.net/client-crypto/v1/bootstrap",
    "referer": "https://mkissa.to",
    "referer_host": "mkissa.to",
    "key_group": "mkissa",
    "episode_lane": "k7",
    "qd_mask_hex": "bf361698a6d16452c45e4275a207fcf4cca67dd1b1b4ca397cdd5e5375ddf400",
    "epoch_bucket_ms": 315360000000,
    "boot_label": "5QBMvTG:",
    "boot_sig_template": "{lane}/{key_group}/{epoch}/{build_id}/{referer_host}"
})";
constexpr const char *kEpisodeQuery =
    "query($showId:String!,$translationType:VaildTranslationTypeEnumType!,$episodeString:String!)"
    "{episode(showId:$showId translationType:$translationType episodeString:$episodeString)"
    "{sourceUrls show{_id}}}";
constexpr const char *kRequestSeed = "{epoch}:{build_id}:{qh}:{ts}:{lane}";
constexpr const char *kCapturePage = "/anime/ReooPAxPMsHM4KPMY";

constexpr const char *kCaptureHook = R"JS((function(){
var c=window.__aaSigning={signs:[]};var keys=new WeakMap();
function bytes(b){return ArrayBuffer.isView(b)?new Uint8Array(b.buffer,b.byteOffset,b.byteLength):new Uint8Array(b);}
function hex(b){return Array.from(bytes(b),function(x){return x.toString(16).padStart(2,'0');}).join('');}
var S=SubtleCrypto.prototype,importKey=S.importKey,sign=S.sign;
S.importKey=function(format,raw,alg){var p=importKey.apply(this,arguments);
 try{var n=typeof alg==='string'?alg:alg&&alg.name;
  if(format==='raw'&&n==='HMAC'){var h=hex(raw);p.then(function(k){keys.set(k,h);},function(){});}}catch(e){}
 return p;};
S.sign=function(alg,key,data){
 try{c.signs.push({key:keys.get(key)||'',data:new TextDecoder().decode(bytes(data))});}catch(e){}
 return sign.apply(this,arguments);};
function isBoot(u){return String(u).indexOf('/client-crypto/')>=0;}
var fetch0=window.fetch;
window.fetch=function(input,init){var p=fetch0.apply(this,arguments);
 try{var u=typeof input==='string'?input:input instanceof URL?input.href:input.url;
  if(isBoot(u)){var h={};new Headers((init&&init.headers)||(input&&input.headers)||{}).forEach(function(v,k){h[k]=v;});
   c.boot={url:new URL(u,location.href).href,headers:h};
   p.then(function(r){if(r.ok)return r.clone().json().then(function(j){c.answer=j;});}).catch(function(){});}}catch(e){}
 return p;};
var X=XMLHttpRequest.prototype,open=X.open,setHeader=X.setRequestHeader,send=X.send;
X.open=function(m,u){this.__aa={url:String(u),headers:{}};return open.apply(this,arguments);};
X.setRequestHeader=function(k,v){if(this.__aa)this.__aa.headers[String(k).toLowerCase()]=v;return setHeader.apply(this,arguments);};
X.send=function(){var x=this,a=x.__aa;
 try{if(a&&isBoot(a.url)){c.boot={url:new URL(a.url,location.href).href,headers:a.headers};
  x.addEventListener('load',function(){if(x.status===200)try{c.answer=JSON.parse(x.responseText);}catch(e){}});}}catch(e){}
 return send.apply(this,arguments);};
})();)JS";
constexpr const char *kCaptureProbe =
    "(function(){var c=window.__aaSigning;return c&&c.boot&&c.answer?JSON.stringify("
    "{origin:location.origin,boot:c.boot,answer:c.answer,signs:c.signs}):'';})()";

QMutex g_signingMutex;
QJsonObject g_signing;
qint64 g_lastCaptureFailedMs = 0;

QByteArray hmac(const QByteArray &key, const QByteArray &data) {
    return QMessageAuthenticationCode::hash(data, key, QCryptographicHash::Sha256);
}

QString fill(QString pattern, const QMap<QString, QString> &fields) {
    for (auto it = fields.constBegin(); it != fields.constEnd(); ++it)
        pattern.replace(QLatin1Char('{') + it.key() + QLatin1Char('}'), it.value());
    return pattern;
}

QJsonObject signingConfig() {
    QMutexLocker lock(&g_signingMutex);
    return g_signing;
}

void saveSigningConfig(const QJsonObject &config) {
    {
        QMutexLocker lock(&g_signingMutex);
        g_signing = config;
    }
    const QString text = QString::fromUtf8(QJsonDocument(config).toJson(QJsonDocument::Compact));
    QMetaObject::invokeMethod(&Settings::instance(), [text]() {
        Settings::instance().setValue(QLatin1String(kSigningKey), text);
    }, Qt::QueuedConnection);
}

QMap<QString, QString> signingHeaders(const QJsonObject &config, const QString &userAgent) {
    return {{"Origin", config["referer"].toString()},
            {"Referer", config["referer"].toString() + QLatin1Char('/')},
            {"User-Agent", userAgent},
            {"x-build-id", config["build_id"].toString()}};
}

struct Boot {
    qint64 epoch = 0;
    QByteArray key;
    bool refused = false;
    QString error;
};

Boot bootstrap(Client *client, const QJsonObject &config, const QString &userAgent) {
    Boot boot;
    const QByteArray mask = QByteArray::fromHex(config["qd_mask_hex"].toString().toLatin1());
    const qint64 bucket = config["epoch_bucket_ms"].toInteger();
    if (mask.size() != 32 || bucket <= 0) {
        boot.refused = true;
        boot.error = QStringLiteral("the saved signing constants are malformed");
        return boot;
    }
    const QString buildId = config["build_id"].toString();
    const QString lane = config["episode_lane"].toString();
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const qint64 current = now / bucket;
    QList<qint64> epochs;
    if (current > 0 && now - current * bucket < 86400000) epochs << current - 1;
    epochs << current;

    for (const qint64 epoch : std::as_const(epochs)) {
        auto headers = signingHeaders(config, userAgent);
        headers["x-aa-boot"] = AllAnime::bootSignature(config, epoch);
        const auto response = client->get(config["bootstrap_url"].toString(), headers,
                                          {{"buildId", buildId}, {"k", lane}});
        if (response.code != 200) {
            boot.refused = response.code >= 400 && response.code < 500;
            boot.error = response.code > 0 ? QStringLiteral("HTTP %1 %2").arg(response.code)
                                                 .arg(response.body.left(200)).trimmed()
                                           : response.error;
            if (!boot.refused) return boot;
            continue;
        }
        const QJsonObject answer = response.toJsonObject();
        const QByteArray partB = QByteArray::fromBase64(answer["partB"].toString().toLatin1());
        if (partB.size() != 32) {
            boot.refused = true;
            boot.error = QStringLiteral("the bootstrap answer has no 32-byte partB");
            return boot;
        }
        boot.key.resize(32);
        for (int i = 0; i < 32; ++i) boot.key[i] = char(partB[i] ^ mask[i]);
        boot.epoch = answer["epoch"].toInteger();
        return boot;
    }
    return boot;
}

QString signRequest(const QJsonObject &config, const Boot &boot, const QString &queryHash) {
    const QString ts = QString::number(QDateTime::currentMSecsSinceEpoch() / 300000 * 300000);
    const QString epoch = QString::number(boot.epoch);
    const QString buildId = config["build_id"].toString();
    const QString lane = config["episode_lane"].toString();
    const QByteArray claim =
        QStringLiteral(R"({"v":1,"ts":%1,"epoch":%2,"buildId":"%3","qh":"%4","k":"%5"})")
            .arg(ts, epoch, buildId, queryHash, lane).toUtf8();
    const QString seed = fill(QString::fromLatin1(kRequestSeed),
                              {{"epoch", epoch}, {"build_id", buildId}, {"qh", queryHash},
                               {"ts", ts}, {"lane", lane}});
    const QByteArray nonce =
        QCryptographicHash::hash(seed.toUtf8(), QCryptographicHash::Sha256).left(12);
    return QString::fromLatin1((QByteArray(1, '\x01') + nonce
                                + Aes::gcmEncrypt(boot.key, nonce, claim)).toBase64());
}

QJsonObject decryptSources(const QString &payload, const QByteArray &key) {
    const QByteArray raw = QByteArray::fromBase64(payload.toLatin1());
    if (raw.size() <= 1 + 12 + 16) return {};
    const QByteArray counter = raw.mid(1, 12) + QByteArray::fromHex("00000002");
    return QJsonDocument::fromJson(Aes::ctr(key, counter, raw.mid(13, raw.size() - 13 - 16)))
        .object();
}

QJsonObject deriveSigning(const QJsonObject &captured, const QJsonObject &current) {
    const QJsonObject boot = captured["boot"].toObject();
    const QJsonObject headers = boot["headers"].toObject();
    const QJsonObject answer = captured["answer"].toObject();
    const QUrl bootUrl(boot["url"].toString());
    const QUrlQuery query(bootUrl);
    const QString buildId = headers["x-build-id"].toString(query.queryItemValue("buildId"));
    const QString lane = query.queryItemValue("k");
    const QByteArray sent = headers["x-aa-boot"].toString().toLatin1();
    const QString epoch = QString::number(answer["epoch"].toInteger());
    const QUrl origin(captured["origin"].toString());
    QString host = origin.host();
    if (host.startsWith(QLatin1String("www."))) host.remove(0, 4);
    if (buildId.isEmpty() || lane.isEmpty() || sent.isEmpty() || host.isEmpty()) return {};

    const QJsonArray signs = captured["signs"].toArray();
    for (const QJsonValue &innerValue : signs) {
        const QJsonObject inner = innerValue.toObject();
        const QByteArray mask = QByteArray::fromHex(inner["key"].toString().toLatin1());
        if (mask.size() != 32) continue;
        const QString innerData = inner["data"].toString();
        const QByteArray chained = hmac(mask, innerData.toUtf8());
        for (const QJsonValue &outerValue : signs) {
            const QJsonObject outer = outerValue.toObject();
            const QString signature = outer["data"].toString();
            if (QByteArray::fromHex(outer["key"].toString().toLatin1()) != chained
                || hmac(chained, signature.toUtf8()).toHex() != sent)
                continue;
            if (!innerData.endsWith(buildId)) return {};

            const QList<QPair<QString, QString>> known{
                {"build_id", buildId}, {"epoch", epoch}, {"lane", lane}, {"referer_host", host}};
            // separator changed between builds (':', '/', '+')
            static const QRegularExpression token(QStringLiteral("[A-Za-z0-9._-]+"));
            QString sigTemplate;
            QStringList unknown;
            qsizetype last = 0;
            for (auto it = token.globalMatch(signature); it.hasNext();) {
                const auto match = it.next();
                const QString part = match.captured();
                sigTemplate += signature.mid(last, match.capturedStart() - last);
                last = match.capturedEnd();
                auto field = std::find_if(known.begin(), known.end(),
                                          [&](const auto &k) { return k.second == part; });
                if (field != known.end()) {
                    sigTemplate += QLatin1Char('{') + field->first + QLatin1Char('}');
                } else {
                    unknown << part;
                    sigTemplate += QStringLiteral("{key_group}");
                }
            }
            sigTemplate += signature.mid(last);
            for (const auto &field : known)
                if (!sigTemplate.contains(QLatin1Char('{') + field.first + QLatin1Char('}')))
                    return {};
            if (unknown.size() != 1) return {};

            QJsonObject config = current;
            config["build_id"] = buildId;
            config["episode_lane"] = lane;
            config["qd_mask_hex"] = QString::fromLatin1(mask.toHex());
            config["boot_label"] = innerData.chopped(buildId.size());
            config["boot_sig_template"] = sigTemplate;
            config["key_group"] = unknown.first();
            config["referer"] = origin.toString(QUrl::RemovePath);
            config["referer_host"] = host;
            config["api_url"] = bootUrl.toString(QUrl::RemovePath | QUrl::RemoveQuery) + "/api";
            config["bootstrap_url"] = bootUrl.toString(QUrl::RemoveQuery);
            if (const qint64 bucket = answer["epochMs"].toInteger(); bucket > 0)
                config["epoch_bucket_ms"] = bucket;
            return config;
        }
    }
    return {};
}

QJsonObject captureSigning(Client *client, const QJsonObject &current) {
    {
        QMutexLocker lock(&g_signingMutex);
        if (QDateTime::currentMSecsSinceEpoch() - g_lastCaptureFailedMs < 10 * 60 * 1000)
            return {};
    }
    const QUrl page(current["referer"].toString() + QLatin1String(kCapturePage));
    logInfo() << "Sources" << QStringLiteral("AllAnime:") << "reading the current request signing off" << page.toString();
    const QString captured = Cloudflare::captureInBrowser(
        page, QString::fromLatin1(kCaptureHook), QString::fromLatin1(kCaptureProbe),
        client->cancelToken(), 30000, QStringLiteral("AllAnime"));
    const QJsonObject derived =
        deriveSigning(QJsonDocument::fromJson(captured.toUtf8()).object(), current);
    if (derived.isEmpty()) {
        logWarn() << "Sources" << QStringLiteral("AllAnime:") << "could not derive the request signing from" << page.toString()
                  << (captured.isEmpty() ? "(nothing captured)" : captured.left(400));
        if (!client->isCancelled()) {
            QMutexLocker lock(&g_signingMutex);
            g_lastCaptureFailedMs = QDateTime::currentMSecsSinceEpoch();
        }
    }
    return derived;
}

void extractFilemoon(const QJsonObject &json, Source &playItem) {
    const auto keyParts = json["key_parts"].toArray();
    if (keyParts.size() < 2 || !json.contains("payload")) return;

    QByteArray key     = b64urlDecode(keyParts[0].toString()) + b64urlDecode(keyParts[1].toString());
    QByteArray counter = b64urlDecode(json["iv"].toString());
    counter.append(QByteArray::fromHex("00000002"));
    QByteArray payload = b64urlDecode(json["payload"].toString());
    if (key.size() != 32 || counter.size() != 16 || payload.size() <= 16) return;
    payload.chop(16);

    QString text = QString::fromUtf8(Aes::ctr(key, counter, payload));
    if (text.isEmpty()) return;
    text.replace("\\u0026", "&").replace("\\u003D", "=").replace("\\/", "/");

    static const QRegularExpression re(
        R"RX("url":"([^"]+)"[^}]*?"height":(\d+)|"height":(\d+)[^}]*?"url":"([^"]+)")RX");
    auto it = re.globalMatch(text);
    while (it.hasNext()) {
        const auto m = it.next();
        const QString url = !m.captured(1).isEmpty() ? m.captured(1) : m.captured(4);
        const QString h   = !m.captured(2).isEmpty() ? m.captured(2) : m.captured(3);
        if (!url.isEmpty())
            playItem.videos.emplaceBack(url, h.isEmpty() ? QString() : h + "p", h.toInt());
    }
}

void parseOkRu(const QString &page, Source &playItem, const QString &userAgent) {
    const QString opts = Html::parse(page).selectFirst(QStringLiteral("//*[@data-options]")).attr(QStringLiteral("data-options"));
    if (opts.isEmpty()) return;

    const QJsonObject flashvars = QJsonDocument::fromJson(opts.toUtf8())
                                      .object().value("flashvars").toObject();
    const QJsonValue metaVal = flashvars.value("metadata");
    const QJsonObject meta = metaVal.isString()
        ? QJsonDocument::fromJson(metaVal.toString().toUtf8()).object()
        : metaVal.toObject();
    if (meta.isEmpty()) return;

    QString hls = meta.value("hlsManifestUrl").toString();
    if (hls.isEmpty()) hls = meta.value("ondemandHls").toString();
    if (hls.isEmpty()) hls = meta.value("hlsMasterPlaylistUrl").toString();
    if (!hls.isEmpty()) {
        playItem.videos.emplaceBack(hls);
    } else {
        for (const QJsonValue &v : meta.value("videos").toArray()) {
            const QJsonObject o = v.toObject();
            const QString url = o.value("url").toString();
            if (!url.isEmpty()) playItem.videos.emplaceBack(url, o.value("name").toString());
        }
    }
    if (!playItem.videos.isEmpty() && !userAgent.isEmpty())
        playItem.addHeader("user-agent", userAgent);
}

void parseByse(const QJsonObject &resp, Source &playItem, const QString &userAgent) {
    const QJsonObject pb = resp.value("playback").toObject();
    const QJsonArray keyParts = pb.value("key_parts").toArray();
    const int n = keyParts.size();
    if (n == 0) return;

    const int version = pb.value("version").toString().toInt();
    const int i = version, s = 31 - version;
    QByteArray key;
    if (i >= 1 && i <= n && s >= 1 && s <= n) {
        key = b64urlDecode(keyParts[i - 1].toString()) + b64urlDecode(keyParts[s - 1].toString());
    } else {
        for (const QJsonValue &p : keyParts) key += b64urlDecode(p.toString());
    }

    const QByteArray plain = Aes::gcmDecrypt(key, b64urlDecode(pb.value("iv").toString()),
                                                b64urlDecode(pb.value("payload").toString()));
    if (plain.isEmpty()) return;

    const QJsonObject obj = QJsonDocument::fromJson(plain).object();
    for (const QJsonValue &v : obj.value("sources").toArray()) {
        const QJsonObject src = v.toObject();
        const QString url = src.value("url").toString();
        if (!url.isEmpty())
            playItem.videos.emplaceBack(url, src.value("label").toString(), src.value("height").toInt());
    }
    for (const QJsonValue &v : obj.value("tracks").toArray()) {
        const QJsonObject tr = v.toObject();
        const QString url = tr.value("url").toString();
        if (!url.isEmpty()) playItem.subtitles.emplaceBack(url, tr.value("title").toString());
    }
    if (!playItem.videos.isEmpty() && !userAgent.isEmpty())
        playItem.addHeader("user-agent", userAgent);
}
}

QJsonObject AllAnime::bakedSigning() {
    return QJsonDocument::fromJson(kBakedSigning).object();
}

QString AllAnime::bootSignature(const QJsonObject &config, qint64 epoch) {
    const QString buildId = config["build_id"].toString();
    const QByteArray mask = QByteArray::fromHex(config["qd_mask_hex"].toString().toLatin1());
    const QByteArray inner = hmac(mask, (config["boot_label"].toString() + buildId).toUtf8());
    const QString signature = fill(config["boot_sig_template"].toString(),
                                   {{"key_group", config["key_group"].toString()},
                                    {"lane", config["episode_lane"].toString()},
                                    {"epoch", QString::number(epoch)},
                                    {"referer_host", config["referer_host"].toString()},
                                    {"build_id", buildId}});
    return QString::fromLatin1(hmac(inner, signature.toUtf8()).toHex());
}

AllAnime::AllAnime(QObject *parent) : Provider(parent) {
    setPreferredServer("Luf-mp4");
    const QJsonObject baked = bakedSigning();
    const QJsonObject saved = QJsonDocument::fromJson(
        Settings::instance().value(QLatin1String(kSigningKey)).toString().toUtf8()).object();
    QMutexLocker lock(&g_signingMutex);
    g_signing = saved["build_id"].toString().toInt() > baked["build_id"].toString().toInt()
                    ? saved : baked;
}

QList<ShowData> AllAnime::search(Client *client, const QString &query, int page, int typeIndex) {
    return browse(client, {query, typeIndex}, page);
}

QVariantList AllAnime::sorts(int ) const {
    return {option(QStringLiteral("latest"), tr("Latest")), option(QStringLiteral("popular"), tr("Popular")),
            option(QStringLiteral("rated"), tr("Top rated"), {{"figure", "score"}})};
}

QVariantList AllAnime::filterGroups(Client * , int ) {
    static const QStringList kGenres = {
        "Action", "Adventure", "Cars", "Comedy", "Dementia", "Demons", "Drama", "Ecchi", "Fantasy",
        "Game", "Harem", "Historical", "Horror", "Isekai", "Josei", "Kids", "Magic", "Martial Arts",
        "Mecha", "Military", "Music", "Mystery", "Parody", "Police", "Psychological", "Romance",
        "Samurai", "School", "Sci-Fi", "Seinen", "Shoujo", "Shoujo Ai", "Shounen", "Shounen Ai",
        "Slice of Life", "Space", "Sports", "Super Power", "Supernatural", "Thriller", "Vampire",
        "Yaoi", "Yuri"};
    QVariantList genres;
    for (const QString &genre : kGenres) genres.append(option(genre, genre));
    return {group(QStringLiteral("genre"), tr("Genre"), genres),
            group(QStringLiteral("type"), tr("Type"),
                  {option(QStringLiteral("TV"), QStringLiteral("TV")), option(QStringLiteral("Movie"), QStringLiteral("Movie")),
                   option(QStringLiteral("OVA"), QStringLiteral("OVA")), option(QStringLiteral("ONA"), QStringLiteral("ONA")),
                   option(QStringLiteral("Special"), QStringLiteral("Special"))}),
            seasonGroup({QStringLiteral("Winter"), QStringLiteral("Spring"), QStringLiteral("Summer"), QStringLiteral("Fall")}),
            group(QStringLiteral("year"), tr("Year"), yearOptions(QDate::currentDate().year() + 1, 1970)),
            group(QStringLiteral("country"), tr("Country"), countryOptions({"JP", "CN", "KR"}))};
}

QList<ShowData> AllAnime::browse(Client *client, const BrowseRequest &request, int page) {
    static const QHash<QString, QString> orders{{QStringLiteral("popular"), QStringLiteral("Popular")},
                                                {QStringLiteral("rated"), QStringLiteral("Top")}};
    QJsonObject search{{"allowAdult", false}, {"allowUnknown", false}};
    if (!request.query.trimmed().isEmpty()) search["query"] = request.query;
    else search["sortBy"] = orders.value(request.sort, QStringLiteral("Latest_Update"));
    if (const QString genre = request.filter("genre"); !genre.isEmpty()) search["genres"] = QJsonArray{genre};
    if (const QString type = request.filter("type"); !type.isEmpty()) search["types"] = QJsonArray{type};
    if (const QString season = request.filter("season"); !season.isEmpty()) search["season"] = season;
    if (const int year = request.filter("year").toInt(); year > 0) search["year"] = year;
    const QString country = request.filter("country");
    const QJsonObject variables{{"search", search}, {"limit", 26}, {"page", page}, {"translationType", "sub"},
                                {"countryOrigin", country.isEmpty() ? QStringLiteral("ALL") : country}};
    const QString encoded = QString::fromLatin1(
        QUrl::toPercentEncoding(QString::fromUtf8(QJsonDocument(variables).toJson(QJsonDocument::Compact))));
    auto data = client->get(apiUrl(encoded, kSearchHash), m_headers).toJsonObject()["data"].toObject();
    return parseJsonArray(data["shows"].toObject()["edges"].toArray());
}

QList<ShowData> AllAnime::parseJsonArray(const QJsonArray &shows) {
    QList<ShowData> results;
    results.reserve(shows.size());

    for (const QJsonValue &val : shows) {
        const QJsonObject item = val.toObject();
        const QString title = item["name"].toString();
        const QString link = item["_id"].toString();
        if (title.isEmpty() || link.isEmpty()) continue;

        ShowData &show = results.emplaceBack(title, link, coverImage(item), this, "", ShowData::Anime);
        // MyAnimeList's score
        if (const double score = item["score"].toDouble(); score > 0) show.score = QString::number(score);
    }
    return results;
}

int AllAnime::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    QString variables = QString("{%22_id%22:%22%1%22}").arg(show.link);
    auto json = client->get(apiUrl(variables, kShowHash), m_headers)
                    .toJsonObject()["data"].toObject()["show"].toObject();
    if (json.isEmpty()) return 0;

    QJsonArray subEps = json["availableEpisodesDetail"].toObject()["sub"].toArray();
    QJsonArray dubEps = json["availableEpisodesDetail"].toObject()["dub"].toArray();

    QSet<float> unique;
    unique.reserve(subEps.size() + dubEps.size());
    for (const QJsonValue &v : std::as_const(subEps)) unique.insert(v.toString().toFloat());
    for (const QJsonValue &v : std::as_const(dubEps)) unique.insert(v.toString().toFloat());
    const int episodeCount = unique.size();
    if (parts.testFlag(CountOnly)) return episodeCount;

    if (parts.testFlag(Episodes)) {
        QMap<float, QPair<QString, QString>> episodeMap;

        for (const QJsonValue &v : std::as_const(subEps)) {
            QString ep = v.toString();
            float num = ep.toFloat();
            episodeMap[num].first = QString(R"({"showId":"%1","translationType":"sub","episodeString":"%2"})").arg(show.link, ep);
        }
        for (const QJsonValue &v : std::as_const(dubEps)) {
            QString ep = v.toString();
            float num = ep.toFloat();
            episodeMap[num].second = QString(R"({"showId":"%1","translationType":"dub","episodeString":"%2"})").arg(show.link, ep);
        }

        for (auto it = episodeMap.constBegin(); it != episodeMap.constEnd(); ++it) {
            const auto &[sub, dub] = it.value();
            QString vars;
            if (!sub.isEmpty()) vars = sub;
            if (!dub.isEmpty()) {
                if (!vars.isEmpty()) vars += ";";
                vars += dub;
            }
            show.addEpisode(0, it.key(), vars, "");
        }
    }

    if (!parts.testFlag(Details)) return episodeCount;

    show.description = json["description"].toString();
    show.status = json["status"].toString();
    show.views = json["pageStatus"].toObject()["views"].toString();
    show.coverUrl = coverImage(json);

    QJsonValue malScore = json["score"];
    QJsonValue aniScore = json["averageScore"];
    QStringList scores;
    if (!malScore.isUndefined() && !malScore.isNull())
        scores << QString::number(malScore.toDouble(), 'f', 1) + " (MAL)";
    if (!aniScore.isUndefined() && !aniScore.isNull())
        scores << QString::number(aniScore.toInt()) + " (Anilist)";
    show.score = scores.join("; ");

    for (const QJsonValue &g : json["genres"].toArray())
        show.genres.push_back(g.toString());

    QJsonObject aired = json["airedStart"].toObject();
    int day   = aired["date"].toInt(-1);
    int month = aired["month"].toInt(-1) + 1;
    int year  = aired["year"].toInt(-1);
    QDate airedDate(year, month, day);
    if (airedDate.isValid()) show.releaseDate = airedDate.toString(Qt::ISODate);
    // a weekly slot only while it airs: a movie or a finished series has none
    const bool weekly = airedDate.isValid() && show.ended() != 1;
    if (weekly) show.updateTime = airedDate.toString("'Every' dddd");
    if (weekly && aired.contains("hour")) {
        int hour = aired["hour"].toInt();
        int minute = aired["minute"].toInt(0);
        show.updateTime += QString(" at %1:%2")
                               .arg(hour, 2, 10, QLatin1Char('0'))
                               .arg(minute, 2, 10, QLatin1Char('0'));
    }

    // characters, not their actors: the site names actors only by AniList id
    for (const QJsonValue &value : json["characters"].toArray()) {
        const QJsonObject character = value.toObject();
        const QString name = character["name"].toObject()["full"].toString();
        if (!name.isEmpty())
            show.cast.append({name, character["role"].toString(), character["image"].toObject()["medium"].toString()});
    }
    QStringList names;
    for (const char *key : {"englishName", "nativeName"}) names << json[QLatin1String(key)].toString();
    for (const QJsonValue &name : json["altNames"].toArray()) names << name.toString();
    names.removeAll(QString());
    names.removeDuplicates();
    show.addFact("names", names.join(QStringLiteral(", ")));
    show.addFact("type", json["type"].toString());
    const QJsonObject season = json["season"].toObject();
    if (season["year"].toInt() > 0)
        show.addFact("season", QStringLiteral("%1 %2").arg(season["quarter"].toString()).arg(season["year"].toInt()));
    for (const QVariant &country : countryOptions({json["countryOfOrigin"].toString()}))
        show.addFact("region", country.toMap().value("label").toString());
    QStringList studios;
    for (const QJsonValue &studio : json["studios"].toArray()) studios << studio.toString();
    show.addFact("studio", studios.join(QStringLiteral(", ")));
    if (const qint64 length = json["episodeDuration"].toVariant().toLongLong(); length >= 60000)
        show.addFact("length", tr("%1 min").arg(length / 60000));
    show.addFact("rating", json["rating"].toString());
    const QJsonObject status = json["pageStatus"].toObject();
    static const std::pair<const char *, const char *> tallies[] = {
        {"likes", "likesCount"}, {"dislikes", "dislikesCount"}, {"comments", "commentCount"},
        {"reviews", "reviewCount"}, {"ratings", "userScoreCount"}};
    for (const auto &[key, field] : tallies) show.addCount(key, status[QLatin1String(field)].toVariant().toLongLong());

    return episodeCount;
}

QList<VideoServer> AllAnime::loadServers(Client *client, const PlaylistItem *episode) const {
    const QString userAgent = m_headers["User-Agent"];
    QJsonObject config = signingConfig();
    Boot boot = bootstrap(client, config, userAgent);
    if (boot.key.isEmpty() && boot.refused && !client->isCancelled()) {
        logInfo() << "Sources" << name() + QLatin1Char(':') << "the episode signing was refused:" << boot.error;
        if (const QJsonObject fresh = captureSigning(client, config); !fresh.isEmpty()) {
            config = fresh;
            saveSigningConfig(config);
            boot = bootstrap(client, config, userAgent);
        }
    }
    if (client->isCancelled()) return {};
    if (boot.key.isEmpty())
        throw AppException(boot.refused
                               ? tr("AllAnime changed how it signs episode requests, and the app could not read the "
                                    "new scheme from %1 (%2). Try another provider.").arg(config["referer"].toString(), boot.error)
                               : tr("AllAnime could not be reached: %1").arg(boot.error),
                           name());

    const QString queryHash = QString::fromLatin1(
        QCryptographicHash::hash(kEpisodeQuery, QCryptographicHash::Sha256).toHex());
    auto headers = signingHeaders(config, userAgent);
    headers["Content-Type"] = "application/json";

    QList<VideoServer> servers;
    for (const QString &vars : episode->link.split(";")) {
        const QJsonObject request{
            {"query", kEpisodeQuery},
            {"variables", QJsonDocument::fromJson(vars.toUtf8()).object()},
            {"extensions", QJsonObject{{"persistedQuery", QJsonObject{{"version", 1},
                                                                      {"sha256Hash", queryHash}}},
                                       {"k", config["episode_lane"]},
                                       {"aaReq", signRequest(config, boot, queryHash)}}}};
        const QJsonObject json =
            client->post(config["api_url"].toString(),
                         QJsonDocument(request).toJson(QJsonDocument::Compact), headers)
                .toJsonObject();
        QJsonObject data = json["data"].toObject();
        if (data.contains("tobeparsed"))
            data = decryptSources(data["tobeparsed"].toString(), boot.key);
        const QString refusal = json["errors"].toArray().at(0).toObject()["message"].toString();
        if (!refusal.isEmpty() && data["episode"].toObject().isEmpty()) {
            if (refusal == QLatin1String("NEED_CAPTCHA"))
                throw AppException(tr("AllAnime asks for a captcha after a burst of requests from this network. Try "
                                      "again later or use another provider."),
                                   name());
            throw AppException(refusal.startsWith(QLatin1String("AA_CRYPTO"))
                                   ? tr("AllAnime refused the signed episode request (%1). The app cannot follow its "
                                        "new signing scheme.").arg(refusal)
                                   : tr("AllAnime refused the episode request: %1")
                                         .arg(refusal),
                               name());
        }

        auto sourceUrls = data["episode"].toObject()["sourceUrls"].toArray();
        if (sourceUrls.isEmpty())
            logWarn() << "Sources" << name() + QLatin1Char(':') << "no sources for" << vars << "in"
                      << QJsonDocument(json).toJson(QJsonDocument::Compact).left(300);
        const bool isSub = !vars.contains(QLatin1String(R"("translationType":"dub")"));
        QString suffix = isSub ? " Sub" : " Dub";
        const auto audio = isSub ? VideoServer::Sub : VideoServer::Dub;
        for (const QJsonValue &val : std::as_const(sourceUrls)) {
            QJsonObject src = val.toObject();
            servers.emplaceBack(src["sourceName"].toString() + suffix, src["sourceUrl"].toString(), audio);
        }
    }

    std::sort(servers.begin(), servers.end(),
              [](const VideoServer &a, const VideoServer &b) {
                  if (a.translation != b.translation) return a.translation < b.translation;
                  return a.name < b.name;
              });
    return servers;
}

Source AllAnime::extractSource(Client *client, VideoServer server) {
    Source playItem;
    auto decryptedLink = decryptSource(server.link);

    if (server.name.startsWith("Mp4")) {
        auto response = client->get(decryptedLink, m_headers).body;
        static QRegularExpression regex(R"(src: "([^"]+))");
        auto match = regex.match(response);
        if (match.hasMatch()) {
            playItem.videos.emplaceBack(match.captured(1));
            playItem.addHeader("referer", "https://mp4upload.com/");
            playItem.addHeader("user-agent", m_headers["User-Agent"]);
        }
    }
    else if (server.name.startsWith("Fm-Hls")) {
        const QUrl embedUrl(decryptedLink);
        const QString code = embedUrl.path().section('/', -1, -1, QString::SectionSkipEmpty);
        if (!code.isEmpty()) {
            const QString api = QString("%1://%2/api/videos/%3/")
                                    .arg(embedUrl.scheme(), embedUrl.host(), code);
            const QJsonObject resp = client->get(api, m_headers).toJsonObject();
            if (resp.contains("playback")) {
                parseByse(resp, playItem, m_headers["User-Agent"]);
                if (!playItem.videos.isEmpty())
                    playItem.addHeader("referer", QString("%1://%2/").arg(embedUrl.scheme(), embedUrl.host()));
                return playItem;
            }
        }
        const QString body = client->get(decryptedLink).body;
        int p = body.indexOf("iframe src=\"");
        if (p < 0) return playItem;
        const QString iframeSrc = body.mid(p + 12).section('"', 0, 0);
        if (!iframeSrc.startsWith("http")) return playItem;
        const QString unpacked = Js::unpack(client->get(iframeSrc).body);
        static const QRegularExpression re(R"(:\[\{file:"([^"]+)\")");
        auto m = re.match(unpacked);
        if (m.hasMatch()) playItem.videos.emplaceBack(m.captured(1));
    }
    else if (server.name.startsWith("Sw")) {
        const QString html = client->get(decryptedLink, m_headers).body;
        QString hay = Js::unpack(html);
        if (hay.isEmpty()) hay = html;
        static const QRegularExpression re(QStringLiteral("file:\"(https?://[^\"]+\\.m3u8[^\"]*)\""));
        auto m = re.match(hay);
        if (m.hasMatch()) {
            playItem.videos.emplaceBack(m.captured(1));
            const QUrl u(decryptedLink);
            playItem.addHeader("referer", QString("%1://%2/").arg(u.scheme(), u.host()));
            playItem.addHeader("user-agent", m_headers["User-Agent"]);
        }
    }
    else if (server.name.startsWith("Sl")) {
        const QUrl u(decryptedLink);
        const QString id = u.path().section('/', -1, -1, QString::SectionSkipEmpty);
        if (!id.isEmpty()) {
            QMap<QString, QString> headers = m_headers;
            headers["Content-Type"] = "application/json";
            headers["Referer"] = decryptedLink;
            const QByteArray body = QByteArray("{\"id\":\"") + id.toUtf8() + "\"}";
            const QString api = QString("%1://%2/api/video/stream/get").arg(u.scheme(), u.host());
            const QJsonObject result = client->post(api, body, headers).toJsonObject()
                                           .value("result").toObject();
            for (auto it = result.constBegin(); it != result.constEnd(); ++it) {
                const QString file = it.value().toObject().value("file").toString();
                if (!file.isEmpty()) { playItem.videos.emplaceBack(file, it.key()); break; }
            }
            if (!playItem.videos.isEmpty())
                playItem.addHeader("user-agent", m_headers["User-Agent"]);
        }
    }
    else if (server.name.startsWith("Yt") && decryptedLink.startsWith("http")) {
        playItem.videos.emplaceBack(decryptedLink);
        playItem.addHeader("referer", "https://allanime.day/");
        playItem.addHeader("user-agent", m_headers["User-Agent"]);
    }
    else if (server.name.startsWith("Ok")) {
        parseOkRu(client->get(decryptedLink, m_headers).body, playItem, m_headers["User-Agent"]);
    }
    else if (server.name.startsWith("Vn")) {
        const QUrl embedUrl(decryptedLink);
        const QString code = embedUrl.path().section('/', -1, -1, QString::SectionSkipEmpty);
        if (!code.isEmpty()) {
            const QString dl = QString("%1://%2/dl").arg(embedUrl.scheme(), embedUrl.host());
            const QMap<QString, QString> form{
                {"op", "embed"}, {"file_code", code}, {"auto", "1"}, {"referer", kEndPoint}};
            QMap<QString, QString> headers = m_headers;
            headers["Referer"] = decryptedLink;
            const QString page = client->post(dl, form, headers).body;

            static const QRegularExpression srcRe(R"RX(file:"([^"]+)"(?:,label:"([^"]*)")?)RX");
            static const QRegularExpression hRe(QStringLiteral("x(\\d+)"));
            auto it = srcRe.globalMatch(page);
            while (it.hasNext()) {
                const auto m = it.next();
                const QString url = m.captured(1);
                if (!url.startsWith("http") || (!url.contains(".mp4") && !url.contains(".m3u8")))
                    continue;
                const QString label = m.captured(2);
                const auto hm = hRe.match(label);
                playItem.videos.emplaceBack(url, label, hm.hasMatch() ? hm.captured(1).toInt() : 0);
            }
            if (!playItem.videos.isEmpty()) {
                playItem.addHeader("user-agent", m_headers["User-Agent"]);
                playItem.addHeader("referer", QString("%1://%2/").arg(embedUrl.scheme(), embedUrl.host()));
            }
        }
    }
    else if (server.name.startsWith("Fm-mp4")) {
        QString path = decryptedLink;
        if (path.contains("/clock") && !path.contains("/clock.json"))
            path.replace("/clock", "/clock.json");
        QString url = path.startsWith("http") ? path : QString(kEndPoint) + path;
        extractFilemoon(client->get(url, m_headers).toJsonObject(), playItem);
    }
    else if (decryptedLink.startsWith("/apivtwo")) {
        auto url = QString(kEndPoint) + decryptedLink.insert(14, ".json");
        auto response = client->get(url, m_headers).toJsonObject();
        auto links = response["links"].toArray();

        for (const QJsonValue &linkVal : std::as_const(links)) {
            QJsonObject link = linkVal.toObject();

            if (link.contains("dash")) {
                auto rawUrls = link["rawUrls"].toObject();
                for (const QJsonValue &v : rawUrls["vids"].toArray()) {
                    QJsonObject vid = v.toObject();
                    int h = vid["height"].toInt();
                    int bw = vid["bandwidth"].toInt();
                    QString label = QString("%1p %2").arg(h).arg(Track::formatBitrate(bw));
                    playItem.videos.emplaceBack(vid["url"].toString(), label, h, bw);
                }
                for (const QJsonValue &a : rawUrls["audios"].toArray()) {
                    QJsonObject aud = a.toObject();
                    int bw = aud["bandwidth"].toInt();
                    playItem.audios.emplaceBack(aud["url"].toString(), Track::formatBitrate(bw), "", bw);
                }
            } else {
                playItem.videos.emplaceBack(link["link"].toString());
            }

            if (!link.contains("subtitles")) continue;
            for (const QJsonValue &s : link["subtitles"].toArray()) {
                QJsonObject sub = s.toObject();
                QString subUrl = sub["src"].toString();
                QString label = sub["label"].toString();

                if (subUrl.startsWith("https://allanime.pro/apiak/sk.json")) {
                    auto subResp = client->get(subUrl);
                    if (subResp.body.startsWith("{\"font")) {
                        const QString path = convertJsonSubToSrt(subResp.toJsonObject(), subUrl);
                        if (path.isEmpty()) continue;
                        playItem.subtitles.emplaceBack(QUrl::fromLocalFile(path), label);
                        continue;
                    }
                }
                playItem.subtitles.emplaceBack(subUrl, label);
            }
        }

        auto hls = response["hls"].toObject();
        if (hls.contains("url"))
            playItem.videos.emplaceBack(hls["url"].toString());
    }
    return playItem;
}

QString AllAnime::coverImage(const QJsonObject &json) const {
    QString url = json["thumbnail"].toString();
    if (url.isEmpty()) return {};
    if (!url.startsWith("https"))
        url = "https://wp.youtube-anime.com/aln.youtube-anime.com/" + url;
    return url + (url.contains(QLatin1Char('?')) ? "&w=250" : "?w=250");
}

QString AllAnime::decryptSource(const QString &input) const {
    if (!input.startsWith('-')) return input;

    QString hexString = input.section('-', -1);
    QString result;
    result.reserve(hexString.length() / 2);
    for (int i = 0; i + 1 < hexString.length(); i += 2) {
        bool ok;
        int byte = hexString.mid(i, 2).toInt(&ok, 16);
        if (ok) result += QChar(byte ^ 56);
    }
    return result;
}

QString AllAnime::convertJsonSubToSrt(const QJsonObject &json, const QString &sourceUrl) const {
    const QString filePath = Settings::tempDir() + "/allanime-"
        + QString::fromLatin1(QCryptographicHash::hash(sourceUrl.toUtf8(), QCryptographicHash::Md5).toHex().left(16)) + ".srt";

    QFile outputFile(filePath);
    if (!outputFile.open(QIODevice::WriteOnly | QIODevice::Text)) {
        logWarn() << "Sources" << name() + QLatin1Char(':') << "Failed to write subtitle file:" << filePath;
        return {};
    }

    QTextStream out(&outputFile);
    int index = 1;
    for (const QJsonValue &val : json["body"].toArray()) {
        QJsonObject line = val.toObject();
        double from = line["from"].toDouble();
        double to = line["to"].toDouble();
        QString content = line["content"].toString();

        out << index++ << "\n"
            << msToSrtTime(from) << " --> " << msToSrtTime(to) << "\n"
            << content << "\n\n";
    }
    outputFile.close();
    return QFileInfo(outputFile).absoluteFilePath();
}