#include "providers/sites/iyf.h"
#include <QCryptographicHash>
#include <QCoreApplication>
#include <QDate>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMap>
#include <QMutex>
#include <QPointer>
#include <QRegularExpression>
#include <QSet>
#include <QTimeZone>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QWebEnginePage>
#include <QWebEngineProfile>
#include <QWebEngineProfileBuilder>
#include <QWebEngineSettings>
#include <QWebEngineUrlRequestInfo>
#include <QWebEngineUrlRequestInterceptor>
#include <QWebEngineView>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <memory>
#include <optional>
#include "app/mainwindow.h"
#include "app/async.h"
#include "media/player/danmaku.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"

namespace {
QMutex g_keysMutex;
QMap<QString, IyfApi::Keys> g_keys;
QMap<QString, int> g_keysGeneration;

QString text(const QJsonValue &value) {
    if (value.isString()) return value.toString();
    if (!value.isDouble()) return {};
    const double number = value.toDouble();
    return number == std::floor(number) && std::abs(number) < 1e15 ? QString::number(number, 'f', 0) : QString::number(number, 'g', 15);
}

qint64 whole(const QJsonValue &value, qint64 fallback = -1) {
    bool ok = false;
    const double number = text(value).toDouble(&ok);
    return ok ? qint64(number) : fallback;
}

QDate dayOf(const QJsonValue &value) {
    const QString raw = text(value).trimmed();
    if (raw.isEmpty()) return {};
    bool numeric = false;
    const double number = raw.toDouble(&numeric);
    if (numeric && number > 1e8) return QDateTime::fromSecsSinceEpoch(qint64(number > 1e11 ? number / 1000 : number)).date();
    QDate date = QDate::fromString(raw.left(10), Qt::ISODate);
    if (!date.isValid()) date = QDate::fromString(raw.left(10).replace(QLatin1Char('/'), QLatin1Char('-')), Qt::ISODate);
    return date;
}

QString tierOf(const QString &image) {
    const QString name = image.toLower();
    if (name.contains(QLatin1String("royal-vvvip"))) return QStringLiteral("至尊VIP");
    if (name.contains(QLatin1String("g-vip"))) return QStringLiteral("黄金VIP");
    if (name.contains(QLatin1String("cpvip")) || name.contains(QLatin1String("editor"))) return QStringLiteral("情侣VIP");
    if (name.contains(QLatin1String("et-vip"))) return QStringLiteral("企业会员");
    if (name.contains(QLatin1String("royal-admin"))) return QStringLiteral("站长");
    if (name.contains(QLatin1String("normal-vip"))) return QStringLiteral("普通会员");
    return image.isEmpty() ? QString() : QStringLiteral("VIP");
}

QString shapeOf(const QJsonObject &object) {
    QStringList parts;
    for (auto it = object.constBegin(); it != object.constEnd(); ++it) {
        const char *kind = it->isString() ? "text" : it->isDouble() ? "number" : it->isBool() ? "bool" : it->isArray() ? "list"
                           : it->isObject() ? "object" : "null";
        parts << it.key() + QLatin1Char(':') + QLatin1String(kind);
    }
    return parts.join(QStringLiteral(", "));
}

std::atomic_bool g_toldInfoShape{false}, g_toldPermissionShape{false};

QString encoded(const QString &value) { return QString::fromLatin1(QUrl::toPercentEncoding(value)); }
}

IyfApi::IyfApi() : IyfApi(Hosts{}) {}
IyfApi::IyfApi(Hosts hosts) : m_hosts(std::move(hosts)) {}

QString IyfApi::Session::query() const {
    if (isEmpty()) return QStringLiteral("uid=&expire=&gid=1&sign=&token=");
    return QStringLiteral("uid=%1&expire=%2&gid=%3&sign=%4&token=%5")
        .arg(uid, expire, gid.isEmpty() ? QStringLiteral("1") : gid, sign, token);
}

QString IyfApi::sign(const QString &input, const Keys &keys) {
    return QString::fromLatin1(QCryptographicHash::hash((keys.pub + "&" + input.toLower() + "&" + keys.priv).toUtf8(),
                                                        QCryptographicHash::Md5).toHex());
}

IyfApi::Keys IyfApi::keys(Client *client) const {
    int generation;
    {
        QMutexLocker locker(&g_keysMutex);
        if (const Keys known = g_keys.value(m_hosts.home); !known.isEmpty()) return known;
        generation = g_keysGeneration.value(m_hosts.home);
    }
    // fetched without a lock, as two racing threads read the same keys
    static const QRegularExpression pattern(R"("publicKey":"([^"]+)\","privateKey\":\[\"([^"]+)\")");
    const auto page = client->get(m_hosts.home);
    if (!page.error.isEmpty()) throw AppException(page.error, QStringLiteral("爱壹帆"));
    const auto match = pattern.match(page.body);
    if (!match.hasMatch() || match.lastCapturedIndex() != 2)
        throw AppException(tr("Could not read the iyf signing keys."),
                           QStringLiteral("爱壹帆"));
    const Keys fetched{match.captured(1), match.captured(2)};
    QMutexLocker locker(&g_keysMutex);
    if (g_keysGeneration.value(m_hosts.home) == generation) g_keys[m_hosts.home] = fetched;
    return fetched;
}

void IyfApi::forgetKeys() const {
    QMutexLocker locker(&g_keysMutex);
    g_keys.remove(m_hosts.home);
    ++g_keysGeneration[m_hosts.home];
}

IyfApi::Reply IyfApi::reply(const Client::Response &response) {
    const QJsonObject data = response.toJsonObject().value(QStringLiteral("data")).toObject();
    Reply reply;
    reply.heard = response.code > 0;
    if (data.isEmpty()) return reply;
    reply.code = data.value(QStringLiteral("code")).toInt(-1);
    reply.message = data.value(QStringLiteral("msg")).toString();
    reply.info = data.value(QStringLiteral("info")).toArray();
    return reply;
}

IyfApi::Reply IyfApi::call(Client *client, const std::function<Client::Response(const Keys &)> &send) const {
    Reply last;
    for (int attempt = 0; attempt < 2; ++attempt) {
        last = reply(send(keys(client)));
        if (!last.signatureRefused()) break;
        forgetKeys();
    }
    // a refusal comes as HTTP 200, so only its message tells it from an empty answer
    if (!last.ok() && !last.message.isEmpty()) client->setLastError(last.message);
    return last;
}

IyfApi::Reply IyfApi::get(Client *client, const QString &path, const QString &query, const QString &sent) const {
    return call(client, [&](const Keys &keys) {
        return client->get(m_hosts.api + path + QLatin1Char('?') + (sent.isEmpty() ? query : sent) + QStringLiteral("&vv=")
                           + sign(query, keys) + QStringLiteral("&pub=") + keys.pub);
    });
}

std::optional<IyfApi::SignIn> IyfApi::signIn(Client *client, const QString &token) const {
    const Reply answer = get(client, QStringLiteral("/api/user/validate"), QStringLiteral("cinema=1&token=%1&autologin=1").arg(token),
                             QStringLiteral("cinema=1&token=%1&autologin=1").arg(encoded(token)));
    const QJsonObject info = answer.info.at(0).toObject();
    const QJsonObject fresh = info.value(QStringLiteral("userToken")).toObject();
    SignIn signedIn;
    signedIn.session = {text(fresh.value(QStringLiteral("uid"))), text(fresh.value(QStringLiteral("expire"))),
                        text(fresh.value(QStringLiteral("gid"))), text(fresh.value(QStringLiteral("sign"))),
                        text(fresh.value(QStringLiteral("token")))};
    if (!answer.ok() || signedIn.session.isEmpty()) return std::nullopt;
    signedIn.autoLoginKey = text(info.value(QStringLiteral("autoLoginKey")));
    signedIn.userName = info.value(QStringLiteral("userName")).toString();
    signedIn.nickName = info.value(QStringLiteral("nickName")).toString();
    return signedIn;
}

std::optional<QString> IyfApi::tokenFor(Client *client, const QString &autoLoginKey) const {
    const Reply answer = get(client, QStringLiteral("/api/user/UserAutoLogin"), QStringLiteral("cinema=1&autologin=%1").arg(autoLoginKey),
                             QStringLiteral("cinema=1&autologin=%1").arg(encoded(autoLoginKey)));
    if (!answer.ok()) return std::nullopt;
    const QJsonValue first = answer.info.at(0);
    const QString token = first.isString() ? first.toString() : text(first.toObject().value(QStringLiteral("token")));
    return token.isEmpty() ? std::nullopt : std::optional(token);
}

IyfApi::Profile IyfApi::profile(Client *client, const Session &session) const {
    const Reply answer = get(client, QStringLiteral("/v3/user/getuserinfo"), QStringLiteral("cinema=1&") + session.query());
    Profile profile;
    const QJsonObject info = answer.info.at(0).toObject();
    if (answer.code == 3) profile.state = Standing::Elsewhere;
    else if (answer.sessionExpired() || (answer.ok() && info.isEmpty())) profile.state = Standing::Expired;
    else if (!answer.ok()) return profile;
    if (!answer.ok() || info.isEmpty()) return profile;
    profile.state = Standing::Good;
    if (!g_toldInfoShape.exchange(true)) logInfo() << "Sources" << QStringLiteral("爱壹帆:") << "account fields:" << shapeOf(info);
    Membership member;
    member.uid = text(info.value(QStringLiteral("uid")));
    member.name = info.value(QStringLiteral("nickName")).toString();
    if (member.name.isEmpty()) member.name = info.value(QStringLiteral("userName")).toString();
    member.daysLeft = int(whole(info.value(QStringLiteral("endDays")), 0));
    const QDate stated = dayOf(info.value(QStringLiteral("endDate")));
    const QDate today = QDate::currentDate();
    if (member.daysLeft != 0) {
        const QDate counted = today.addDays(member.daysLeft);
        member.until = stated.isValid() && std::abs(stated.daysTo(counted)) <= 1 ? stated : counted;
    } else if (stated.isValid() && std::abs(stated.daysTo(today)) <= 1) {
        member.until = stated;
    }
    member.tier = tierOf(info.value(QStringLiteral("vipImage")).toString());
    member.level = int(whole(info.value(QStringLiteral("userLevel"))));
    member.experience = whole(info.value(QStringLiteral("experience")));
    member.nextLevel = whole(info.value(QStringLiteral("nextLevel")));
    member.coins = whole(info.value(QStringLiteral("gold")));
    if (const QDate day = dayOf(info.value(QStringLiteral("sDate"))); day.isValid()) member.since = day.toString(Qt::ISODate);
    if (const QDate day = dayOf(info.value(QStringLiteral("lastTime"))); day.isValid()) member.lastLogin = day.toString(Qt::ISODate);
    member.region = info.value(QStringLiteral("from")).toString();
    const QString bound = text(info.value(QStringLiteral("isBindTelphone")));
    member.phoneBound = info.value(QStringLiteral("isBindTelphone")).isBool() ? int(info.value(QStringLiteral("isBindTelphone")).toBool())
                        : bound.isEmpty() ? -1 : int(bound != QLatin1String("0"));
    profile.member = member;
    return profile;
}

QList<IyfApi::Permission> IyfApi::permissions(Client *client, const Session &session) const {
    const Reply answer = get(client, QStringLiteral("/api/user/getuserext"), QStringLiteral("cinema=1&") + session.query());
    QList<Permission> list;
    if (!answer.ok()) return list;
    for (const QJsonValue &value : answer.info) {
        const QJsonObject permission = value.toObject();
        QString title = permission.value(QStringLiteral("title")).toString();
        if (title.isEmpty()) title = permission.value(QStringLiteral("Title")).toString();
        if (title.isEmpty()) continue;
        const QJsonValue valid = permission.value(QStringLiteral("isValid"));
        list.append({title.simplified(), valid.toBool() || text(valid) == QLatin1String("1")});
    }
    if (!g_toldPermissionShape.exchange(true) && !answer.info.isEmpty())
        logInfo() << "Sources" << QStringLiteral("爱壹帆:") << "account permissions:" << shapeOf(answer.info.at(0).toObject());
    return list;
}

Iyf::Iyf(QObject *parent, IyfApi::Hosts hosts)
    : Provider(parent), m_api(std::move(hosts)), m_account(new IyfAccount(m_api, this)) {}

Account *Iyf::account() { return m_account; }

IyfApi::Reply Iyf::askAsViewer(Client *client, const std::function<IyfApi::Reply(const IyfApi::Session &)> &ask) const {
    const IyfApi::Session viewer = session();
    const IyfApi::Reply reply = ask(viewer);
    if (reply.ok() || !reply.heard || viewer.isEmpty() || client->isCancelled()) return reply;
    if (reply.sessionExpired()) QMetaObject::invokeMethod(m_account, &IyfAccount::renew);
    logInfo() << "Sources" << QStringLiteral("爱壹帆:") << "refused the account" << reply.code << reply.message << "- asking as a guest";
    client->setLastError({});
    return ask({});
}

IyfApi::Session Iyf::session() const { return m_account->session(); }

QString Iyf::cover(const QString &image) {
    if (image.isEmpty() || image.contains(QLatin1Char('?'))) return image;
    static const QRegularExpression small(QStringLiteral(R"((\d)s(\.\w+)$)"));
    return QString(image).replace(small, QStringLiteral("\\1\\2")) + QStringLiteral("?w=216&h=309&format=jpg&mode=stretch");
}

// 集全 (all episodes) also follows a clarity or a date, and a running show gives a bare 12
QString Iyf::progressText(const QString &last) {
    static const QRegularExpression count(QStringLiteral("^\\d{1,4}$")), clarity(QStringLiteral("^\\d+[PK]"));
    const QString whole = QStringLiteral("集全");
    if (last.endsWith(whole)) return count.match(last.chopped(whole.size())).hasMatch() ? last : last.chopped(whole.size());
    if (last.isEmpty() || !last.at(0).isDigit() || clarity.match(last).hasMatch()) return last;
    return QStringLiteral("更新至") + last + (count.match(last).hasMatch() ? QStringLiteral("集") : QString());
}

QString Iyf::detailCover(const QString &url) const {
    return cover(url).replace(QLatin1String("?w=216&h=309&"), QLatin1String("?w=432&h=618&"));
}

QList<ShowData> Iyf::search(Client *client, const QString &query, int page) {
    const QString tag = QString::fromUtf8(QUrl::toPercentEncoding(query.toLower()));
    const IyfApi::Reply reply = askAsViewer(client, [&](const IyfApi::Session &viewer) {
        // the signature covers only the tags
        const QString url = QStringLiteral("https://rankv21.kubb.tv/v3/list/briefsearch"
                                           "?tags=%1&orderby=4&page=%2&size=36&desc=1&isserial=-1&cid=0,1&%3")
                                .arg(tag, QString::number(page), viewer.query());
        return m_api.call(client, [&](const IyfApi::Keys &keys) {
            return client->post(url, {{"tag", tag}, {"vv", IyfApi::sign("tags=" + tag, keys)}, {"pub", keys.pub}}, m_headers);
        });
    });
    const auto results = reply.info.at(0).toObject()["result"].toArray();

    QList<ShowData> shows;
    shows.reserve(results.size());
    for (const QJsonValue &value : results) {
        const QJsonObject show = value.toObject();
        if (show["title"].toString().isEmpty() || show["contxt"].toString().isEmpty()) continue;
        // as in 0,1,6,46, the type's id then the genre under it
        const auto type = std::find(std::begin(kCategoryIds), std::end(kCategoryIds),
                                    show["videoClassID"].toString().section(QLatin1Char(','), 0, 2));
        shows.emplaceBack(show["title"].toString(), show["contxt"].toString(), cover(show["imgPath"].toString()), this, QString(),
                          type == std::end(kCategoryIds) ? ShowData::None : kShowTypes[type - std::begin(kCategoryIds)]);
    }
    return shows;
}

QVariantList Iyf::sorts(int ) const {
    return {option(QStringLiteral("latest"), tr("Latest")), option(QStringLiteral("added"), tr("Newly added")),
            option(QStringLiteral("popular"), tr("Popular")), option(QStringLiteral("rated"), tr("Top rated"))};
}

QList<ShowData> Iyf::browse(Client *client, const BrowseRequest &request, int page) {
    const int i = qBound(0, request.typeIndex, int(std::size(kCategoryIds)) - 1);
    static const QHash<QString, QString> orders{{QStringLiteral("added"), QStringLiteral("0")},
                                                {QStringLiteral("popular"), QStringLiteral("2")},
                                                {QStringLiteral("rated"), QStringLiteral("3")}};
    // the site's own words (日本, 今年, 4K), signed as they are and sent encoded
    QString query, sent;
    const auto add = [&](const QString &key, const QString &value) {
        const QString pair = (query.isEmpty() ? QString() : QStringLiteral("&")) + key + QLatin1Char('=');
        query += pair + value;
        sent += pair + encoded(value);
    };
    const QString genre = request.filter("genre"), status = request.filter("status");
    add(QStringLiteral("cinema"), QStringLiteral("1"));
    add(QStringLiteral("page"), QString::number(page));
    add(QStringLiteral("size"), QStringLiteral("36"));
    add(QStringLiteral("orderby"), orders.value(request.sort, QStringLiteral("1")));
    add(QStringLiteral("desc"), QStringLiteral("1"));
    add(QStringLiteral("cid"), genre.isEmpty() ? QString::fromLatin1(kCategoryIds[i]) : genre);
    for (const char *key : {"region", "language", "year"})
        if (const QString value = request.filter(key); !value.isEmpty()) add(QLatin1String(key), value);
    if (const QString quality = request.filter("quality"); !quality.isEmpty()) add(QStringLiteral("vipResource"), quality);
    add(QStringLiteral("isserial"), status == QLatin1String("airing") ? QStringLiteral("1")
                                    : status == QLatin1String("finished") ? QStringLiteral("0") : QStringLiteral("-1"));
    add(QStringLiteral("isIndex"), QStringLiteral("-1"));
    add(QStringLiteral("isfree"), QStringLiteral("-1"));
    const auto results = m_api.get(client, QStringLiteral("/api/list/Search"), query, sent)
                             .info.at(0).toObject()["result"].toArray();

    QList<ShowData> shows;
    shows.reserve(results.size());
    for (const QJsonValue &value : results) {
        const QJsonObject show = value.toObject();
        if (show["title"].toString().isEmpty() || show["key"].toString().isEmpty()) continue;
        shows.emplaceBack(show["title"].toString(), show["key"].toString(),
                          cover(show["image"].toString()), this, "", kShowTypes[i]);
    }
    return shows;
}

// theme songs, recaps and specials, which count for nothing
static bool namesAnExtra(const QString &said) {
    static const QRegularExpression words(
        QStringLiteral(R"(主题曲|主題曲|片头曲|片頭曲|片尾曲|插曲|总集|總集|回顾|回顧|特辑|特輯|花絮|片花|幕后|幕後|彩蛋|特别篇|特別篇|番外|(?<![A-Za-z])(?:SP|OVA|OAD|OP|ED|PV|MV|NCOP|NCED)(?![A-Za-z]))"),
        QRegularExpression::CaseInsensitiveOption);
    return words.match(said).hasMatch();
}

// long shows come in blocks out of order; a row without a number follows its neighbour
static QList<int> inOrder(const QJsonArray &episodes, bool sorted) {
    static const QRegularExpression leading(QStringLiteral(R"(^第?\s*(\d+(?:\.\d+)?))"));
    QList<std::pair<double, int>> keyed;
    double key = -1;
    for (int i = 0; i < episodes.size(); ++i) {
        const QString said = episodes.at(i).toObject()["name"].toString().trimmed();
        const auto number = leading.match(said);
        // 100000 or more is a date or an id
        if (number.hasMatch() && !ShowData::namesPicture(said) && number.captured(1).toDouble() < 100000)
            key = number.captured(1).toDouble();
        keyed.append({key, i});
    }
    if (sorted)
        std::stable_sort(keyed.begin(), keyed.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
    QList<int> order;
    for (const auto &row : std::as_const(keyed)) order << row.second;
    return order;
}

// by name and link where every row of a film is the same film, as 1(720P) and 1; else empty
static QList<std::pair<QString, QString>> filmCopies(const QJsonArray &episodes) {
    static const QRegularExpression one(QStringLiteral(R"(^0*1(?!\d))")), brackets(QStringLiteral(R"([\s()（）\[\]【】])")),
        language(QStringLiteral("原声|原聲|英语|英語|日语|日語|版"));
    QList<std::pair<QString, QString>> copies;
    QStringList names;
    for (const QJsonValue &episode : episodes) {
        const QString said = episode.toObject()["name"].toString().trimmed();
        const QString word = QString(said).remove(one).remove(brackets);
        const QString rest = QString(word).remove(language);
        if (!rest.isEmpty() && !ShowData::namesPicture(rest)) return {};
        QString name = word.isEmpty() ? QStringLiteral("Default") : word;
        names << name;
        if (const int seen = names.count(name); seen > 1) name += QLatin1Char(' ') + QString::number(seen);
        copies.append({name, episode.toObject()["key"].toString()});
    }
    return copies.size() > 1 ? copies : QList<std::pair<QString, QString>>();
}

QList<VideoServer> Iyf::loadServers(Client *, const PlaylistItem *episode) const {
    if (episode->copies.isEmpty()) return {VideoServer{"Default", episode->link}};
    QList<VideoServer> servers;
    for (const auto &[name, link] : episode->copies) servers.append(VideoServer{name, link});
    return servers;
}

int Iyf::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    const QJsonObject info = detail(client, show.link);
    if (info.isEmpty()) return 0;

    const IyfApi::Reply reply = askAsViewer(client, [&](const IyfApi::Session &viewer) {
        const QString params = QStringLiteral("cinema=1&vid=%1&lsk=1&taxis=0&cid=%2&%3")
                                   .arg(show.link, info["cid"].toString(), viewer.query());
        return m_api.call(client, [&](const IyfApi::Keys &keys) {
            QString escaped = params;
            escaped.replace(",", "%2C");
            return client->get(m_api.hosts().api + "/v3/video/languagesplaylist?" + escaped
                               + "&vv=" + IyfApi::sign(params, keys) + "&pub=" + keys.pub);
        });
    });
    // no answer is not an empty list, and the related shows asked next would clear the reason
    if ((reply.code < 0 || reply.sessionExpired()) && !client->isCancelled()) throw AppException(client->lastError(), name());
    const auto episodes = reply.info.at(0).toObject()["playList"].toArray();

    if (show.title.isEmpty()) show.title = info["title"].toString();
    // a show opened by link has no type; the detail's category path starts with the listing's
    const QString category = info["cid"].toString();
    for (int i = 0; show.type == ShowData::None && i < int(std::size(kCategoryIds)); ++i)
        if (category == QLatin1String(kCategoryIds[i]) || category.startsWith(QLatin1String(kCategoryIds[i]) + ','))
            show.type = kShowTypes[i];

    QList<QDate> days;
    for (const QJsonValue &episode : episodes)
        days << QDateTime::fromString(episode.toObject()["updateDate"].toString(), Qt::ISODate).date();

    // the count leaves variety extras out, so it builds the list too
    if (parts.testFlag(Episodes) || parts.testFlag(CountOnly)) {
        const bool variety = show.type == ShowData::Variety;
        // a show put up all at once says nothing of when each issue came out
        const bool asReleased = QSet<QDate>(days.cbegin(), days.cend()).size() * 3 >= days.size();
        // foreign variety shows have bare numbers for issues; elsewhere a lone 00 goes by its day
        static const QRegularExpression bare(QStringLiteral("^0*(\\d{1,4})$"));
        const bool counts = variety && std::any_of(episodes.cbegin(), episodes.cend(), [](const QJsonValue &episode) {
            return bare.match(episode.toObject()["name"].toString()).captured(1).toInt() > 0;
        });
        QList<std::pair<QString, QString>> copies;
        if (show.type == ShowData::Movie) copies = filmCopies(episodes);
        if (!copies.isEmpty()) {
            show.addNumberedEpisode(0, copies.first().second, episodes.first().toObject()["name"].toString());
            show.playlist()->last()->copies = copies;
        }
        const auto listed = !copies.isEmpty() ? QList<int>() : inOrder(episodes, show.type != ShowData::Variety && show.type != ShowData::Movie);
        for (const int i : listed) {
            const QJsonObject episode = episodes.at(i).toObject();
            const QString link = episode["key"].toString(), said = episode["name"].toString();
            if (!variety && said.contains(QStringLiteral("预告"))) {
                show.addEpisode(0, -1, link, said, true);
                continue;
            }
            if (!variety && namesAnExtra(said)) {
                show.addEpisode(0, -1, link, said);
                show.playlist()->last()->extra = true;
                continue;
            }
            const auto issue = variety ? bare.match(said) : QRegularExpressionMatch();
            show.addNumberedEpisode(0, link, !issue.hasMatch() ? said
                                             : counts ? QStringLiteral("第%1期").arg(issue.captured(1).toInt())
                                             : days.at(i).isValid() ? days.at(i).toString(QStringLiteral("yyyyMMdd")) : said);
            if (const auto row = show.playlist()->last(); variety && asReleased && row->airedAt == 0 && days.at(i).isValid())
                row->airedAt = QDateTime(days.at(i), QTime(12, 0), QTimeZone::UTC).toSecsSinceEpoch();
        }
        // a list of nothing but extras is what the show is
        if (const auto list = show.playlist(); list && list->episodeCount() == 0)
            for (const auto &row : list->children()) row->extra = false;
    }
    // isSerial is false once a show is complete (全集), whatever lastName says
    show.siteEnded = info["isSerial"].isBool() && !info["isSerial"].toBool();
    // updateweekly names the weekdays a running show comes on (周三、周六)
    const QString weekdays = info["updateweekly"].toString();
    show.nextEpisodeDay = ShowData::dayAfter(days, QDate::currentDate(), weekdays);
    if (parts.testFlag(CountOnly)) return 0;

    if (parts.testFlag(Details)) {
        show.description = Html::fromPlainText(info["contxt"].toString());
        show.status      = progressText(info["lastName"].toString());
        if (const qint64 views = info["view"].toInteger(-1); views >= 0) show.views = countText(views, language());
        if (!show.siteEnded && !weekdays.isEmpty())
            show.updateTime = weekdays.startsWith(u'周') ? QStringLiteral("每%1更新").arg(weekdays) : weekdays;
        // a number on some shows, a string on others
        show.score       = info["score"].toVariant().toString();
        show.releaseDate = info["add_date"].toString();
        show.genres.push_back(info["videoType"].toString());
        for (const QJsonValue &star : info["stars"].toArray()) ShowData::addPeople(show.cast, star.toString());
        for (const QJsonValue &director : info["directors"].toArray())
            ShowData::addPeople(show.crew, director.toString(), tr("Director"));
        show.addFact("region", info["regional"].toString());
        show.addFact("language", info["language"].toString());
        show.addCount("favourites", info["favoriteCount"].toInteger());
        show.addCount("likes", info["good"].toInteger());
        show.addCount("dislikes", info["bad"].toInteger());
        show.addCount("comments", info["comments"].toInteger());
        show.addCount("shares", info["shareCount"].toInteger());
        if (const qint64 id = info["id"].toInteger(); id > 0) {
            QMutexLocker lock(&m_commentIdsMutex);
            m_commentIds.insert(show.link, QString::number(id));
        }
        if (!client->isCancelled()) show.related = related(client, info, show.link);
    }
    return episodes.size();
}

QList<RelatedShow> Iyf::related(Client *client, const QJsonObject &info, const QString &link) const {
    const QString title = info["title"].toString();
    const QString query = QStringLiteral("cinema=1&cid=%1&title=%2&size=12&set=1&id=%3&tags=")
                              .arg(info["cid"].toString(), title, QString::number(info["id"].toInteger()));
    const QString sent = QString(query).replace(QLatin1String("title=") + title,
                                                QLatin1String("title=") + QString::fromUtf8(QUrl::toPercentEncoding(title)));
    const IyfApi::Reply reply = m_api.call(client, [&](const IyfApi::Keys &keys) {
        return client->get(QStringLiteral("https://rankv21.kubb.tv/api/home/getRelativeVideo?") + sent
                           + QStringLiteral("&vv=") + IyfApi::sign(query, keys) + QStringLiteral("&pub=") + keys.pub);
    });
    QList<RelatedShow> shows;
    for (const QJsonValue &value : listOf(reply, "contxt")) {
        const QJsonObject item = value.toObject();
        const QString key = item["contxt"].toString();
        if (key.isEmpty() || key == link) continue;
        QStringList note{ShowData::known(item["regional"].toString()), ShowData::known(progressText(item["lastName"].toString()))};
        note.removeAll(QString());
        shows.append({item["title"].toString(), key, cover(item["imgPath"].toString()), note.join(QStringLiteral(" · ")), true});
    }
    return shows;
}

// a list comes bare in info or under its first entry's result
QJsonArray Iyf::listOf(const IyfApi::Reply &reply, const char *field) {
    const QJsonArray result = reply.info.at(0).toObject()["result"].toArray();
    return !result.isEmpty() || !reply.info.at(0).toObject().contains(QLatin1String(field)) ? result : reply.info;
}

// iyf keys a show's comments by its number, which only its detail carries
QString Iyf::commentId(Client *client, const QString &showLink) const {
    {
        QMutexLocker lock(&m_commentIdsMutex);
        if (const auto it = m_commentIds.constFind(showLink); it != m_commentIds.cend()) return *it;
    }
    const qint64 id = detail(client, showLink)["id"].toInteger();
    if (id <= 0) return {};
    QMutexLocker lock(&m_commentIdsMutex);
    return *m_commentIds.insert(showLink, QString::number(id));
}

static Comment iyfComment(const QJsonObject &item) {
    Comment comment;
    comment.id = QString::number(item["id"].toInteger());
    comment.author = item["nickName"].toString();
    comment.avatar = item["headImage"].toString();
    readCommentHtml(comment, item["context"].toString(), QUrl(QStringLiteral("https://www.kubb.tv/")));
    const QString posted = item["post_Date"].toString();
    if (const QDateTime at = QDateTime::fromString(posted, Qt::ISODate); at.isValid()) comment.postedAt = at.toSecsSinceEpoch();
    else comment.posted = posted;
    comment.likes = item["likes"].toInteger();
    comment.replyCount = item["childrenCount"].toInt();
    comment.more = item["uid"].toVariant().toString();
    return comment;
}

CommentPage Iyf::fetchComments(Client *client, const CommentRequest &request) {
    CommentPage page;
    const QString id = commentId(client, request.showLink);
    if (id.isEmpty()) return page;
    const int at = qMax(1, request.cursor.toInt());
    if (!request.parentId.isEmpty()) {
        const IyfApi::Reply reply = m_api.get(client, QStringLiteral("/v3/video/GetCommentByParentID"),
            QStringLiteral("cinema=1&id=%1&parentID=%2&parentUID=%3&page=%4&size=20")
                .arg(id, request.parentId, request.parentMore, QString::number(at)));
        for (const QJsonValue &value : listOf(reply, "nickName")) page.comments.append(iyfComment(value.toObject()));
        if (page.comments.size() >= 20) page.next = QString::number(at + 1);
        return page;
    }
    const IyfApi::Reply reply = m_api.get(client, QStringLiteral("/v3/video/commentList"),
        QStringLiteral("cinema=1&id=%1&page=%2&pagesize=20&type=1&orderBy=%3")
            .arg(id, QString::number(at), request.newest ? QStringLiteral("0") : QStringLiteral("1")));
    const QJsonObject info = reply.info.at(0).toObject();
    page.total = info["recordSum"].toInteger(-1);
    // the site puts a hot few above a first page, which newest leaves out
    QJsonArray items = request.newest ? QJsonArray() : info["commHot"].toArray();
    for (const QJsonValue &value : info["commNormal"].toArray()) items.append(value);
    QSet<QString> seen;
    for (const QJsonValue &value : std::as_const(items)) {
        const QJsonObject item = value.toObject();
        Comment comment = iyfComment(item);
        if (comment.id.isEmpty() || seen.contains(comment.id)) continue;
        seen.insert(comment.id);
        QList<Comment> replies;
        for (const QJsonValue &child : item["children"].toArray()) replies.append(iyfComment(child.toObject()));
        if (!replies.isEmpty()) page.replies.insert(comment.id, replies);
        page.comments.append(std::move(comment));
    }
    if (!info["commNormal"].toArray().isEmpty() && (page.total < 0 || at * 20 < page.total))
        page.next = QString::number(at + 1);
    return page;
}

// the height, then the site's name for the clarity, as in "1080p · 蓝光"
QString Iyf::clarityLabel(int height, const QString &name) {
    if (height <= 0) return name;
    const QString tall = QStringLiteral("%1p").arg(height);
    if (name.isEmpty()) return tall;
    if (name.contains(QString::number(height))) return name;
    return tall + QStringLiteral(" · ") + name;
}

Source Iyf::lastResort(Client *client, const VideoServer &server) {
    if (session().isEmpty()) return {};
    QMetaObject::invokeMethod(m_account, &IyfAccount::refused);
    logInfo() << "Sources" << QStringLiteral("爱壹帆:") << "no video for the account - asking as a guest";
    return sourceFor(client, server, {});
}

Source Iyf::sourceFor(Client *client, const VideoServer &server, const IyfApi::Session &account) {
    Source source;
    const QJsonObject response = callApi(
        client, QStringLiteral("/v3/video/play"),
        QStringLiteral("cinema=1&id=%1&a=0&lang=none&usersign=1&region=UK&device=1&isMasterSupport=0&%2")
            .arg(server.link, account.query()));
    if (response.isEmpty()) return source;

    bool locked = false, fromFree = true;
    // the servers of the free clarities, which hang up on some countries and VPNs
    const auto isFree = [](const QString &at) { return QUrl(at).host().startsWith(QLatin1String("hss")); };
    for (const QJsonValue &value : response["clarity"].toArray()) {
        const QJsonObject clarity = value.toObject();
        const int height = clarity["title"].toString().toInt();
        const QString label = clarityLabel(height, clarity["description"].toString());
        const QJsonObject path = clarity["path"].toObject();
        QString address = path["result"].toString();
        // a missing path is locked like a null one, and an empty url would be picked as tallest
        if (address.isEmpty()) {
            locked = locked || clarity["isVIP"].toBool();
            source.lockedVideos.emplaceBack(QUrl(), label, height);
            continue;
        }

        if (path["needSign"].toBool() || address.startsWith("https://hss5")) {
            const IyfApi::Keys keys = m_api.keys(client);
            address += QStringLiteral("&vv=%1&pub=%2").arg(IyfApi::sign(account.query(), keys), keys.pub);
        }
        source.videos.emplaceBack(address, label, height);
        fromFree = fromFree && (isFree(address) || isFree(path["segmentOrigins"].toArray().at(0).toString()));
    }
    if (fromFree && !source.videos.isEmpty())
        source.ifSilent = tr("iyf's server for this video does not answer this connection. If a VPN is on, turn it off or switch its country.");
    const QJsonValue needsAccount = response["needLogin"];
    // thrown, so the episode being opened says it and a prefetch of the next one stays quiet
    if (account.isEmpty() && (needsAccount.toBool() || needsAccount.toInt() != 0) && source.videos.isEmpty())
        throw AppException(tr("This video needs an iyf account. Sign in under Settings > Sites."), name());
    if (locked && !account.isEmpty())
        renewIfOver(client, account);
    if (locked && source.videos.isEmpty())
        throw AppException(account.isEmpty() ? tr("This video is for iyf members only. Sign in under Settings > Sites.")
                                             : tr("This video is for iyf members only."), name());

    if (const QString uniqueKey = response["uniqueKey"].toString();
        !uniqueKey.isEmpty() && !source.videos.isEmpty()) {
        offerDanmaku(source, QStringLiteral("iyf-%1").arg(uniqueKey), {{"uniqueKey", uniqueKey}});
    }
    return source;
}

// a locked quality may be the end of the session, which its key renews for the next episode
void Iyf::renewIfOver(Client *client, const IyfApi::Session &account) const {
    // a free account usually meets member-only clarities, so a good session is not rechecked soon
    static QMutex mutex;
    static QString goodToken;
    static qint64 goodUntil = 0;
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    {
        QMutexLocker lock(&mutex);
        if (goodToken == account.token && now < goodUntil) return;
    }
    const IyfApi::Standing state = m_api.profile(client, account).state;
    if (state == IyfApi::Standing::Good) {
        QMutexLocker lock(&mutex);
        goodToken = account.token;
        goodUntil = now + 10 * 60;
    } else if (state != IyfApi::Standing::Unknown) {
        QMetaObject::invokeMethod(m_account, &IyfAccount::renew);
    }
}

QList<DanmakuComment> Iyf::comments(Client *client, const QVariantMap &ids) {
    const QString uniqueKey = ids.value(QStringLiteral("uniqueKey")).toString();
    const QString query = QStringLiteral("cinema=1&page=1&size=12000&uniqueKey=%1").arg(uniqueKey);
    const IyfApi::Reply reply = m_api.call(client, [&](const IyfApi::Keys &keys) {
        return client->get(m_api.hosts().api + QStringLiteral("/api/video/getBarrage?") + query
                               + QStringLiteral("&vv=") + IyfApi::sign(query, keys) + QStringLiteral("&pub=") + keys.pub,
                           {{"referer", "https://www.kubb.tv"}, {"X-Requested-With", "XMLHttpRequest"}});
    });
    // a refusal is a failure, which is retried and told, not an episode without comments
    if (!reply.ok())
        throw std::runtime_error(QStringLiteral("iyf refused the danmaku of %1: %2 %3")
                                     .arg(uniqueKey).arg(reply.code).arg(reply.message).toStdString());
    const QJsonArray items = reply.info;

    QList<DanmakuComment> comments;
    comments.reserve(items.size());
    QSet<QString> seenIds;
    int deleted = 0, again = 0;
    for (const QJsonValue &value : items) {
        const QJsonObject item = value.toObject();
        if (item["isDeleted"].toInt() != 0) {
            ++deleted;
            continue;
        }
        // guid is the real id, as id is 0; page is ignored, so repeats duplicate
        if (const QString guid = item["guid"].toString(); !guid.isEmpty() && seenIds.contains(guid)) {
            ++again;
            continue;
        } else if (!guid.isEmpty()) {
            seenIds.insert(guid);
        }
        DanmakuComment comment;
        comment.text = item["contxt"].toString().trimmed();
        if (comment.text.isEmpty()) continue;
        comment.timeMs = int(item["second"].toDouble() * 1000);
        const int position = item["position"].toInt();
        comment.mode = position == 1 ? 5 : position == 2 ? 4 : 1;
        bool ok = false;
        const quint32 rgb = item["color"].toString().remove(QLatin1Char('#')).toUInt(&ok, 16);
        if (ok) comment.color = rgb & 0xFFFFFFu;
        comments.append(comment);
    }
    logInfo() << "Danmaku" << QStringLiteral("iyf %1: %2 comments sent, %3 deleted, %4 sent twice")
                                 .arg(uniqueKey).arg(items.size()).arg(deleted).arg(again);
    return comments;
}

// every type has these but films, which have no status (GetSearchCondition's orders)
QVariantList Iyf::filterGroups(Client *client, int typeIndex) {
    const int i = qBound(0, typeIndex, int(std::size(kCategoryIds)) - 1);
    const QJsonArray list = m_api.get(client, QStringLiteral("/api/list/") + QLatin1String(kGenreLists[i]),
                                      QStringLiteral("cinema=1")).info;
    QVariantList genres;
    for (const QJsonValue &genre : list)
        genres.append(option(genre["path"].toString(), genre["className"].toString()));
    const auto words = [](const QStringList &values) {
        QVariantList options;
        for (const QString &value : values) options.append(option(value, value));
        return options;
    };
    QVariantList years = words({QStringLiteral("今年"), QStringLiteral("去年")});
    years.append(yearOptions(QDate::currentDate().year() - 2, 2000));
    years.append(words({QStringLiteral("更早"), QStringLiteral("90年代"), QStringLiteral("80年代"), QStringLiteral("怀旧")}));
    QVariantList groups{
        group(QStringLiteral("genre"), tr("Genre"), genres),
        group(QStringLiteral("region"), tr("Region"),
              words({"大陆", "香港", "台湾", "日本", "韩国", "欧美", "英国", "泰国", "其它"})),
        group(QStringLiteral("language"), tr("Language"),
              words({"国语", "粤语", "英语", "韩语", "日语", "西班牙语", "法语", "德语", "意大利语", "泰国语", "其它"})),
        group(QStringLiteral("year"), tr("Year"), years),
        group(QStringLiteral("quality"), tr("Quality"), words({"4K", "1080P", "900P", "720P"})),
    };
    if (kShowTypes[i] != ShowData::Movie) groups.append(statusGroup({QStringLiteral("airing"), QStringLiteral("finished")}));
    return groups;
}

QJsonObject Iyf::detail(Client *client, const QString &link) const {
    return callApi(client, QStringLiteral("/v3/video/detail"),
                   QStringLiteral("cinema=1&device=1&player=CkPlayer&tech=HLS&country=HU&lang=cns&v=1&id=%1&region=UK").arg(link));
}

QJsonObject Iyf::callApi(Client *client, const QString &path, const QString &query) const {
    return m_api.get(client, path, query).info.at(0).toObject();
}

class IyfLogin {
public:
    class Interceptor : public QWebEngineUrlRequestInterceptor {
    public:
        Interceptor(QObject *owner, std::function<void(const QString &)> tokenSeen)
            : QWebEngineUrlRequestInterceptor(owner), m_owner(owner), m_tokenSeen(std::move(tokenSeen)) {}

        void interceptRequest(QWebEngineUrlRequestInfo &info) override {
            const QUrl url = info.requestUrl();
            // its own hosts only, or another site could sign the app in
            const QString host = url.host();
            if (host != QLatin1String("kubb.tv") && !host.endsWith(QLatin1String(".kubb.tv"))) return;
            if (!url.path().endsWith(QLatin1String("/user/validate"), Qt::CaseInsensitive)) return;
            const QString token = QUrlQuery(url).queryItemValue(QStringLiteral("token"), QUrl::FullyDecoded);
            if (token.isEmpty()) return;
            QMetaObject::invokeMethod(m_owner, [fn = m_tokenSeen, token] { fn(token); }, Qt::QueuedConnection);
        }

    private:
        QObject *m_owner;
        std::function<void(const QString &)> m_tokenSeen;
    };

    IyfLogin(const QString &homeUrl, QObject *owner, std::function<void(const QString &)> tokenSeen)
        : m_home(homeUrl), m_owner(owner), m_tokenSeen(std::move(tokenSeen)) {}

    ~IyfLogin() {
        delete m_view.data();
        m_profile.reset();
    }

    void show() {
        if (m_view) {
            m_view->show();
            m_view->raise();
            m_view->activateWindow();
            return;
        }
        m_profile.reset(QWebEngineProfileBuilder::createOffTheRecordProfile());
        delete m_interceptor;
        m_interceptor = new Interceptor(m_owner, m_tokenSeen);
        m_profile->setUrlRequestInterceptor(m_interceptor);
        auto *page = new QWebEnginePage(m_profile.get());
        page->settings()->setAttribute(QWebEngineSettings::JavascriptCanAccessClipboard, false);
        m_view = new QWebEngineView;
        m_view->setPage(page);
        m_view->setAttribute(Qt::WA_QuitOnClose, false);
        m_view->setAttribute(Qt::WA_DeleteOnClose);
        m_view->setWindowTitle(IyfAccount::tr("Sign in to iyf"));
        m_view->resize(520, 760);
        page->setParent(m_view);
        m_view->load(QUrl(m_home));
        m_view->show();
        m_view->raise();
        m_view->activateWindow();
    }

    void close() {
        if (m_view) m_view->close();
    }

private:
    QString m_home;
    QObject *m_owner;
    std::function<void(const QString &)> m_tokenSeen;
    std::unique_ptr<QWebEngineProfile> m_profile;
    Interceptor *m_interceptor = nullptr;
    QPointer<QWebEngineView> m_view;
};

IyfAccount::IyfAccount(IyfApi api, QObject *parent) : Account(Config::IyfSession, parent), m_api(std::move(api)) {
    look();
    logInfo() << "Sources" << QStringLiteral("爱壹帆:") << (signedIn() ? "account session loaded" : "no account signed in");
    QTimer::singleShot(1500, this, [this]() { refresh(); });
}

IyfAccount::~IyfAccount() {
    m_cancel.cancel();
    waitFor(m_signIn, "iyf sign-in");
    waitFor(m_check, "iyf account");
}

QString IyfAccount::hint() const {
    return tr("Sign in opens iyf's own sign-in page in a window. The password goes to iyf, not to this app. Browsing, "
              "search and free qualities work without an account.");
}

QString IyfAccount::offlineHint() const {
    return tr("Higher qualities and member videos need an account");
}

IyfApi::Session IyfAccount::session() const {
    const Fields stored = fields();
    return {stored.value("uid"), stored.value("expire"), stored.value("gid"), stored.value("sign"), stored.value("token")};
}

Account::Fields IyfAccount::fieldsOf(const IyfApi::Session &session, const QString &autoLoginKey, const QString &name) {
    return {{"uid", session.uid}, {"expire", session.expire}, {"gid", session.gid}, {"sign", session.sign},
            {"token", session.token}, {"autologin", autoLoginKey}, {"name", name}};
}

QDateTime IyfAccount::sessionEnd(const QString &expire) {
    bool numeric = false;
    const double number = expire.toDouble(&numeric);
    QDateTime end;
    if (numeric) end = QDateTime::fromSecsSinceEpoch(qint64(number > 1e11 ? number / 1000 : number));
    else end = QDateTime::fromString(expire.left(19), Qt::ISODate);
    const QDateTime now = QDateTime::currentDateTime();
    return end.isValid() && end > now.addYears(-2) && end < now.addYears(30) ? end : QDateTime();
}

void IyfAccount::look() {
    const IyfApi::Session stored = session();
    Standing standing;
    standing.signedIn = !stored.isEmpty();
    standing.name = fields().value("name");
    standing.sessionEnds = sessionEnd(stored.expire);
    setStanding(standing);
}

void IyfAccount::adopted() {
    look();
    refresh();
}

void IyfAccount::signIn() {
    if (!m_login) m_login = std::make_unique<IyfLogin>(m_api.hosts().home, this, [this](const QString &token) { signInWithToken(token); });
    m_login->show();
}

void IyfAccount::signInWithToken(const QString &token) {
    if (m_signingIn || token.isEmpty()) return;
    m_signingIn = true;
    setBusy(true);
    m_signIn = QtConcurrent::run([this, token, cancel = m_cancel]() {
        Client client(cancel, false);
        client.setStrictTls(true);
        std::optional<IyfApi::SignIn> signedIn;
        try {
            signedIn = m_api.signIn(&client, token);
        } catch (const std::exception &error) {
            logWarn() << "Sources" << QStringLiteral("爱壹帆:") << "sign-in failed:" << error.what();
        }
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, signedIn, cancel]() {
            if (cancel.isCancelled()) return;
            m_signingIn = false;
            if (!signedIn) {
                setBusy(false);
                MainWindow::instance().reportError(tr("iyf did not accept that sign-in. Try again from the sign-in window."), label());
                return;
            }
            if (m_login) m_login->close();
            signedInWith(*signedIn);
        }, Qt::QueuedConnection);
    });
}

void IyfAccount::signedInWith(const IyfApi::SignIn &signedIn) {
    m_refusedAt = {};
    keep(fieldsOf(signedIn.session, signedIn.autoLoginKey, signedIn.nickName.isEmpty() ? signedIn.userName : signedIn.nickName));
    logInfo() << "Sources" << QStringLiteral("爱壹帆:") << "signed in";
    look();
    setBusy(false);
    MainWindow::instance().reportDone(tr("Signed in to %1.").arg(label()));
    refresh();
}

namespace {
// what a good session last showed, for an ended one that still unlocks VIP videos
const QString kLastMember = QStringLiteral("iyf/lastMember");

QString memberText(const IyfApi::Membership &member) {
    return QString::fromUtf8(QJsonDocument(QJsonObject{
        {"uid", member.uid}, {"name", member.name}, {"tier", member.tier}, {"until", member.until.toString(Qt::ISODate)},
        {"level", member.level}, {"experience", member.experience}, {"nextLevel", member.nextLevel},
        {"coins", member.coins}, {"since", member.since}, {"lastLogin", member.lastLogin}, {"region", member.region},
        {"phoneBound", member.phoneBound}, {"checked", QDate::currentDate().toString(Qt::ISODate)}})
        .toJson(QJsonDocument::Compact));
}

struct KeptMember { IyfApi::Membership member; QDate checked; };

std::optional<KeptMember> memberFrom(const QString &text, const QString &uid) {
    const QJsonObject kept = QJsonDocument::fromJson(text.toUtf8()).object();
    if (uid.isEmpty() || kept.value("uid").toString() != uid) return std::nullopt;
    IyfApi::Membership member;
    member.uid = uid;
    member.name = kept.value("name").toString();
    member.tier = kept.value("tier").toString();
    member.until = QDate::fromString(kept.value("until").toString(), Qt::ISODate);
    // days left as of today, not as of the check
    member.daysLeft = member.until.isValid() ? int(QDate::currentDate().daysTo(member.until)) : 0;
    member.level = kept.value("level").toInt(-1);
    member.experience = kept.value("experience").toInteger(-1);
    member.nextLevel = kept.value("nextLevel").toInteger(-1);
    member.coins = kept.value("coins").toInteger(-1);
    member.since = kept.value("since").toString();
    member.lastLogin = kept.value("lastLogin").toString();
    member.region = kept.value("region").toString();
    member.phoneBound = kept.value("phoneBound").toInt(-1);
    return KeptMember{member, QDate::fromString(kept.value("checked").toString(), Qt::ISODate)};
}
}

void IyfAccount::renew() {
    if (signedIn() && session().token == m_endedToken) return;
    m_tellEnded = signedIn();
    refresh();
}

void IyfAccount::refused() {
    if (!signedIn()) return;
    m_refusedAt = QDateTime::currentDateTime();
    refresh();
}

void IyfAccount::refresh() {
    if (!signedIn()) return;
    if (m_checking) {
        m_recheck = true;
        return;
    }
    m_checking = true;
    setBusy(true);
    const Fields stored = fields();
    const IyfApi::Session current = session();
    // read here, since Settings is the GUI thread's
    const std::optional<KeptMember> kept = memberFrom(Settings::instance().value(kLastMember).toString(), current.uid);
    m_check = QtConcurrent::run([this, stored, current, kept, refusedAt = m_refusedAt, cancel = m_cancel]() {
        Client client(cancel, false);
        client.setStrictTls(true);
        Standing standing;
        standing.signedIn = true;
        standing.name = stored.value("name");
        standing.checkedAt = QDateTime::currentDateTime();
        std::optional<IyfApi::SignIn> renewed;
        IyfApi::Session session = current;
        IyfApi::Profile profile;
        QList<IyfApi::Permission> permissions;
        bool heard = false, partial = false;

        try {
            profile = m_api.profile(&client, session);
            heard = true;
            if (profile.state == IyfApi::Standing::Expired || profile.state == IyfApi::Standing::Elsewhere) {
                std::optional<QString> token;
                if (!stored.value("autologin").isEmpty()) token = m_api.tokenFor(&client, stored.value("autologin"));
                if (token) renewed = m_api.signIn(&client, *token);
                if (!renewed) renewed = m_api.signIn(&client, session.token);
                if (renewed) {
                    session = renewed->session;
                    const IyfApi::Profile again = m_api.profile(&client, session);
                    if (again.state == IyfApi::Standing::Good) profile = again;
                    else renewed.reset();
                }
            }
            permissions = m_api.permissions(&client, session);
            partial = profile.state != IyfApi::Standing::Good
                      && std::any_of(permissions.begin(), permissions.end(), [](const IyfApi::Permission &p) { return p.valid; });
        } catch (const std::exception &error) {
            logWarn() << "Sources" << QStringLiteral("爱壹帆:") << "check failed:" << error.what();
            heard = false;
        }

        const auto state = heard ? profile.state : IyfApi::Standing::Unknown;
        const auto showMember = [&](const IyfApi::Membership &member, bool renews) {
            standing.asked = true;
            standing.member = member.member();
            standing.plan = member.member() ? (member.tier.isEmpty() ? QStringLiteral("VIP") : member.tier) : QString();
            standing.lifetime = member.member() && (member.daysLeft >= 36500 || member.until.year() >= 2099);
            standing.until = standing.lifetime ? QDate() : member.until;
            if (!member.name.isEmpty()) standing.name = member.name;
            standing.details = detailsOf(&member, session.uid, permissions, renews);
        };
        std::optional<IyfApi::Membership> fresh;
        switch (state) {
        case IyfApi::Standing::Good:
            fresh = *profile.member;
            showMember(*profile.member, !(renewed ? renewed->autoLoginKey : stored.value("autologin")).isEmpty());
            break;
        case IyfApi::Standing::Elsewhere:
        case IyfApi::Standing::Expired:
            if (partial && kept && kept->checked.isValid()) {
                // a partial check shows the last good one's details
                showMember(kept->member, !stored.value("autologin").isEmpty());
                const QString day = QLocale().toString(kept->checked, QCoreApplication::translate("Ui", "d MMM yyyy"));
                standing.caution = tr("The session has ended but still unlocks VIP videos. The details are from %1. "
                                      "Sign in again to update them.").arg(day);
            } else if (partial) {
                standing.caution = tr("The session has ended but still unlocks VIP videos. Sign in again to see "
                                      "account details.");
                standing.details = detailsOf(nullptr, session.uid, permissions, !stored.value("autologin").isEmpty());
            } else {
                standing.problem = profile.state == IyfApi::Standing::Elsewhere ? tr("The account was signed in elsewhere.")
                                                                                : tr("The session has ended.");
            }
            break;
        case IyfApi::Standing::Unknown:
            standing.problem = tr("iyf did not respond, so the account could not be checked.");
            standing.unreachable = true;
            break;
        }
        if (heard && refusedAt.isValid() && refusedAt.secsTo(standing.checkedAt) < 24 * 3600) {
            const QString said = tr("iyf's video server refused a video at %1.").arg(Settings::clockText(refusedAt.time()))
                                 + QLatin1Char(' ');
            if (!standing.problem.isEmpty()) standing.problem.prepend(said);
            else if (!standing.caution.isEmpty()) standing.caution.prepend(said);
            else standing.caution = said + (standing.member ? tr("The session and the membership are fine.")
                                                            : tr("The session is fine, but this account has no membership."))
                                    + QLatin1Char(' ')
                                    + tr("iyf picks the video server by where you connect from, so if a VPN is on, turn it off or switch its country.");
        }
        const bool silent = !standing.asked && state == IyfApi::Standing::Unknown;
        if (const QDateTime ends = sessionEnd(session.expire); ends > QDateTime::currentDateTime() || !standing.problem.isEmpty()
                                                                || !standing.caution.isEmpty())
            standing.sessionEnds = ends;
        // over as the site says, whatever day the session itself names
        if (state == IyfApi::Standing::Expired || state == IyfApi::Standing::Elsewhere)
            standing.sessionEnds = standing.checkedAt.addSecs(-1);
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, standing, state, renewed, stored, silent, cancel, fresh]() {
            if (cancel.isCancelled()) return;
            m_checking = false;
            if (fields() != stored) {
                setBusy(false);
                m_recheck = false;
                QTimer::singleShot(0, this, [this]() { refresh(); });
                return;
            }
            if (fresh) Settings::instance().setValue(kLastMember, memberText(*fresh));
            Fields again = stored;
            bool changed = false;
            if (renewed) {
                again = fieldsOf(renewed->session, renewed->autoLoginKey.isEmpty() ? stored.value("autologin") : renewed->autoLoginKey,
                                 stored.value("name"));
                changed = true;
                logInfo() << "Sources" << QStringLiteral("爱壹帆:") << "the session was renewed";
            }
            if (standing.asked && !standing.name.isEmpty() && standing.name != again.value("name")) {
                again.insert("name", standing.name);
                changed = true;
            }
            if (changed) keep(again);
            const QString said = !standing.problem.isEmpty() ? standing.problem : standing.caution;
            // a caution is a session that still plays VIP videos, so it is no warning at each start
            if (!said.isEmpty() && said != this->standing().problem && said != this->standing().caution)
                Log(standing.problem.isEmpty() ? LogListModel::Info : LogListModel::Warning) << "Sources" << QStringLiteral("爱壹帆:") << said;
            Standing shown = standing;
            if (silent && this->standing().asked) {
                shown = this->standing();
                shown.problem = standing.problem;
                shown.unreachable = standing.unreachable;
                shown.checkedAt = standing.checkedAt;
            }
            setStanding(shown);
            setBusy(false);
            if (std::exchange(m_recheck, false)) {
                QTimer::singleShot(0, this, [this]() { refresh(); });
                return;
            }
            const bool elsewhere = state == IyfApi::Standing::Elsewhere;
            if (!std::exchange(m_tellEnded, false) || renewed || (!elsewhere && state != IyfApi::Standing::Expired)) return;
            m_endedToken = stored.value("token");
            // a caution still plays them, so the session is not told as ended
            if (!standing.caution.isEmpty()) return;
            if (shouldTellEnded(QStringLiteral("iyf/toldEnded"), QStringList{elsewhere ? "elsewhere" : "expired", stored.value("uid"),
                                                                             stored.value("token")}.join(QLatin1Char('|'))))
                MainWindow::instance().reportWarning(elsewhere ? tr("Your iyf account signed in elsewhere, so only free qualities play.")
                                                               : tr("Your iyf session ended, so only free qualities play."),
                                                     QStringLiteral("爱壹帆"), QStringLiteral("openAccounts"));
        }, Qt::QueuedConnection);
    });
}

QList<QPair<QString, QString>> IyfAccount::detailsOf(const IyfApi::Membership *member, const QString &uid, const QList<IyfApi::Permission> &permissions, bool renews) {
    QList<QPair<QString, QString>> rows;
    const auto add = [&rows](const QString &label, const QString &value) { if (!value.isEmpty()) rows.append({label, value}); };
    add(tr("User ID"), member ? member->uid : uid);
    if (member) {
        add(tr("Tier"), member->tier);
        if (!member->member()) add(tr("Quality"), tr("Higher qualities need an iyf membership, and this account has none."));
        if (member->level >= 0)
            add(tr("Level"), member->experience >= 0 && member->nextLevel > 0
                                 ? tr("Lv %1 · %2 / %3 exp").arg(member->level).arg(member->experience).arg(member->nextLevel)
                                 : tr("Lv %1").arg(member->level));
        if (member->coins >= 0) add(tr("Coins"), QString::number(member->coins));
    }
    QStringList unlocked, locked;
    for (const IyfApi::Permission &permission : permissions) (permission.valid ? unlocked : locked) << permission.title;
    if (!unlocked.isEmpty()) add(tr("Unlocked (%1)").arg(unlocked.size()), unlocked.join(QStringLiteral("、")));
    if (!locked.isEmpty()) add(tr("Locked (%1)").arg(locked.size()), locked.join(QStringLiteral("、")));
    if (member) {
        add(tr("Member since"), member->since);
        add(tr("Last sign-in"), member->lastLogin);
        add(tr("Region"), member->region);
        if (member->phoneBound >= 0) add(tr("Phone bound"), member->phoneBound ? tr("Yes") : tr("No"));
    }
    add(tr("Renewal"), renews ? tr("Automatic: sign-in key stored") : tr("Manual: sign in again when the session ends"));
    return rows;
}

void IyfAccount::signOut() {
    m_cancel.cancel();
    m_cancel = CancelToken{};
    m_signingIn = m_checking = m_recheck = false;
    if (m_login) m_login->close();
    Settings::instance().remove(kLastMember);
    Account::signOut();
}

