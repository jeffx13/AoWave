#include "media/player/danmakufind.h"
#include "app/hans.h"
#include "app/logger.h"
#include "app/settings.h"
#include "media/player/skiptimes.h"
#include "net/client.h"
#include "providers/sites/bilibili.h"
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDeadlineTimer>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QRegularExpression>
#include <QSaveFile>
#include <QThreadPool>
#include <QTimer>
#include <QUrlQuery>
#include <QWaitCondition>
#include <QXmlStreamReader>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <atomic>
#include <functional>
#include <numeric>
#include <utility>

using DanmakuFind::Episode;
using DanmakuFind::Wanted;

namespace {

// bangumi-data maps Bilibili pages to AniList, MyAnimeList and TMDB ids (CC BY 4.0)
constexpr const char *kAnimeList = "https://cdn.jsdelivr.net/npm/bangumi-data@0.3/dist/data.json";
constexpr const char *kSeason = "https://api.bilibili.com/pgc/view/web/season";
constexpr const char *kTencentApi = "https://pbaccess.video.qq.com/trpc.";
// sites cut logos and previews, so one episode's lengths differ by some seconds
constexpr int kSlack = 90;
// a copy of the platform's own file has its length
constexpr int kExact = 5;
// past this many seconds it is another cut or another show
int roomOf(int seconds) { return qBound(45, seconds * 15 / 100, 600); }
// what sets the rows that do not fit behind all others
constexpr int kStray = 1000;
// with this many comments no other platform joins
constexpr int kPlenty = 300;
constexpr qsizetype kAtOnce = 20;
// a connection to China that hangs is quicker made anew
constexpr int kPatienceMs = 5000;
// how long the first sure find waits for one that would go before it
constexpr int kGraceMs = 1000;

const QString kBilibili = QStringLiteral("bilibili"), kTencent = QStringLiteral("qq"), kIqiyi = QStringLiteral("qiyi"),
              kYouku = QStringLiteral("youku"), kMango = QStringLiteral("imgo"),
              kAcfun = QStringLiteral("acfun"), kDouyin = QStringLiteral("douyin"), kSohu = QStringLiteral("sohu"), kLetv = QStringLiteral("letv"),
              kGamer = QStringLiteral("gamer"),
              // the row of the site that plays
              kOwn = QStringLiteral("own");

// threads keep their connections a while, since a new one to China takes a second
QThreadPool &askers() {
    static QThreadPool pool;
    static const bool ready = [] {
        pool.setMaxThreadCount(24);
        pool.setExpiryTimeout(kIdleThreadMs);
        return true;
    }();
    Q_UNUSED(ready);
    return pool;
}

QJsonObject ask(Client &client, const QString &url, const QMap<QString, QString> &params = {}, const QMap<QString, QString> &headers = {}) {
    return client.get(url, headers, params).toJsonObject();
}

QByteArray written(const QJsonObject &object) { return QJsonDocument(object).toJson(QJsonDocument::Compact); }

template <typename T>
QList<T> together(const QList<std::function<T()>> &jobs) {
    QList<T> all(jobs.size());
    T *const results = all.data();
    std::atomic<qsizetype> next = 0;
    QList<QFuture<void>> workers;
    for (qsizetype i = 0; i < qMin(kAtOnce, jobs.size()); ++i)
        workers << QtConcurrent::run(&askers(), [&] { for (qsizetype at; (at = next++) < jobs.size();) results[at] = jobs[at](); });
    for (QFuture<void> &worker : workers) worker.waitForFinished();
    return all;
}

// kept since later episodes ask the same, for hours where it still serves
template <typename T>
QList<T> remembered(const Client &client, const QString &key, const std::function<QList<T>()> &find, const std::function<bool(const QList<T> &)> &serves = {}) {
    struct Kept {
        QMutex mutex;
        QDateTime from;
        QList<T> answer;
    };
    static QMutex mutex;
    static QHash<QString, std::shared_ptr<Kept>> all;
    std::shared_ptr<Kept> kept;
    {
        const QMutexLocker lock(&mutex);
        if (all.size() > 300) all.clear();
        auto &entry = all[Client::standIn + key];
        if (!entry) entry = std::make_shared<Kept>();
        kept = entry;
    }
    const QMutexLocker lock(&kept->mutex);
    const QDateTime now = QDateTime::currentDateTimeUtc();
    if (const qint64 age = kept->from.isValid() ? kept->from.secsTo(now) : -1; age >= 0 && (age < 15 * 60 || (age < 6 * 3600 && serves && serves(kept->answer)))) return kept->answer;
    kept->from = {};
    const int failures = client.failures();
    kept->answer = find();
    // one with a page missing is no answer for the next episode
    if (!kept->answer.isEmpty() && !client.isCancelled() && client.failures() == failures) kept->from = now;
    return kept->answer;
}

// letters and digits alone, in one script and case
QString bare(const QString &title) {
    QString out;
    for (const QChar c : Hans::fold(title.normalized(QString::NormalizationForm_KC)))
        if (c.isLetterOrNumber()) out += c.toCaseFolded();
    return out;
}

bool chinese(const QString &text) {
    const auto within = [](char16_t from, char16_t to) { return [=](QChar c) { return c.unicode() >= from && c.unicode() <= to; }; };
    return std::any_of(text.cbegin(), text.cend(), within(0x4E00, 0x9FFF)) && std::none_of(text.cbegin(), text.cend(), within(0x3041, 0x30FF));
}

// a search marks what it found, as <em>
QString plain(QString text) {
    static const QRegularExpression tag(QStringLiteral("<[^>]*>"));
    return text.remove(tag).trimmed();
}

// 庆余年第二季 and 庆余年2 are both the second of 庆余年
struct Named {
    QString show;
    int season = 1, year = 0;
    bool operator==(const Named &) const = default;
};
Named named(QString title, int season = 0) {
    static const QRegularExpression counted(QStringLiteral(R"(第\s*(\d{1,2}|[一二三四五六七八九十]{1,3})\s*[季部])")),
        numbered(QStringLiteral(R"((?<![\d.])(\d{1,2})\s*$)")), yearly(QStringLiteral(R"((?<!\d)(20[0-4]\d)\s*$)"));
    // a variety show can count its seasons by the year, as 你好星期六2026
    int year = 0;
    if (const auto match = yearly.match(title); match.hasMatch() && match.capturedStart() > 0) {
        year = match.captured(1).toInt();
        title.truncate(match.capturedStart());
    }
    auto match = counted.match(title);
    if (!match.hasMatch()) match = numbered.match(title);
    if (!match.hasMatch()) return {bare(title), qMax(1, season), year};
    title.remove(match.capturedStart(), match.capturedLength());
    return {bare(title), VarietyTitle::countOf(match.captured(1)), year};
}

// 斗破苍穹年番 is another run of 斗破苍穹, while 星门深渊 is no 星门
bool isRunOf(QString longer, const QString &show) {
    static const QRegularExpression run(QStringLiteral("^(?:[a-z\\d]{0,4}|.{0,4}[季番篇版部传章])$"));
    longer.remove(longer.indexOf(show), show.size());
    return run.match(longer).hasMatch();
}

// a site can say with the name which language its copy is in
QString withoutDub(QString title) {
    static const QRegularExpression dub(QStringLiteral(R"([\[(（【]?(?:国语|粤语|普通话|日语|原声|中配|国配|日配)(?:版|中字)?[\])）】]?\s*$)"));
    return title.remove(dub).trimmed();
}

struct Anime {
    // bare, in every language
    QStringList names;
    QString     chinese;
    // its pages on Bilibili, the mainland's first
    QStringList bilibili;
    int         mal = 0, aniList = 0;
    // TMDB can have several of AniList's anime in one season
    QString     tmdb;
    int         season = 1, first = 1;
    // its number at Bahamut, and the names its search there may know
    int         gamer = 0;
    QStringList formal;
    int         year = 0;
};

// nothing once the client is cancelled, since closing the player waits for it
QList<Anime> readAnime(const QByteArray &json, const Client &client) {
    QList<Anime> all;
    const QJsonArray items = QJsonDocument::fromJson(json).object()[u"items"].toArray();
    all.reserve(items.size());
    for (const QJsonValue &item : items) {
        if (client.isCancelled()) return {};
        Anime anime;
        const QString title = item[u"title"].toString();
        anime.names << bare(title);
        anime.year = item[u"begin"].toString().left(4).toInt();
        const QJsonObject more = item[u"titleTranslate"].toObject();
        for (const QJsonValue &names : more)
            for (const QJsonValue &name : names.toArray()) anime.names << bare(name.toString());
        anime.chinese = more["zh-Hans"].toArray().at(0).toString(chinese(title) ? title : QString());
        for (const QJsonValue &page : item[u"sites"].toArray()) {
            const QString site = page[u"site"].toString(), id = page[u"id"].toString();
            if (site == kBilibili) anime.bilibili.prepend(id);
            else if (site.startsWith(QLatin1String("bilibili_"))) anime.bilibili.append(id);
            else if (site == QLatin1String("mal")) anime.mal = id.toInt();
            else if (site == QLatin1String("aniList")) anime.aniList = id.toInt();
            else if (site == QLatin1String("gamer") || (site == QLatin1String("gamer_hk") && anime.gamer == 0)) anime.gamer = id.toInt();
            else if (site == QLatin1String("tmdb")) {
                // tv/95479/season/1/episode/25
                const QStringList parts = id.split(QLatin1Char('/'));
                anime.tmdb = parts.mid(0, 2).join(QLatin1Char('/'));
                if (parts.size() > 3) anime.season = parts[3].toInt();
                if (parts.size() > 5) anime.first = qMax(1, parts[5].toInt());
            }
        }
        if (anime.gamer > 0) {
            anime.formal << title;
            for (const QJsonValue &name : more["zh-Hant"].toArray()) anime.formal << name.toString();
        }
        all << anime;
    }
    return all;
}

// parsed it takes megabytes, and reading the file again costs a search little
constexpr int kListKeptMs = 10 * 60 * 1000;

// a week-old list is fetched anew while other searches still use the old one
QList<Anime> animeList(Client &client) {
    static QMutex mutex;
    static QList<Anime> list;
    static QDateTime from;
    static bool renewing = false;
    static int uses = 0;
    const QString path = Settings::tempDir() + QStringLiteral("/anime-list.json");
    const auto renew = [path](Client &asker) {
        const auto answer = asker.getBytes(QLatin1String(kAnimeList));
        const QList<Anime> now = answer.code == 200 ? readAnime(answer.bytes, asker) : QList<Anime>();
        if (now.isEmpty()) logWarn() << "Danmaku" << "the list of anime did not come:" << answer.code << answer.error;
        if (QSaveFile file(path); !now.isEmpty() && file.open(QIODevice::WriteOnly)) {
            file.write(answer.bytes);
            file.commit();
        }
        return now;
    };
    const QMutexLocker lock(&mutex);
    const auto read = [&] {
        const QDateTime written = QFileInfo(path).lastModified();
        if (QFile file(path); written.isValid() && written != from && file.open(QIODevice::ReadOnly)) {
            if (const QList<Anime> now = readAnime(file.readAll(), client); !now.isEmpty()) {
                list = now;
                from = written;
            }
        }
        return written.isValid() && written.daysTo(QDateTime::currentDateTime()) < 7;
    };
    const bool fresh = read();
    if (list.isEmpty()) {
        list = renew(client);
        from = QFileInfo(path).lastModified();
    } else if (!fresh && !std::exchange(renewing, true)) {
        askers().start([renew] {
            Client own;
            renew(own);
            const QMutexLocker lock(&mutex);
            renewing = false;
        });
    }
    // only what lies on disk is let go
    if (from.isValid()) {
        const auto drop = [use = ++uses] {
            // never waits on the GUI thread, and a search that holds it asks for this again
            if (!mutex.tryLock()) return;
            if (use == uses) {
                list.clear();
                from = {};
            }
            mutex.unlock();
        };
        QMetaObject::invokeMethod(qApp, [drop] { QTimer::singleShot(kListKeptMs, qApp, drop); });
    }
    return list;
}

struct Known {
    Anime anime;
    bool  sure = false;
};

QList<Known> animeOf(Client &client, const Wanted &video) {
    const QList<Anime> list = animeList(client);
    const SubDl::Hints &hints = video.hints;
    QList<Known> found;
    if (!hints.tmdb.isEmpty()) {
        const Anime *best = nullptr;
        for (const Anime &anime : list)
            if (anime.tmdb == hints.tmdb && (hints.episode == 0 || (anime.season == qMax(1, hints.season) && anime.first <= hints.episode))
                && (!best || anime.first > best->first)) best = &anime;
        if (best) found << Known{*best, true};
    } else if (video.malId > 0) {
        for (const Anime &anime : list)
            if (anime.mal == video.malId) found << Known{anime, true};
    }
    if (!found.isEmpty() && !video.byHand) return found;

    QStringList wanted{bare(hints.show), bare(video.native)};
    wanted.removeAll(QString());
    const auto meant = [&wanted](const QStringList &names) {
        return std::any_of(names.cbegin(), names.cend(), [&wanted](const QString &name) { return wanted.contains(name); });
    };
    if (found.isEmpty()) {
        for (const Anime &anime : list)
            if (meant(anime.names)) found << Known{anime, false};
        if (found.size() == 1) found[0].sure = true;
    }
    // AniList knows no Chinese names
    if ((found.size() == 1 && !video.byHand) || chinese(hints.show)) return found;
    QList<SkipTimes::Candidate> shows;
    try {
        Client aniList = client.withSession(QStringLiteral("anilist"));
        shows = SkipTimes::searchCandidates(aniList, SkipTimes::cleanTitle(hints.show));
    } catch (const std::exception &e) {
        if (!client.isCancelled()) logWarn() << "Danmaku" << "AniList:" << e.what();
    }
    const auto exact = [&](const SkipTimes::Candidate &show) {
        QStringList names;
        for (const QString &name : show.names) names << bare(name);
        return meant(names) && (show.episodes == 0 || show.episodes >= hints.episode - video.first + 1);
    };
    const bool one = std::count_if(shows.cbegin(), shows.cend(), exact) == 1;
    for (const SkipTimes::Candidate &show : std::as_const(shows)) {
        const bool sure = one && exact(show);
        if (!sure && !video.byHand) continue;
        const auto at = std::find_if(list.cbegin(), list.cend(), [&show](const Anime &anime) {
            return (show.anilistId > 0 && anime.aniList == show.anilistId) || anime.mal == show.malId;
        });
        Anime anime;
        if (at != list.cend()) anime = *at;
        else if (const QString own = show.names.value(show.names.size() - 1); chinese(own)) anime.chinese = own;
        else continue;
        const auto same = [&anime](const Known &known) { return known.anime.mal == anime.mal && known.anime.chinese == anime.chinese; };
        if (const auto known = std::find_if(found.begin(), found.end(), same); known != found.end()) known->sure |= sure;
        else found << Known{anime, sure};
    }
    return found;
}

enum Kind { Unknown, Film, Series, Variety, Anime };

Kind kindOf(const QString &said) {
    static const std::pair<QString, Kind> kinds[] = {
        {QStringLiteral("电影"), Film}, {QStringLiteral("综艺"), Variety}, {QStringLiteral("动漫"), Anime}, {QStringLiteral("少儿"), Anime},
        {QStringLiteral("儿童"), Anime}, {QStringLiteral("电视剧"), Series}, {QStringLiteral("短剧"), Series}, {QStringLiteral("纪录片"), Series}};
    for (const auto &[word, kind] : kinds) if (said.contains(word)) return kind;
    return Unknown;
}

// number is 0 for what has none, as a variety show's issues, whose title then is the name
struct Listed {
    QString id, name;
    int     number = 0, seconds = 0;
    QDate   day;
};

struct Show {
    QString site, id, title;
    Kind    kind = Unknown;
    // filled only where the search already lists them
    QList<Listed> episodes;
    // the number bangumi-data has for it, where that is not its id
    int     listed = 0;
    int     year = 0;
};

// 45:16 or 1:21:30
int secondsOf(const QString &clock) {
    int seconds = 0;
    for (const QString &part : clock.split(QLatin1Char(':'))) seconds = seconds * 60 + part.toInt();
    return seconds;
}

// 2026-12-25, or 12-25 of the last twelve months
QDate dayOf(const QString &text) {
    if (text.size() != 5) return QDate::fromString(text.left(10), Qt::ISODate);
    const QDate today = QDate::currentDate(), day = QDate(today.year(), text.left(2).toInt(), text.mid(3).toInt());
    return day > today.addDays(2) ? day.addYears(-1) : day;
}

// the anime and donghua, then films, series, variety and documentaries
QList<Show> bilibiliShows(Client &client, const QString &name) {
    QList<Show> shows;
    const QMap<QString, QString> headers = Bilibili::anonymousHeaders(&client);
    for (const char *kind : {"media_bangumi", "media_ft"}) {
        const QString query = Bilibili::signedQuery(&client, {{"search_type", kind}, {"keyword", name}, {"page", "1"}, {"page_size", "20"}, {"platform", "pc"}});
        const QJsonValue found = client.get(QStringLiteral("https://api.bilibili.com/x/web-interface/wbi/search/type?") + query, headers).toJsonObject()[u"data"][u"result"];
        for (const QJsonValue &show : found.toArray()) {
            static constexpr Kind kinds[] = {Unknown, Anime, Film, Series, Anime, Series, Unknown, Variety};
            shows << Show{kBilibili, QString::number(show[u"season_id"].toInteger()), plain(show[u"title"].toString()), kinds[qBound(0, show[u"season_type"].toInt(), 7)], {}};
        }
    }
    return shows;
}

QList<Listed> bilibiliEpisodes(Client &client, const QString &id) {
    QList<Listed> all;
    for (const QJsonValue &episode : ask(client, QLatin1String(kSeason), {{"season_id", id}})[u"result"][u"episodes"].toArray()) {
        // the others are previews
        if (episode[u"section_type"].toInt() != 0 || episode[u"badge"].toString() == QStringLiteral("预告")) continue;
        const QString title = episode[u"title"].toString();
        Listed listed;
        listed.id = QStringLiteral("%1 %2 %3").arg(episode[u"cid"].toInteger()).arg(episode[u"aid"].toInteger()).arg(episode[u"duration"].toInteger());
        listed.number = title.toInt();
        listed.name = listed.number > 0 ? episode[u"long_title"].toString() : (title + QLatin1Char(' ') + episode[u"long_title"].toString()).trimmed();
        listed.seconds = int(episode[u"duration"].toInteger() / 1000);
        if (const qint64 at = episode[u"pub_time"].toInteger(); at > 0) listed.day = QDateTime::fromSecsSinceEpoch(at, QTimeZone(8 * 3600)).date();
        all << listed;
    }
    return all;
}

QJsonObject askTencent(Client &client, const char *method, const QJsonObject &asked) {
    static const QMap<QString, QString> headers{{"Content-Type", "application/json"}, {"Origin", "https://v.qq.com"}, {"Referer", "https://v.qq.com/"}};
    Client asker = client;
    return asker.setPostsAsk(true).post(QLatin1String(kTencentApi) + QLatin1String(method), written(asked), headers).toJsonObject()[u"data"].toObject();
}

QList<Show> tencentShows(Client &client, const QString &name) {
    const QJsonObject found = askTencent(client, "videosearch.mobile_search.HttpMobileRecall/MbSearchHttp",
        {{"version", ""}, {"clientType", 1}, {"query", name}, {"pagenum", 0}, {"pagesize", 20}, {"isneedQc", true},
         {"extraInfo", QJsonObject{{"isNewMarkLabel", "1"}, {"multi_terminal_pc", "1"}}}});
    QList<Show> shows;
    QJsonArray lists = found[u"areaBoxList"].toArray();
    lists.prepend(found[u"normalList"]);
    for (const QJsonValue &list : std::as_const(lists))
        for (const QJsonValue &item : list[u"itemList"].toArray()) {
            const QString id = item[u"doc"][u"id"].toString();
            const QJsonValue show = item[u"videoInfo"];
            const Kind kind = kindOf(show[u"typeName"].toString());
            // a clip's id is shorter, and sdp… stands for a show of another site
            if (id.size() < 14 || id.startsWith(QLatin1String("sdp")) || kind == Unknown) continue;
            shows << Show{kTencent, id, plain(show[u"title"].toString()), kind, {}, 0, show[u"year"].toInt()};
        }
    return shows;
}

QList<Listed> tencentEpisodes(Client &client, const QString &id) {
    const auto page = [&client, &id](const QString &context) {
        const QJsonObject asked{{"req_from", "web_vsite"}, {"page_id", "vsite_episode_list"}, {"page_type", "detail_operation"}, {"id_type", "1"},
                                {"page_size", "100"}, {"cid", id}, {"vid", ""}, {"lid", ""}, {"page_num", ""}, {"page_context", context}, {"detail_page_type", "1"}};
        QJsonArray modules;
        for (const QJsonValue &list : askTencent(client, "universal_backend_service.page_server_rpc.PageServer/GetPageData?video_appid=3000010&vplatform=2&vversion_name=8.2.96",
                                                 {{"page_params", asked}, {"has_cache", 1}})[u"module_list_datas"].toArray())
            for (const QJsonValue &module : list[u"module_datas"].toArray()) modules << module;
        return modules;
    };
    QList<QJsonArray> pages{page({})};
    QList<std::function<QJsonArray()>> more;
    for (const QJsonValue &module : std::as_const(pages[0]))
        for (const QJsonValue &tab : QJsonDocument::fromJson(module[u"module_params"][u"tabs"].toString().toUtf8()).array())
            if (!tab[u"selected"].toBool()) more << [page, context = tab[u"page_context"].toString()] { return page(context); };
    pages << together(more);

    QList<Listed> all;
    QSet<QString> seen;
    for (const QJsonArray &modules : std::as_const(pages))
        for (const QJsonValue &module : modules)
            for (const QJsonValue &item : module[u"item_data_lists"][u"item_datas"].toArray()) {
                const QJsonValue episode = item[u"item_params"];
                const QString video = episode[u"vid"].toString(), title = episode[u"title"].toString();
                if (video.isEmpty() || episode[u"is_trailer"].toString() == QLatin1String("1") || seen.contains(video)) continue;
                seen << video;
                const int number = title.toInt();
                all << Listed{video, number > 0 ? QString() : title, number, episode[u"duration"].toString().toInt(), dayOf(episode[u"publish_date"].toString())};
            }
    return all;
}

// its index has Mango TV's shows too, whose own search answers nobody abroad
QList<Show> iqiyiShows(Client &client, const QString &name) {
    static const QRegularExpression collection(QStringLiteral(R"(mgtv\.com/[hb]/(\d+))"));
    QList<Show> shows;
    const QJsonValue found = ask(client, QStringLiteral("https://mesh.if.iqiyi.com/portal/lw/search/homePageV3"),
                                 {{"key", name}, {"current_page", "1"}, {"mode", "1"}, {"source", "input"}, {"version", "13.074.22699"},
                                  {"pageNum", "1"}, {"pageSize", "25"}, {"os", ""}, {"osShortName", "win10"}},
                                 {{"Referer", "https://www.iqiyi.com/"}, {"Origin", "https://www.iqiyi.com"}})[u"data"];
    for (const QJsonValue &block : found[u"templates"].toArray()) {
        // a series, a variety show, a film and a family of series; the others are clips
        if (const int kind = block[u"template"].toInt(); kind != 101 && kind != 102 && kind != 103 && kind != 112) continue;
        QJsonArray albums = block[u"intentAlbumInfos"].toArray();
        albums << block[u"albumInfo"];
        for (const QJsonValue &album : std::as_const(albums)) {
            const QString site = album[u"siteId"].toString(), title = plain(album[u"title"].toString());
            const Kind kind = kindOf(album[u"channel"].toString());
            if (kind == Unknown || title.isEmpty()) continue;
            if (site == QLatin1String("imgo")) {
                if (const auto id = collection.match(album[u"pageUrl"].toString()); id.hasMatch()) shows << Show{kMango, id.captured(1), title, kind, {}, 0, album[u"year"][u"value"].toString().toInt()};
                continue;
            }
            const qint64 id = album[u"qipuId"].toInteger();
            if (site != QLatin1String("iqiyi") || id <= 0) continue;
            Show show{kIqiyi, QString::number(id), title, kind, {}, 0, album[u"year"][u"value"].toString().toInt()};
            QStringList years;
            for (const QJsonValue &video : album[u"videos"].toArray()) {
                Listed listed;
                listed.seconds = int(video[u"duration"].toInteger() / 1000);
                listed.id = QString::number(video[u"qipuId"].toInteger());
                if (kind == Variety) {
                    listed.name = video[u"title"].toString();
                    listed.day = QDate::fromString(QString::number(video[u"year"].toInteger()), QStringLiteral("yyyyMMdd"));
                    if (const QString year = QString::number(listed.day.year()); listed.day.isValid() && !years.contains(year)) years << year;
                } else {
                    listed.name = video[u"subtitle"].toString();
                    listed.number = video[u"number"].toString().toInt();
                }
                show.episodes << listed;
            }
            // its list of issues is asked for by the year
            if (!years.isEmpty()) show.id += QLatin1Char(' ') + years.join(QLatin1Char(','));
            if (const int seconds = int(album[u"duration"].toInteger() / 1000); kind == Film && seconds > 0)
                show.episodes = {{QString::number(id), {}, 0, seconds, {}}};
            shows << show;
        }
    }
    return shows;
}

QList<Listed> iqiyiEpisodes(Client &client, const QString &id) {
    const QString album = id.section(QLatin1Char(' '), 0, 0);
    QString years = id.section(QLatin1Char(' '), 1);
    // a show picked last year goes on in this one
    if (const QString now = QString::number(QDate::currentDate().year()); !years.isEmpty() && !years.contains(now)) years += QLatin1Char(',') + now;
    QJsonArray items;
    if (!years.isEmpty()) {
        const QJsonObject lists = ask(client, QStringLiteral("https://pcw-api.iqiyi.com/album/source/svlistinfo"),
                                      {{"cid", "6"}, {"sourceid", album}, {"timelist", years}})[u"data"].toObject();
        for (const QJsonValue &list : lists) for (const QJsonValue &item : list.toArray()) items << item;
    } else {
        for (int page = 1; page < 20 && !client.isCancelled(); ++page) {
            const QJsonValue list = ask(client, QStringLiteral("https://pcw-api.iqiyi.com/albums/album/avlistinfo"),
                                        {{"aid", album}, {"page", QString::number(page)}, {"size", "200"}})[u"data"];
            for (const QJsonValue &item : list[u"epsodelist"].toArray()) items << item;
            if (!list[u"hasMore"].toBool()) break;
        }
    }
    QList<Listed> all;
    if (items.isEmpty() && years.isEmpty()) {
        // a film is its own only episode
        const int seconds = ask(client, QStringLiteral("https://pcw-api.iqiyi.com/video/video/baseinfo/") + album)[u"data"][u"durationSec"].toInt();
        if (seconds > 0) all << Listed{album, {}, 0, seconds, {}};
    }
    for (const QJsonValue &item : std::as_const(items)) {
        // the others are previews
        if (item[u"contentType"].toInt() != 1) continue;
        const int seconds = secondsOf(item[u"duration"].toString());
        all << Listed{QString::number(item[u"tvId"].toInteger()), item[years.isEmpty() ? u"subtitle" : u"name"].toString(),
                      years.isEmpty() ? item[u"order"].toInt() : 0, seconds, dayOf(item[u"period"].toString())};
    }
    return all;
}

QList<Show> youkuShows(Client &client, const QString &name) {
    QList<Show> shows;
    for (const QJsonValue &block : ask(client, QStringLiteral("https://search.youku.com/api/search"),
                                       {{"keyword", name}, {"site", "1"}, {"categories", "0"}, {"ftype", "0"}, {"ob", "0"}, {"pg", "1"}},
                                       {{"Referer", "https://www.youku.com/"}})[u"pageComponentList"].toArray()) {
        const QJsonValue show = block[u"commonData"];
        const Kind kind = kindOf(show[u"feature"].toString());
        // the shows of other platforms stand there without their episodes
        if (show[u"isYouku"].toInt() != 1 || kind == Unknown) continue;
        // 2024 · 动漫
        shows << Show{kYouku, show[u"showId"].toString(), plain(show[u"titleDTO"][u"displayName"].toString()), kind, {}, 0, show[u"feature"].toString().left(4).toInt()};
    }
    return shows;
}

QList<Listed> youkuEpisodes(Client &client, const QString &id) {
    QList<Listed> all;
    for (const QJsonValue &episode : ask(client, QStringLiteral("https://search.youku.com/api/search"), {{"appScene", "show_episode"}, {"showIds", id}},
                                         {{"Referer", "https://www.youku.com/"}})[u"serisesList"].toArray()) {
        if (episode[u"iconCorner"][u"tagText"].toString() == QStringLiteral("预告")) continue;
        const QString shown = episode[u"displayName"].toString();
        const int number = shown.toInt(), seconds = episode[u"seconds"].toString().toInt();
        all << Listed{episode[u"videoId"].toString(), number > 0 ? QString() : shown, number, seconds,
                      dayOf(episode[u"stripeBottom"].toString())};
    }
    return all;
}

QList<Show> mangoShows(Client &client, const QString &name) {
    static const QRegularExpression collection(QStringLiteral(R"(/[hb]/(\d+))"));
    QList<Show> shows;
    for (const QJsonValue &one : ask(client, QStringLiteral("https://mobileso.bz.mgtv.com/pc/suggest/v1"), {{"q", name}},
                                     {{"Referer", "https://www.mgtv.com/"}})[u"data"][u"suggest"].toArray()) {
        const QString id = one[u"cid"].toInt() > 0 ? QString::number(one[u"cid"].toInt()) : collection.match(one[u"url"].toString()).captured(1);
        if (!id.isEmpty()) shows << Show{kMango, id, plain(one[u"title"].toString()), Unknown, {}};
    }
    return shows;
}

QList<Listed> mangoEpisodes(Client &client, const QString &id) {
    static const QRegularExpression numbered(QStringLiteral(R"(^第\s*\d+\s*集)"));
    const auto page = [&client, &id](int number) {
        return ask(client, QStringLiteral("https://pcweb.api.mgtv.com/episode/list"),
                   {{"_support", "10000000"}, {"collection_id", id}, {"page", QString::number(number)}, {"size", "50"}})[u"data"].toObject();
    };
    QList<QJsonObject> pages{page(1)};
    QList<std::function<QJsonObject()>> more;
    for (int number = 2; number <= pages[0][u"total_page"].toInt(); ++number) more << [page, number] { return page(number); };
    pages << together(more);
    QList<Listed> all;
    for (const QJsonObject &one : std::as_const(pages))
        for (const QJsonValue &episode : one[u"list"].toArray()) {
            // the others are previews and clips
            if (episode[u"isIntact"].toString() != QLatin1String("1")) continue;
            const QString corner = episode[u"t4"].toString();
            const int seconds = secondsOf(episode[u"time"].toString());
            all << Listed{id + QLatin1Char(' ') + episode[u"video_id"].toString(), episode[u"t2"].toString(),
                          numbered.match(corner).hasMatch() ? episode[u"t1"].toString().toInt() : 0, seconds,
                          dayOf(dayOf(corner).isValid() ? corner : episode[u"ts"].toString())};
        }
    return all;
}

// Douyin and Sohu, whose own searches are closed; an id is the kind and the place
QList<Show> listedShows(Client &client, const QString &name, const QString &site) {
    static constexpr Kind kinds[] = {Unknown, Film, Series, Variety, Anime};
    const QList<Show> all = remembered<Show>(client, QStringLiteral("360?") + name, [&] {
        QList<Show> shows;
        for (const QJsonValue &row : ask(client, QStringLiteral("https://api.so.360kan.com/index"), {{"force_v", "1"}, {"kw", name}, {"pageno", "1"}})
                                         [u"data"][u"longData"][u"rows"].toArray()) {
            const QString cat = row[u"cat_id"].toVariant().toString(), title = plain(row[u"titleTxt"].toString());
            const Kind kind = kinds[qBound(0, cat.toInt(), 4)];
            const auto linkTo = [&row](const QString &where) {
                const QJsonValue link = row[u"playlinks"][where];
                return QUrl(link.isArray() ? link[0][u"url"].toString() : link.toString()).adjusted(QUrl::RemoveQuery);
            };
            if (const QUrl link = linkTo(kSohu); link.isValid() && !link.isEmpty()) shows << Show{kSohu, cat + QLatin1Char(' ') + link.toString(), title, kind, {}};
            if (const QUrl link = linkTo(kDouyin); link.isValid() && !link.isEmpty() && kind != Variety && kind != Unknown)
                shows << Show{kDouyin, cat + QLatin1Char(' ') + (kind == Film ? link.fileName() : row[u"en_id"].toString()), title, kind, {}};
        }
        return shows;
    });
    QList<Show> there;
    for (const Show &show : all) if (show.site == site) there << show;
    return there;
}

QList<Show> douyinShows(Client &client, const QString &name) { return listedShows(client, name, kDouyin); }
QList<Show> sohuShows(Client &client, const QString &name) { return listedShows(client, name, kSohu); }

QList<Listed> douyinEpisodes(Client &client, const QString &id) {
    const QString cat = id.section(QLatin1Char(' '), 0, 0), show = id.section(QLatin1Char(' '), 1);
    if (cat == QLatin1String("1")) return {{show, {}, 0, 0, {}}};
    QList<Listed> all;
    for (const QJsonValue &episode : ask(client, QStringLiteral("https://api.web.360kan.com/v1/detail"), {{"cat", cat}, {"id", show}, {"site", kDouyin}, {"start", "1"}, {"end", "1000"}})
                                         [u"data"][u"allepidetail"][kDouyin].toArray())
        if (const QString video = QUrl(episode[u"url"].toString()).fileName(); !video.isEmpty()) all << Listed{video, {}, episode[u"playlink_num"].toString().toInt(), 0, {}};
    return all;
}

QList<Listed> sohuEpisodes(Client &client, const QString &id) {
    static const QRegularExpression list(QStringLiteral(R"(playlistId\s*=\s*"?(\d+))"));
    const bool variety = id.startsWith(QLatin1Char('3'));
    const QString album = list.match(client.get(id.section(QLatin1Char(' '), 1)).body).captured(1);
    if (album.isEmpty()) return {};
    const QByteArray answer = client.getBytes(QStringLiteral("https://pl.hd.sohu.com/videolist"), {{"Referer", "https://tv.sohu.com/"}}, {{"playlistid", album}}).bytes;
    QList<Listed> all;
    for (const QJsonValue &episode : QJsonDocument::fromJson(QString(QStringDecoder("GB18030")(answer)).toUtf8())[u"videos"].toArray()) {
        const int seconds = int(episode[u"playLength"].toDouble());
        all << Listed{QString::number(episode[u"vid"].toInteger()) + QLatin1Char(' ') + album, episode[variety ? u"showName" : u"subName"].toString(),
                      variety ? 0 : episode[u"order"].toString().toInt(), seconds, dayOf(episode[u"publishTime"].toString())};
    }
    return all;
}

QList<Show> letvShows(Client &client, const QString &name) {
    static const QRegularExpression found(QStringLiteral(R"re(data-info="\{pid:'(\d+)'[^"]*?keyWord:'([^']*?)(?:\d{4})?(电视剧|电影|动漫|综艺)')re"));
    QList<Show> shows;
    for (const auto &match : found.globalMatch(client.get(QStringLiteral("https://so.le.com/s"), {}, {{"wd", name}}).body))
        shows << Show{kLetv, match.captured(1), match.captured(2), kindOf(match.captured(3)), {}};
    return shows;
}

QList<Listed> letvEpisodes(Client &client, const QString &id) {
    QList<Listed> all;
    for (int page = 1, total = 1; (page - 1) * 50 < total && !client.isCancelled(); ++page) {
        const QJsonValue list = ask(client, QStringLiteral("https://d-api-m.le.com/detail/episode"),
                                    {{"pid", id}, {"platform", "pc"}, {"page", QString::number(page)}, {"pagesize", "50"}, {"type", "episode"}})[u"data"];
        total = list[u"total"].toVariant().toInt();
        for (const QJsonValue &episode : list[u"list"].toArray()) {
            const int seconds = episode[u"duration"].toVariant().toInt();
            if (episode[u"isyugao"].toInt() == 0)
                all << Listed{QString::number(episode[u"vid"].toInteger()), episode[u"sub_title"].toString(), episode[u"episode"].toString().toInt(), seconds, {}};
        }
    }
    return all;
}

QList<Show> acfunShows(Client &client, const QString &name) {
    QList<Show> shows;
    for (const QJsonValue &show : ask(client, QStringLiteral("https://www.acfun.cn/rest/pc-direct/search/bgm"), {{"keyword", name}, {"pCursor", "1"}},
                                      {{"Referer", "https://www.acfun.cn/"}})[u"bgmList"].toArray())
        shows << Show{kAcfun, QString::number(show[u"bgmId"].toInteger()), plain(show[u"bgmTitle"].toString()), Anime, {}};
    return shows;
}

QList<Listed> acfunEpisodes(Client &client, const QString &id) {
    static const QRegularExpression list(QStringLiteral(R"(window\.bangumiList\s*=\s*(\{.*?\});)"), QRegularExpression::DotMatchesEverythingOption),
        numbered(QStringLiteral(R"(^第\s*(\d+)\s*[话話集])"));
    QList<Listed> all;
    const QString page = client.get(QStringLiteral("https://www.acfun.cn/bangumi/aa") + id).body;
    for (const QJsonValue &episode : QJsonDocument::fromJson(list.match(page).captured(1).toUtf8())[u"items"].toArray()) {
        const QString label = episode[u"episodeName"].toString(), title = episode[u"title"].toString();
        const int number = numbered.match(label).captured(1).toInt();
        all << Listed{QString::number(episode[u"videoId"].toInteger()), number > 0 ? title : (label + QLatin1Char(' ') + title).trimmed(), number, 0, {}};
    }
    return all;
}

// knows English, Japanese and Traditional Chinese names, and answers a Simplified one with nothing
QList<Show> gamerShows(Client &client, const QString &name) {
    static const QRegularExpression film(QStringLiteral("劇場版|剧场版|電影|电影"));
    QList<Show> shows;
    for (const QJsonValue &show : ask(client, QStringLiteral("https://api.gamer.com.tw/mobile_app/anime/v1/search.php"), {{"kw", name}})[u"anime"].toArray()) {
        const QString title = show[u"title"].toString();
        // one that just began has a single episode as well
        const Kind kind = title.contains(film) ? Film : show[u"info"].toString().contains(QStringLiteral("共 1 集")) ? Unknown : Anime;
        shows << Show{kGamer, QString::number(show[u"video_sn"].toInteger()), title, kind, {}, show[u"acg_sn"].toInt()};
    }
    return shows;
}

QList<Listed> gamerEpisodes(Client &client, const QString &id) {
    const QJsonValue rows = ask(client, QStringLiteral("https://api.gamer.com.tw/anime/v1/video.php"), {{"videoSn", id}})[u"data"][u"anime"][u"episodes"];
    QList<Listed> all;
    // episodes, a film, specials; the kinds after them are dubbed
    for (const QString &kind : {QStringLiteral("0"), QStringLiteral("1"), QStringLiteral("2")})
        for (const QJsonValue &episode : (rows.isArray() ? rows[kind.toInt()] : rows[kind]).toArray()) {
            const int number = episode[u"episode"].toVariant().toInt();
            const bool special = kind == QLatin1String("2");
            all << Listed{QString::number(episode[u"videoSn"].toInteger()), special ? QStringLiteral("特別篇 %1").arg(number) : QString(), special ? 0 : number, 0, {}};
        }
    return all;
}

// the liveliest first, as their finds stand in the list
struct Platform {
    QString site;
    QList<Show> (*shows)(Client &, const QString &name);
    QList<Listed> (*episodes)(Client &, const QString &id);
};
const QList<Platform> &platforms() {
    static const QList<Platform> all{{kBilibili, bilibiliShows, bilibiliEpisodes}, {kTencent, tencentShows, tencentEpisodes},
                                     {kIqiyi, iqiyiShows, iqiyiEpisodes}, {kYouku, youkuShows, youkuEpisodes}, {kMango, mangoShows, mangoEpisodes},
                                     {kGamer, gamerShows, gamerEpisodes}, {kAcfun, acfunShows, acfunEpisodes}, {kDouyin, douyinShows, douyinEpisodes},
                                     {kSohu, sohuShows, sohuEpisodes}, {kLetv, letvShows, letvEpisodes}};
    return all;
}

// number is the one asked for, whose list serves for hours once it has it
QList<Listed> episodesOf(Client &client, const QString &from, int number = 0) {
    const QString site = from.section(QLatin1Char(' '), 0, 0), id = from.section(QLatin1Char(' '), 1);
    if (id.isEmpty()) return {};
    for (const Platform &platform : platforms())
        if (platform.site == site) return remembered<Listed>(client, from, [&] { return platform.episodes(client, id); }, [number](const QList<Listed> &all) {
            return number > 0 && std::any_of(all.cbegin(), all.cend(), [number](const Listed &one) { return one.number == number; });
        });
    return {};
}

struct Issue {
    bool    extra = false;
    // 0 for the pilot, -1 where the title has none; an extra's is the issue it belongs to
    int     number = -1;
    // 上, 中 or 下, or 一, 二, 三 and on
    QString part;
    // what an extra is, as 加更, or what it calls itself
    QString kind;
    bool    usual = false;
};

Issue issueOf(const QString &title) {
    static const QRegularExpression counted(QStringLiteral(R"((?:第\s*(\d{1,3}|[零〇一二两三四五六七八九十百]+)\s*[期案]|先导片)\s*[(（]?\s*([上中下一二三四五六1-6]?)(?![\d零〇一二两三四五六七八九十]*[人位大组])(?:\s*[)）])?(?:\s*[集篇](?![\p{L}\d]))?)")),
        halved(QStringLiteral("(?<=期)\\s*[:：]\\s*([上中下])\\s*(?=[:：])")), half(QStringLiteral("([上中下])[集篇]?$")), clause(QStringLiteral("[:：|｜·].*$")), unsaid(QStringLiteral(R"([\d\s()（）]|[版篇]$)"));
    static const QStringList kinds[] = {
        {QStringLiteral("加更")}, {QStringLiteral("纯享")}, {QStringLiteral("花絮"), QStringLiteral("幕后")}, {QStringLiteral("彩蛋")},
        {QStringLiteral("抢鲜"), QStringLiteral("抢先")}, {QStringLiteral("会员"), QStringLiteral("精编")}, {QStringLiteral("沉浸")},
        {QStringLiteral("回顾"), QStringLiteral("特辑"), QStringLiteral("合集")}};
    static const QString digits = QStringLiteral("一二三四五六");
    Issue issue;
    // what follows a colon is the issue's own title
    QString said = title.simplified();
    // 第10期 : 下：… has its half behind a colon
    said.replace(halved, QStringLiteral("\\1")).remove(clause);
    if (const auto match = counted.match(said); match.hasMatch()) {
        issue.number = match.captured(1).isEmpty() ? 0 : VarietyTitle::countOf(match.captured(1));
        issue.part = match.captured(2);
        if (const int digit = issue.part.toInt(); digit > 0) issue.part = digits.at(digit - 1);
        const QString after = said.mid(match.capturedEnd());
        // 第10期 民族声乐交锋 and 第10期(四)冠亚之争 are issues; 第10期 加更 and 第10期纯享 are extras
        issue.extra = match.capturedStart() > 0 || !(after.isEmpty() || after.front().isSpace() || match.capturedView().trimmed().endsWith(u')'));
        if (issue.extra) said.remove(match.capturedStart(), match.capturedLength());
        else said = after.trimmed().section(QLatin1Char(' '), 0, 0);
    } else {
        issue.extra = true;
        said = said.section(QLatin1Char(' '), 0, 0);
    }
    if (const auto match = half.match(said); issue.part.isEmpty() && match.hasMatch()) issue.part = match.captured(1);
    for (const QStringList &words : kinds)
        if (std::any_of(words.cbegin(), words.cend(), [&said](const QString &word) { return said.contains(word); })) {
            issue.kind = words.first();
            issue.extra = issue.usual = true;
            return issue;
        }
    if (issue.extra) issue.kind = bare(said.remove(unsaid));
    return issue;
}

struct Place {
    int  at = -1;
    bool sure = false;
};

bool alike(int seconds, const Wanted &video, int slack) {
    return seconds > 0 && video.seconds > 0 && std::abs(seconds - video.seconds) <= slack;
}

// 高糖纯享1224 tells its day without the year
QDate dayWithin(const QString &label, const QDate &around) {
    static const QRegularExpression day(QStringLiteral(R"((?<!\d)([01]\d)([0-3]\d)(?!\d))"));
    const auto match = day.match(label);
    return match.hasMatch() ? QDate(around.year(), match.captured(1).toInt(), match.captured(2).toInt()) : QDate();
}

// all is the kind of every row in a show made of one kind of extra
Place placeOfIssue(const QList<Listed> &episodes, const Wanted &video, const QString &all, bool untimed) {
    Issue wanted = issueOf(video.variety.label);
    wanted.extra = video.variety.extra;
    if (video.variety.issue >= 0) wanted.number = video.variety.issue;
    if (!video.variety.part.isEmpty()) wanted.part = video.variety.part;
    static const QString halves = QStringLiteral("上中下");
    // extras go by the issue before them, so all are gone through by their days
    QList<int> order(episodes.size());
    std::iota(order.begin(), order.end(), 0);
    std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return episodes[a].day < episodes[b].day; });
    Place best;
    int most = 1, before = -1;
    for (const int i : std::as_const(order)) {
        const Listed &episode = episodes[i];
        Issue issue = issueOf(episode.name);
        if (episode.number > 0) issue = {false, episode.number, {}, {}, false};
        if (!issue.extra) before = issue.number;
        if (!all.isEmpty()) {
            issue.extra = issue.usual = true;
            issue.kind = all;
        }
        const QDate asked = video.variety.date.isValid() || !episode.day.isValid() ? video.variety.date : dayWithin(video.variety.label, episode.day);
        const bool dated = asked.isValid() && episode.day.isValid();
        const int days = dated ? int(std::abs(episode.day.daysTo(asked))) : 0;
        const bool exact = alike(episode.seconds, video, kExact) && video.seconds > 600;
        const bool same = issue.extra == wanted.extra
            && (!wanted.extra || (!wanted.kind.isEmpty() && !issue.kind.isEmpty() && (issue.kind.contains(wanted.kind) || wanted.kind.contains(issue.kind))));
        // a platform can give an issue nothing but its title and day
        const bool untold = !wanted.extra && issue.extra && !issue.usual && issue.number < 0 && dated && days == 0;
        if (!same && !untold && !exact) continue;
        int score = same ? 0 : -2;
        if (dated) score += days == 0 ? 4 : days == 1 ? 3 : days <= 3 ? 1 : -4;
        // an extra can bear a count of its own kind instead, so its number alone never rules it out
        bool counted = false;
        if (wanted.number >= 0 && issue.number >= 0) counted = issue.number == wanted.number;
        else if (wanted.number >= 0 && issue.extra) counted = before == wanted.number;
        if (wanted.number >= 0 && (issue.number >= 0 || issue.extra)) score += counted ? 4 : issue.extra ? -2 : -6;
        if (!wanted.part.isEmpty() && !issue.part.isEmpty() && halves.contains(wanted.part) == halves.contains(issue.part)) score += wanted.part == issue.part ? 2 : -6;
        if (episode.seconds > 0 && video.seconds > 0) score += alike(episode.seconds, video, kExact) ? 5 : alike(episode.seconds, video, kSlack) ? 2 : -3;
        // among one day's rows the issue is the longest
        if (score < most || (score == most && (best.at < 0 || episode.seconds <= episodes[best.at].seconds))) continue;
        most = score;
        best = {i, exact || (same && (alike(episode.seconds, video, kSlack) || (untimed && video.seconds > 0)) && (counted || (dated && days <= 1)))};
    }
    return best;
}

// untimed means the platform tells no length, so its comments tell it later
Place placeOf(const QList<Listed> &episodes, const Wanted &video, Kind kind, const QString &all = {}, bool untimed = false) {
    if (video.variety.variety) return placeOfIssue(episodes, video, all, untimed);
    const auto at = [&episodes](int number) {
        for (int i = 0; i < episodes.size(); ++i) if (episodes[i].number == number) return i;
        return -1;
    };
    const int asked = video.hints.episode;
    if (asked <= 0) {
        if (kind != Film && std::count_if(episodes.cbegin(), episodes.cend(), [](const Listed &one) { return one.number > 0; }) > 1) return {};
        if (kind == Series || kind == Variety || kind == Anime) return {};
        int longest = episodes.isEmpty() ? -1 : 0;
        for (int i = 1; i < episodes.size(); ++i) if (episodes[i].seconds > episodes[longest].seconds) longest = i;
        return {longest, longest >= 0 && (alike(episodes[longest].seconds, video, kSlack) || (untimed && kind == Film && video.seconds > 0))};
    }
    int lowest = 0, count = 0;
    for (const Listed &episode : episodes) {
        if (episode.number <= 0) continue;
        lowest = lowest == 0 ? episode.number : qMin(lowest, episode.number);
        ++count;
    }
    const int known = video.last > 0 ? video.last - video.first + 1 : 0;
    int found = at(asked);
    // one of the two counts on from the season before
    if (video.first > 1 && lowest == 1 && count == known) found = at(asked - video.first + 1);
    else if (lowest > 1 && asked < lowest && known > 0 && count >= known) found = at(lowest + asked - video.first);
    if (found < 0) return {};
    // a drama in another number of episodes is another cut, unless the length is the very same
    const bool cut = kind != Anime && known > 0 && count != known;
    if (untimed) return {found, video.seconds > 0 && known > 1 && count == known};
    return {found, alike(episodes[found].seconds, video, cut ? kExact : kSlack)};
}

// jobs that run at once and can add to themselves
class Crew {
public:
    ~Crew() { while (!restFor(QDeadlineTimer(QDeadlineTimer::Forever))) {} }
    void add(std::function<void()> job) {
        {
            const QMutexLocker lock(&m_mutex);
            ++m_open;
        }
        askers().start([this, job = std::move(job)] {
            try {
                job();
            } catch (const std::exception &e) {
                logWarn() << "Danmaku" << "a search failed:" << e.what();
            }
            const QMutexLocker lock(&m_mutex);
            --m_open;
            m_ended.wakeAll();
        });
    }
    // waits until another job ends, and returns whether none is left
    bool restFor(QDeadlineTimer until) {
        const QMutexLocker lock(&m_mutex);
        if (m_open > 0) m_ended.wait(&m_mutex, until);
        return m_open == 0;
    }

private:
    QMutex m_mutex;
    QWaitCondition m_ended;
    int m_open = 0;
};

class Search {
public:
    Search(const Client &client, const Wanted &video, DanmakuFind::Tell tell, const QStringList &only = {})
        : m_cancel(client.cancelToken()), m_video(video), m_tell(std::move(tell)), m_only(only), m_year(video.year) {
        for (const QString &name : {video.hints.show, video.native}) if (chinese(name)) askFor(name, 0);
        m_crew.add([this] { askByNumber(); });
    }
    bool finished(int ms) { return m_crew.restFor(QDeadlineTimer(ms)); }
    QList<Episode> found() const {
        const QMutexLocker lock(&m_mutex);
        return m_found;
    }
    QStringList silent() const {
        const QMutexLocker lock(&m_mutex);
        return m_silent;
    }

private:
    Client client() const {
        Client own(m_cancel);
        own.setBypassEnabled(false).setTimeout(kPatienceMs);
        return own;
    }

    void askByNumber() {
        Client own = client();
        const QList<Known> all = animeOf(own, m_video);
        if (m_year == 0 && all.size() == 1 && all[0].sure) m_year = all[0].anime.year;
        for (const Known &known : all) {
            const int before = !m_video.hints.tmdb.isEmpty() && known.anime.tmdb == m_video.hints.tmdb ? known.anime.first - 1 : 0;
            for (const QString &page : known.anime.bilibili) if (asks(kBilibili)) m_crew.add([this, page, known, before] {
                Client own = client();
                const QJsonValue media = ask(own, QStringLiteral("https://api.bilibili.com/pgc/review/user"), {{"media_id", page}})[u"result"][u"media"];
                if (const qint64 season = media[u"season_id"].toInteger(); season > 0)
                    lookInto({kBilibili, QString::number(season), media[u"title"].toString(known.anime.chinese), Anime, {}}, known.sure ? 0 : 1, before);
            });
            if (!known.anime.chinese.isEmpty()) askFor(known.anime.chinese, before);
        }
        if (asks(kGamer)) m_crew.add([this, all] { askGamer(all); });
        // only Bangumi may know its Chinese name, and it cannot say how sure that is
        if (all.isEmpty() && m_video.byHand && !chinese(m_video.hints.show))
            for (const QJsonValue &one : ask(own, QStringLiteral("https://api.bgm.tv/search/subject/") + QString::fromLatin1(QUrl::toPercentEncoding(m_video.hints.show)),
                                             {{"responseGroup", "small"}, {"max_results", "6"}})[u"list"].toArray())
                if (const int type = one[u"type"].toInt(); (type == 2 || type == 6) && chinese(one[u"name_cn"].toString())) askFor(one[u"name_cn"].toString(), 0);
    }

    // by the anime's number there, then for whatever its own search finds for the user's words
    void askGamer(const QList<Known> &all) {
        Client own = client();
        const auto shows = [&own](const QString &name) { return remembered<Show>(own, kGamer + QLatin1Char('?') + name, [&] { return gamerShows(own, name); }); };
        for (const Known &known : all) {
            if (known.anime.gamer == 0) continue;
            const int before = !m_video.hints.tmdb.isEmpty() && known.anime.tmdb == m_video.hints.tmdb ? known.anime.first - 1 : 0;
            for (const QString &name : known.anime.formal) {
                const QList<Show> found = shows(name);
                const auto it = std::find_if(found.cbegin(), found.cend(), [&](const Show &show) { return show.listed == known.anime.gamer; });
                if (it == found.cend()) continue;
                lookInto(*it, known.sure ? 0 : 1, before);
                break;
            }
        }
        if (m_video.byHand && !chinese(m_video.hints.show))
            for (const Show &show : shows(m_video.hints.show).mid(0, 6)) lookInto(show, 2, 0);
        if (!own.lastError().isEmpty() && !own.isCancelled()) hush(kGamer);
    }

    bool asks(const QString &site) const { return m_only.isEmpty() || m_only.contains(site); }

    void hush(const QString &site) {
        const QMutexLocker lock(&m_mutex);
        if (!m_silent.contains(site)) m_silent << site;
    }

    // before is how many of the video's episodes precede the first of that name
    void askFor(const QString &title, int before) {
        const QString name = withoutDub(title);
        const Named wanted = named(name, m_video.hints.season);
        {
            const QMutexLocker lock(&m_mutex);
            const QString key = m_video.byHand ? wanted.show : wanted.show + QString::number(wanted.season);
            if (m_asked.contains(key) || m_asked.size() == 3) return;
            m_asked << key;
        }
        for (const Platform &platform : platforms()) if (asks(platform.site)) m_crew.add([this, platform, name, wanted, before] {
            Client own = client();
            const auto shows = [&](const QString &text) {
                return remembered<Show>(own, platform.site + QLatin1Char('?') + text, [&] { return platform.shows(own, text); });
            };
            const auto apart = [&wanted](const Show &show) {
                const Named other = named(show.title);
                return other == wanted ? 0 : other.show == wanted.show ? 1 : !other.show.contains(wanted.show) ? 4 : isRunOf(other.show, wanted.show) ? 2 : 3;
            };
            QList<Show> all;
            QString refused;
            try {
                all = shows(name);
                // a platform can know the show and not that season of it
                if (wanted.show != bare(name) && (!all.isEmpty() || own.lastError().isEmpty() || own.lastStatus() > 0) && std::none_of(all.cbegin(), all.cend(), [&](const Show &show) { return apart(show) == 0; })) all << shows(wanted.show);
                refused = own.lastError();
            } catch (const std::exception &e) {
                refused = QString::fromUtf8(e.what());
            }
            if (all.isEmpty() && !refused.isEmpty() && !own.isCancelled()) hush(platform.site);
            std::stable_sort(all.begin(), all.end(), [&](const Show &a, const Show &b) { return apart(a) < apart(b); });
            int left = m_video.byHand ? 6 : 3, longer = 0;
            for (const Show &show : std::as_const(all)) {
                const int distance = apart(show);
                if ((distance == 2 || distance == 3) && !kindIn(show.title).isEmpty()) {
                    m_crew.add([this, show, distance, before] { lookInto(show, distance, before); });
                    continue;
                }
                // unasked, a longer name is taken only where the plain one is not there
                if (distance == 4 || (!m_video.byHand && ((distance == 1 && !m_video.variety.variety) || (distance >= 2 && left < 3))) || (distance == 3 && ++longer > 3)) break;
                if (left-- == 0) break;
                m_crew.add([this, show, distance, before] { lookInto(show, distance, before); });
            }
        });
    }

    // what the video is an extra of, where a show there is made of nothing else, as 后会友期 沉浸版
    QString kindIn(const QString &show) const {
        if (!m_video.variety.variety || !m_video.variety.extra) return {};
        const QString kind = issueOf(m_video.variety.label).kind;
        return !kind.isEmpty() && show.contains(kind) && !m_video.hints.show.contains(kind) ? kind : QString();
    }

    // how many years lie between the two, where both tell
    int yearsTo(const Show &show) const {
        const int year = m_year;
        return m_video.variety.variety || year == 0 || show.year == 0 ? 0 : std::abs(show.year - year);
    }
    // TMDB calls an anime a series
    bool isOtherKind(const Show &show) const {
        return (m_video.kind == ShowData::Anime && (show.kind == Series || show.kind == Variety))
            || (m_video.kind == ShowData::TvSeries && m_video.hints.tmdb.isEmpty() && show.kind == Anime);
    }

    // distance: 0 the same name, 1 another season, 2 another run of the show, 3 a longer name
    void lookInto(const Show &show, int distance, int before) {
        const QString from = show.site + QLatin1Char(' ') + show.id;
        {
            const QMutexLocker lock(&m_mutex);
            if (m_seen.contains(from)) return;
            m_seen << from;
        }
        // an issue is no episode of a drama, and a film is no show
        const bool issue = m_video.variety.variety, film = !issue && m_video.hints.episode <= 0;
        const bool other = show.kind != Unknown && ((show.kind != Variety && issue) || (show.kind == Film) != film);
        if (other && (issue || !m_video.byHand)) return;
        Client own = client();
        const QList<Listed> episodes = !show.episodes.isEmpty() ? show.episodes : episodesOf(own, from, issue ? 0 : m_video.hints.episode);
        if (episodes.isEmpty()) {
            if (distance < 2 && !own.lastError().isEmpty() && !own.isCancelled()) hush(show.site);
            return;
        }
        Wanted video = m_video;
        if (before > 0) {
            video.hints.episode -= before;
            video.first = 1;
            video.last = 0;
        }
        // some sites count a variety show's issues as episodes
        if (show.kind == Variety && !issue && !film) {
            video.variety.variety = true;
            video.variety.issue = video.hints.episode;
        }
        const QString all = distance >= 2 ? kindIn(show.title) : QString();
        const bool alone = show.kind == Film || episodes.size() == 1;
        const Place place = other && !alone ? Place() : placeOf(episodes, video, show.kind, all, show.site == kDouyin || show.site == kAcfun || show.site == kGamer);
        if (place.at < 0 && (!m_video.byHand || alone)) return;
        Episode episode = place.at < 0 ? Episode() : rowOf(show.site, episodes, place.at);
        episode.site = show.site;
        episode.show = show.title;
        const bool exact = alike(episode.seconds, m_video, kExact), close = alike(episode.seconds, m_video, kSlack);
        // remakes share their name, their numbers and nearly their length
        const bool doubtful = !exact && (close ? yearsTo(show) > 4 : isOtherKind(show) || yearsTo(show) > 1);
        // a longer name is the same show only with the very same length
        episode.fits = place.sure && !doubtful && (distance == 0 || !all.isEmpty() || ((distance >= 2 || issue) && exact));
        const auto apart = [this](const Listed &one) { return one.seconds > 0 && !alike(one.seconds, m_video, roomOf(m_video.seconds)); };
        // a film not out there yet has its trailers alone
        static const QRegularExpression clip(QStringLiteral("预告|告片|花絮|特辑|定档"));
        const bool trailer = film && episode.seconds == 0 && clip.match(episode.name).hasMatch();
        const bool another = trailer || (m_video.seconds > 0 && (place.at < 0 ? std::all_of(episodes.cbegin(), episodes.cend(), apart) : apart(episodes[place.at])));
        episode.stray = !episode.fits && !exact && (another || (doubtful && !close) || (distance == 3 && all.isEmpty()));
        episode.from = from;
        episode.alone = alone;
        const int site = int(std::distance(platforms().cbegin(), std::find_if(platforms().cbegin(), platforms().cend(), [&](const Platform &one) { return one.site == show.site; })));
        // comments lie right over a copy of the very file they were written for
        episode.place = (episode.fits ? (exact ? 0 : 1) : 2 + distance * 2 + (place.at < 0 ? 1 : 0)) * 16 + site + (episode.stray ? kStray : 0);
        {
            const QMutexLocker lock(&m_mutex);
            m_found.insert(std::upper_bound(m_found.begin(), m_found.end(), episode, [](const Episode &a, const Episode &b) { return a.place < b.place; }), episode);
        }
        if (m_tell) m_tell(episode);
    }

public:
    static Episode rowOf(const QString &site, const QList<Listed> &episodes, int at) {
        const Listed &listed = episodes[at];
        Episode episode;
        episode.site = site;
        episode.id = listed.id;
        episode.name = listed.number <= 0 ? listed.name : QObject::tr("Episode %1").arg(listed.number)
                                                              + (listed.name.isEmpty() ? QString() : QStringLiteral(" · ") + listed.name);
        episode.number = listed.number > 0 ? listed.number : at + 1;
        episode.seconds = listed.seconds;
        return episode;
    }

private:
    CancelToken m_cancel;
    Wanted m_video;
    DanmakuFind::Tell m_tell;
    QStringList m_only;
    std::atomic<int> m_year;
    mutable QMutex m_mutex;
    QList<Episode> m_found;
    QStringList m_asked, m_silent;
    QSet<QString> m_seen;
    // the last, so its jobs end before the rest goes
    Crew m_crew;
};

DanmakuComment commentOf(DanmakuSite site, double ms, const QString &text, qint64 likes) {
    DanmakuComment comment;
    comment.timeMs = int(qBound(0.0, ms, double(std::numeric_limits<int>::max())));
    comment.text = text;
    comment.site = site;
    comment.likes = int(qBound(qint64(0), likes, qint64(std::numeric_limits<int>::max())));
    return comment;
}

quint32 colourOf(const QString &hex) {
    bool ok = false;
    const uint colour = hex.toUInt(&ok, 16);
    return ok ? colour & 0xFFFFFFu : 0xFFFFFFu;
}

QList<DanmakuComment> tencentPart(Client &client, const QString &id, const QString &part) {
    QList<DanmakuComment> out;
    for (const QJsonValue &one : ask(client, QStringLiteral("https://dm.video.qq.com/barrage/segment/%1/%2").arg(id, part))[u"barrage_list"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::Tencent, one[u"time_offset"].toString().toDouble(), one[u"content"].toString(), one[u"up_count"].toString().toLongLong());
        if (const QString style = one[u"content_style"].toString(); !style.isEmpty())
            comment.color = colourOf(QJsonDocument::fromJson(style.toUtf8())[u"gradient_colors"][0].toString());
        out << comment;
    }
    return out;
}

QList<DanmakuComment> iqiyiPart(Client &client, const QString &id, int part) {
    const auto answer = client.getBytes(QStringLiteral("https://cmts.iqiyi.com/bullet/%1/%2/%3_300_%4.z")
                                            .arg(id.right(4).left(2), id.right(2), id).arg(part));
    QList<DanmakuComment> out;
    if (answer.code != 200) return out;
    // zlib's two bytes stand before the deflated text
    QXmlStreamReader xml(Decompress::rawDeflate(answer.bytes.mid(2)));
    QHash<QString, QString> fields;
    while (!xml.atEnd()) {
        xml.readNext();
        if (xml.isStartElement() && xml.name() == QLatin1String("bulletInfo")) {
            fields.clear();
        } else if (xml.isStartElement() && (xml.name() == QLatin1String("content") || xml.name() == QLatin1String("showTime")
                   || xml.name() == QLatin1String("color") || xml.name() == QLatin1String("position") || xml.name() == QLatin1String("likeCount"))) {
            const QString name = xml.name().toString();
            fields.insert(name, xml.readElementText(QXmlStreamReader::SkipChildElements));
        } else if (xml.isEndElement() && xml.name() == QLatin1String("bulletInfo")) {
            DanmakuComment comment = commentOf(DanmakuSite::Iqiyi, fields["showTime"].toInt() * 1000.0, fields["content"], fields["likeCount"].toLongLong());
            comment.color = colourOf(fields["color"]);
            const int position = fields["position"].toInt();
            comment.mode = position == 100 ? 5 : position == 200 ? 4 : 1;
            out << comment;
        }
    }
    return out;
}

QList<DanmakuComment> mangoPart(Client &client, const QString &collection, const QString &id, int part) {
    QList<DanmakuComment> out;
    for (const QJsonValue &one : ask(client, QStringLiteral("https://galaxy.bz.mgtv.com/rdbarrage"),
                                     {{"version", "2.0.0"}, {"cid", collection}, {"vid", id}, {"time", QString::number(part * 60000)}})[u"data"][u"items"].toArray())
        out << commentOf(DanmakuSite::Mango, one[u"time"].toDouble(), one[u"content"].toString(), one[u"up"].toInteger());
    return out;
}

QList<DanmakuComment> sohuPart(Client &client, const QString &id, const QString &album, int part) {
    QList<DanmakuComment> out;
    for (const QJsonValue &one : ask(client, QStringLiteral("https://api.danmu.tv.sohu.com/dmh5/dmListAll"),
                                     {{"act", "dmlist_v2"}, {"vid", id}, {"aid", album}, {"pct", "2"}, {"time_begin", QString::number(part * 300)},
                                      {"time_end", QString::number(part * 300 + 300)}, {"dct", "1"}, {"request_from", "h5_js"}})[u"info"][u"comments"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::Sohu, one[u"v"].toDouble() * 1000, one[u"c"].toString(), one[u"fcount"].toInteger());
        if (const QString colour = one[u"t"][u"c"].toString(); !colour.isEmpty()) comment.color = colour.toUInt() & 0xFFFFFFu;
        out << comment;
    }
    return out;
}

QList<DanmakuComment> letvPart(Client &client, const QString &id, int part) {
    QList<DanmakuComment> out;
    for (const QJsonValue &one : ask(client, QStringLiteral("https://hd-my.le.com/danmu/list"), {{"vid", id}, {"start", QString::number(part * 300)}, {"end", QString::number(part * 300 + 300)}},
                                     {{"Referer", "https://www.le.com/"}})[u"data"][u"list"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::None, one[u"start"].toDouble() * 1000, one[u"txt"].toString(), 0);
        comment.color = colourOf(one[u"color"].toString());
        out << comment;
    }
    return out;
}

QList<DanmakuComment> douyinPart(Client &client, const QString &id, int part) {
    QList<DanmakuComment> out;
    for (const QJsonValue &one : ask(client, QStringLiteral("https://api.ixigua.com/vapp/danmaku/list/v1/"),
                                     {{"item_id", id}, {"start_time", QString::number(part * 300000)}, {"end_time", QString::number(part * 300000 + 300000)}, {"format", "json"}})[u"data"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::Douyin, one[u"offset_time"].toString().toDouble(), one[u"text"].toString(), one[u"digg_count"].toString().toLongLong());
        comment.color = colourOf(one[u"text_color"].toString().mid(2));
        out << comment;
    }
    return out;
}

QList<DanmakuComment> gamerPart(Client &client, const QString &id) {
    QList<DanmakuComment> out;
    // the regions that share an episode's comments, part of its address
    for (const QJsonValue &one : ask(client, QStringLiteral("https://api.gamer.com.tw/anime/v1/danmu.php"), {{"videoSn", id}, {"geo", "TW,HK"}})[u"data"][u"danmu"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::None, one[u"time"].toDouble() * 100, one[u"text"].toString(), 0);
        comment.color = colourOf(one[u"color"].toString().mid(1));
        const int position = one[u"position"].toInt();
        comment.mode = position == 1 ? 5 : position == 2 ? 4 : 1;
        out << comment;
    }
    return out;
}

constexpr const char *kAcfunList = "https://www.acfun.cn/rest/pc-direct/new-danmaku/list";
QMap<QString, QString> acfunPage(const QString &id, int page) {
    return {{"resourceId", id}, {"resourceType", "9"}, {"enableAdvanced", "true"}, {"pcursor", QString::number(page)}, {"count", "200"}, {"sortType", "1"}, {"asc", "false"}};
}

QList<DanmakuComment> acfunPart(Client &client, const QString &id, int page) {
    QList<DanmakuComment> out;
    for (const QJsonValue &one : ask(client, QLatin1String(kAcfunList), acfunPage(id, page), {{"Referer", "https://www.acfun.cn/"}})[u"danmakus"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::Acfun, one[u"position"].toDouble(), one[u"body"].toString(), one[u"likeCount"].toInteger());
        comment.color = quint32(one[u"color"].toInteger(0xFFFFFF)) & 0xFFFFFFu;
        const int mode = one[u"mode"].toInt();
        // the others are drawn by scripts
        if (mode != 1 && mode != 4 && mode != 5) continue;
        comment.mode = mode;
        out << comment;
    }
    return out;
}

// requests are signed with a token that a first, refused request hands out for some hours
struct YoukuToken {
    QString token, cookie;
    qint64  until = 0;
};
YoukuToken youkuToken(Client &client) {
    static QMutex mutex;
    static YoukuToken kept;
    const QMutexLocker lock(&mutex);
    if (kept.until > QDateTime::currentMSecsSinceEpoch() + 60000) return kept;
    static const QRegularExpression signature(QStringLiteral(R"(_m_h5_tk=([0-9a-f]{32})_(\d+))")), companion(QStringLiteral("_m_h5_tk_enc=[0-9a-f]+"));
    const QString given = client.get(QStringLiteral("https://acs.youku.com/h5/mtop.com.youku.aplatform.weakget/1.0/"), {},
                                     {{"jsv", "2.5.1"}, {"appKey", "24679788"}}).header("Set-Cookie");
    const auto match = signature.match(given);
    if (!match.hasMatch()) return {};
    kept = {match.captured(1), match.captured(0) + QStringLiteral("; ") + companion.match(given).captured(0), match.captured(2).toLongLong()};
    return kept;
}

QList<DanmakuComment> youkuPart(Client &client, const YoukuToken &token, const QString &id, int minute) {
    const auto md5 = [](const QByteArray &of) { return QString::fromLatin1(QCryptographicHash::hash(of, QCryptographicHash::Md5).toHex()); };
    const QString now = QString::number(QDateTime::currentMSecsSinceEpoch());
    QJsonObject asked{{"ctime", now.toLongLong()}, {"ctype", 10004}, {"cver", "v1.0"}, {"guid", "x"}, {"mat", minute}, {"mcount", 2},
                      {"pid", 0}, {"sver", "3.1.0"}, {"type", 1}, {"vid", id}};
    const QByteArray message = written(asked).toBase64();
    asked[u"msg"] = QString::fromLatin1(message);
    asked[u"sign"] = md5(message + "MkmC9SoIw6xCkSKHhJ7b5D2r51kBiREr");
    const QString data = QString::fromUtf8(written(asked));
    const QJsonValue answer = ask(client, QStringLiteral("https://acs.youku.com/h5/mopen.youku.danmu.list/1.0/"),
                                  {{"jsv", "2.7.0"}, {"appKey", "24679788"}, {"t", now}, {"api", "mopen.youku.danmu.list"}, {"v", "1.0"},
                                   {"sign", md5((token.token + QLatin1Char('&') + now + QStringLiteral("&24679788&") + data).toUtf8())},
                                   {"type", "originaljson"}, {"dataType", "json"}, {"data", data}},
                                  {{"Cookie", token.cookie}, {"Referer", "https://v.youku.com/"}});
    if (const QString said = answer[u"ret"][0].toString(); !said.startsWith(QLatin1String("SUCCESS")) && client.lastError().isEmpty() && !client.isCancelled())
        client.setLastError(said);
    QList<DanmakuComment> out;
    for (const QJsonValue &one : QJsonDocument::fromJson(answer[u"data"][u"result"].toString().toUtf8())[u"data"][u"result"].toArray()) {
        DanmakuComment comment = commentOf(DanmakuSite::Youku, one[u"playat"].toDouble(), one[u"content"].toString(), one[u"extFields"][u"voteUp"].toInteger());
        const QJsonDocument looks = QJsonDocument::fromJson(one[u"propertis"].toString().toUtf8());
        comment.color = quint32(looks[u"color"].toInteger(0xFFFFFF)) & 0xFFFFFFu;
        const int position = looks[u"pos"].toVariant().toInt();
        comment.mode = position == 4 ? 5 : position == 6 ? 4 : 1;
        out << comment;
    }
    return out;
}

}

QString DanmakuFind::siteName(const QString &site) {
    return site == kBilibili ? QStringLiteral("Bilibili") : site == kTencent ? QObject::tr("Tencent Video") : site == kIqiyi ? QStringLiteral("iQIYI")
         : site == kYouku ? QObject::tr("Youku") : site == kMango ? QObject::tr("Mango TV") : site == kAcfun ? QStringLiteral("AcFun")
         : site == kDouyin ? QObject::tr("Douyin") : site == kSohu ? QObject::tr("Sohu Video") : site == kLetv ? QObject::tr("LeTV")
         : site == kGamer ? QObject::tr("Bahamut") : site;
}

DanmakuFind::Asked DanmakuFind::read(const QString &text) {
    static const QRegularExpression episode(QStringLiteral(R"(第\s*([\d零〇一二两三四五六七八九十百]+)\s*[集话話回])")),
        // from a date, 第N期 or an extra's name on, the text is an issue's title
        issue(QStringLiteral(R"((?<!\d)(?:19|20)\d\d(?:[-./年]\d{1,2}[-./月]\d{1,2}日?|[01]\d[0-3]\d)(?!\d)|第\s*[\d零〇一二两三四五六七八九十百]+\s*期|先导片|加更|纯享|花絮|彩蛋|抢鲜|会员版)"));
    QString title = text.simplified();
    Asked asked;
    if (const auto match = issue.match(title); match.capturedStart() > 0) {
        asked.variety = VarietyTitle::parse(title.mid(match.capturedStart()), true);
        title.truncate(match.capturedStart());
    } else if (const auto numbered = episode.match(title); numbered.capturedStart() > 0) {
        asked.episode = VarietyTitle::countOf(numbered.captured(1));
        title.remove(numbered.capturedStart(), numbered.capturedLength());
    }
    const SubDl::Query query = SubDl::parseQuery(title);
    asked.title = query.title;
    asked.season = query.season;
    if (asked.episode <= 0) asked.episode = query.episode;
    return asked;
}

QList<Episode> DanmakuFind::episodes(Client &client, const QString &from) {
    const QList<Listed> listed = episodesOf(client, from);
    QList<Episode> all;
    for (int i = 0; i < listed.size(); ++i) all << Search::rowOf(from.section(QLatin1Char(' '), 0, 0), listed, i);
    return all;
}

DanmakuFind::Found DanmakuFind::search(Client &client, const Wanted &video, const Tell &tell, const QStringList &only) {
    Search search(client, video, tell, only);
    while (!search.finished(1000)) {}
    const QStringList silent = search.silent();
    return {search.found(), {}, {}, {}, silent, silent.size() == platforms().size()};
}

QList<DanmakuComment> DanmakuFind::comments(Client &client, const Episode &episode, int length) {
    const int seconds = episode.seconds > 0 ? episode.seconds : length > 0 ? length : 7200;
    const QStringList id = episode.id.split(QLatin1Char(' '));
    if (episode.site == kBilibili)
        return Bilibili::fetchDanmaku(&client, id[0].toLongLong(), id.value(1).toLongLong(), id.value(2).toInt(), Bilibili::anonymousHeaders(&client));
    QList<std::function<QList<DanmakuComment>(Client &)>> parts;
    client.setLastError({});
    if (episode.site == kTencent) {
        const QJsonObject index = ask(client, QStringLiteral("https://dm.video.qq.com/barrage/base/") + id[0])[u"segment_index"].toObject();
        for (const QJsonValue &part : index)
            parts << [id = id[0], name = part[u"segment_name"].toString()](Client &own) { return tencentPart(own, id, name); };
    } else if (episode.site == kIqiyi) {
        for (int part = 1; (part - 1) * 300 < seconds; ++part)
            parts << [id = id[0], part](Client &own) { return iqiyiPart(own, id, part); };
    } else if (episode.site == kYouku) {
        const YoukuToken token = youkuToken(client);
        if (token.token.isEmpty()) throw std::runtime_error(client.lastError().isEmpty() ? "no token" : client.lastError().toStdString());
        for (int part = 0; part * 60 < seconds; part += 2)
            parts << [token, id = id[0], part](Client &own) { return youkuPart(own, token, id, part); };
    } else if (episode.site == kMango) {
        for (int part = 0; part * 60 < seconds; ++part)
            parts << [id, part](Client &own) { return mangoPart(own, id[0], id.value(1), part); };
    } else if (episode.site == kSohu) {
        for (int part = 0; part * 300 < seconds; ++part)
            parts << [id, part](Client &own) { return sohuPart(own, id[0], id.value(1), part); };
    } else if (episode.site == kLetv) {
        for (int part = 0; part * 300 < seconds; ++part)
            parts << [id = id[0], part](Client &own) { return letvPart(own, id, part); };
    } else if (episode.site == kDouyin) {
        for (int part = 0; part * 300 < seconds + 300; ++part)
            parts << [id = id[0], part](Client &own) { return douyinPart(own, id, part); };
    } else if (episode.site == kGamer) {
        parts << [id = id[0]](Client &own) { return gamerPart(own, id); };
    } else if (episode.site == kAcfun) {
        const int total = ask(client, QLatin1String(kAcfunList), acfunPage(id[0], 1))[u"totalCount"].toInt();
        for (int page = 1; (page - 1) * 200 < total; ++page)
            parts << [id = id[0], page](Client &own) { return acfunPart(own, id, page); };
    }
    struct Fetched { QList<DanmakuComment> comments; QString failure; };
    QList<std::function<Fetched()>> jobs;
    for (const auto &part : std::as_const(parts))
        jobs << [part, own = client.withOwnErrors()]() mutable {
            Fetched fetched{part(own), {}};
            // 404 is just a part nobody wrote in
            if (own.lastStatus() != 404) fetched.failure = own.lastError();
            return fetched;
        };
    QList<DanmakuComment> all;
    // some give whole seconds, and a second's comments would come in one column
    const bool whole = episode.site == kTencent || episode.site == kIqiyi || episode.site == kSohu;
    QHash<int, int> sharing;
    QStringList failures;
    for (const Fetched &part : together(jobs)) {
        if (!part.failure.isEmpty()) failures << part.failure;
        for (DanmakuComment comment : part.comments) {
            if (comment.text.trimmed().isEmpty()) continue;
            if (whole) comment.timeMs += sharing[comment.timeMs]++ * 97 % 1000;
            all << comment;
        }
    }
    if (!client.lastError().isEmpty() && client.lastStatus() != 404) failures << client.lastError();
    if (failures.isEmpty()) return all;
    if (all.isEmpty()) throw std::runtime_error(failures.first().toStdString());
    logWarn() << "Danmaku" << siteName(episode.site) << "lacks" << failures.size() << "of" << parts.size() << "parts:" << failures.first();
    return all;
}

DanmakuFind::Part DanmakuFind::ofShow(Client &client, const Wanted &video, const TrackPrefs::Comments &picked) {
    const int number = video.hints.episode + picked.offset;
    const QList<Listed> episodes = episodesOf(client, picked.from, video.variety.variety ? 0 : number);
    int at = -1;
    if (video.variety.variety || video.hints.episode <= 0) {
        at = placeOf(episodes, video, Unknown).at;
    } else {
        const auto numbered = std::find_if(episodes.cbegin(), episodes.cend(), [number](const Listed &one) { return one.number == number; });
        at = numbered != episodes.cend() ? int(numbered - episodes.cbegin()) : number > 0 && number <= episodes.size() ? number - 1 : -1;
    }
    if (at < 0) return {};
    Part part{Search::rowOf(picked.from.section(QLatin1Char(' '), 0, 0), episodes, at), {}};
    part.episode.show = picked.show;
    part.episode.from = picked.from;
    part.episode.fits = true;
    part.comments = comments(client, part.episode, video.seconds);
    return part;
}

namespace {
QString keyOf(const Episode &episode) { return episode.site + QLatin1Char(' ') + (episode.isSet() ? episode.id : episode.from); }

// comments past the end, or stopping long before it, mean another cut
bool endsWith(const QList<DanmakuComment> &comments, int seconds, double least) {
    const int last = std::max_element(comments.cbegin(), comments.cend(), [](const DanmakuComment &a, const DanmakuComment &b) { return a.timeMs < b.timeMs; })->timeMs / 1000;
    return last <= seconds + kSlack && last >= seconds * least;
}
}

DanmakuFind::Found DanmakuFind::forVideo(Client &client, const Wanted &video, const Tell &tell, const Take &take, const QStringList &only) {
    Found found;
    Search search(client, video, tell, only);
    QSet<QString> tried, taken;
    QElapsedTimer sure;
    qsizetype comments = 0;
    for (bool finished = false; !client.isCancelled() && comments < kPlenty;) {
        const auto next = [&] {
            for (const Episode &episode : search.found()) if (episode.fits && !taken.contains(episode.site) && !tried.contains(keyOf(episode)) && !video.refused.contains(episode.from)) return episode;
            return Episode();
        };
        const Episode episode = next();
        if (episode.isSet() && !sure.isValid()) sure.start();
        if (!episode.isSet() && finished) break;
        if (!episode.isSet() || (!finished && sure.elapsed() < kGraceMs)) {
            finished = search.finished(episode.isSet() ? int(qMax(qint64(1), kGraceMs - sure.elapsed())) : 1000);
            continue;
        }
        tried << keyOf(episode);
        QList<DanmakuComment> all;
        try {
            all = DanmakuFind::comments(client, episode, video.seconds);
        } catch (const std::exception &e) {
            logWarn() << "Danmaku" << siteName(episode.site) << "gave none:" << e.what();
            found.unread << episode.site;
            continue;
        }
        if (all.isEmpty()) found.empty << episode.site;
        if (all.isEmpty() || (episode.seconds == 0 && !endsWith(all, video.seconds, 0.92))) continue;
        // a platform can have the show twice, for the mainland and for Hong Kong
        taken << episode.site;
        comments += all.size();
        if (take) take(episode, all);
        found.taken << Part{episode, std::move(all)};
    }
    for (QStringList *without : {&found.unread, &found.empty}) without->removeIf([&taken](const QString &site) { return taken.contains(site); });
    while (!search.finished(1000)) {}
    found.episodes = search.found();
    found.silent = search.silent();
    found.failed = found.episodes.isEmpty() && found.silent.size() == platforms().size();
    return found;
}

namespace {
}

DanmakuFinder::DanmakuFinder(QObject *parent) : QAbstractListModel(parent) {
    m_counters.setMaxThreadCount(2);
    m_counters.setExpiryTimeout(kIdleThreadMs);
}

DanmakuFinder::~DanmakuFinder() {
    for (const CancelToken &one : {m_searchCancel, m_lookCancel, m_fetchCancel, m_countCancel, m_enterCancel, m_aheadCancel}) one.cancel();
    m_runs.waitAll("Danmaku search");
}

void DanmakuFinder::setVideo(const Wanted &video, bool fetches, const QString &site) {
    m_video = video;
    m_fetches = fetches;
    m_site = site;
}

void DanmakuFinder::open(bool ahead) {
    for (CancelToken *one : {&m_searchCancel, &m_lookCancel, &m_fetchCancel, &m_countCancel, &m_enterCancel, &m_aheadCancel}) {
        one->cancel();
        *one = CancelToken{};
    }
    m_looked = m_lookFailed = m_listed = m_byHand = m_touched = m_unfolded = false;
    m_silent.clear();
    m_ownCount = 0;
    m_on.clear();
    m_loaded.clear();
    m_loading.clear();
    m_counting.clear();
    m_wanted.clear();
    m_failed.clear();
    m_inside.clear();
    setRows({});
    say({});
    emit opened();
    if (!ahead || !m_fetches) return;
    // what the platforms answer is kept, and the look finds it there
    m_runs.add(QtConcurrent::run([video = m_video, cancel = m_aheadCancel] {
        Client client(cancel);
        DanmakuFind::search(client, video);
    }));
}

void DanmakuFinder::reopen() {
    if (std::exchange(m_lookFailed, false)) m_looked = false;
}

void DanmakuFinder::setOwn(int count, bool on) {
    const bool had = m_ownCount > 0;
    m_ownCount = count;
    m_ownOn = on;
    if (had != (count > 0)) setRows(m_rows);
    else rowsChanged();
}

bool DanmakuFinder::isOn(const QString &key) const {
    return std::any_of(m_on.cbegin(), m_on.cend(), [&key](const DanmakuFind::Part &part) { return keyOf(part.episode) == key; });
}

QList<Episode> DanmakuFinder::ordered(const QList<Episode> &found) {
    QList<Episode> on, rest;
    if (m_ownCount > 0) (m_ownOn ? on : rest) << Episode{kOwn, kOwn, tr("This site's own")};
    QSet<QString> there;
    for (const DanmakuFind::Part &part : std::as_const(m_on)) {
        on << part.episode;
        there << keyOf(part.episode);
    }
    for (const Episode &episode : found)
        if (episode.site != kOwn && !there.contains(keyOf(episode))) rest << episode;
    std::stable_sort(rest.begin(), rest.end(), [](const Episode &a, const Episode &b) { return a.place < b.place; });
    m_pinned = on.size();
    m_stray = std::count_if(rest.cbegin(), rest.cend(), [](const Episode &episode) { return episode.stray; });
    return on + rest;
}

void DanmakuFinder::setRows(const QList<Episode> &found) {
    if (m_inside.isEmpty()) beginResetModel();
    m_rows = ordered(found);
    if (m_inside.isEmpty()) endResetModel();
    emit changed();
}

void DanmakuFinder::setUnfolded(bool unfolded) {
    if (unfolded == m_unfolded) return;
    const int all = int(m_rows.size()), first = all - int(m_stray);
    const bool shown = m_inside.isEmpty() && m_stray > 0;
    if (shown && unfolded) beginInsertRows({}, first, all - 1);
    if (shown && !unfolded) beginRemoveRows({}, first, all - 1);
    m_unfolded = unfolded;
    if (shown && unfolded) endInsertRows();
    if (shown && !unfolded) endRemoveRows();
    emit changed();
}

QStringList DanmakuFinder::silent() const {
    QStringList names;
    for (const QString &site : m_silent) names << DanmakuFind::siteName(site);
    return names;
}

void DanmakuFinder::settle() {
    if (!m_inside.isEmpty()) return;
    const qsizetype pinned = m_pinned, stray = m_stray;
    const QList<Episode> wanted = ordered(m_rows);
    if (wanted.size() != m_rows.size() || (stray != m_stray && !m_unfolded)) return setRows(m_rows);
    bool moved = pinned != m_pinned;
    for (qsizetype to = 0; to < wanted.size(); ++to) {
        const QString key = keyOf(wanted[to]);
        qsizetype from = to;
        while (keyOf(m_rows[from]) != key) ++from;
        if (from == to) continue;
        beginMoveRows({}, int(from), int(from), {}, int(to));
        m_rows.move(from, to);
        endMoveRows();
        moved = true;
    }
    if (moved) rowsChanged();
}

void DanmakuFinder::addRow(const Episode &episode) {
    const auto there = std::find_if(m_rows.begin(), m_rows.end(), [key = keyOf(episode)](const Episode &row) { return keyOf(row) == key; });
    if (there != m_rows.end()) {
        // a platform can have the same video in a show that fits and in one that does not
        if (there - m_rows.begin() >= m_pinned && there->place < episode.place) return;
        const bool moved = there->stray != episode.stray;
        *there = episode;
        if (moved) setRows(m_rows);
        else rowsChanged();
        return;
    }
    qsizetype at = m_pinned;
    while (at < m_rows.size() && m_rows[at].place <= episode.place) ++at;
    const bool shown = m_inside.isEmpty() && (m_unfolded || !episode.stray);
    if (shown) beginInsertRows({}, int(at), int(at));
    m_rows.insert(at, episode);
    m_stray += episode.stray;
    if (shown) endInsertRows();
    if (episode.stray) emit changed();
}

void DanmakuFinder::rowsChanged() {
    if (rowCount() > 0) emit dataChanged(index(0), index(rowCount() - 1));
}

DanmakuFind::Tell DanmakuFinder::teller(const CancelToken &cancel, bool byHand) {
    return [this, cancel, byHand](const Episode &episode) {
        QMetaObject::invokeMethod(this, [this, cancel, byHand, episode] {
            if (!cancel.isCancelled() && m_byHand == byHand) addRow(episode);
        }, Qt::QueuedConnection);
    };
}

void DanmakuFinder::say(const QString &message, bool searching) {
    m_message = message;
    m_searching = searching;
    emit changed();
}

TrackPrefs::Comments DanmakuFinder::keptAs(const Episode &episode) const {
    return {episode.from, episode.show, episode.number - m_video.hints.episode};
}

void DanmakuFinder::putOn(const Episode &episode, const QList<DanmakuComment> &comments) {
    const QString key = keyOf(episode);
    m_loaded.insert(key, comments);
    if (!isOn(key)) m_on << DanmakuFind::Part{episode, comments};
    // chosen among a show's episodes, or gone from the list since
    if (std::none_of(m_rows.cbegin(), m_rows.cend(), [&key](const Episode &row) { return keyOf(row) == key; })) setRows(m_rows);
    rowsChanged();
}

void DanmakuFinder::look(double seconds, const QList<TrackPrefs::Comments> &picked, const QStringList &refused) {
    if (m_looked || !m_fetches) return;
    m_looked = true;
    setLength(seconds);
    m_video.refused = refused;
    if (picked.isEmpty()) return lookAround();
    if (!m_byHand) say(tr("Searching…"), true);
    const auto left = std::make_shared<qsizetype>(picked.size());
    for (const TrackPrefs::Comments &pick : picked)
        m_runs.add(QtConcurrent::run([this, video = m_video, pick, left, cancel = m_lookCancel] {
            Client client(cancel);
            client.setBypassEnabled(false);
            DanmakuFind::Part part;
            bool failed = false;
            try {
                part = DanmakuFind::ofShow(client, video, pick);
            } catch (const std::exception &e) {
                logWarn() << "Danmaku" << "could not load" << pick.from.section(QLatin1Char(' '), 0, 0) << e.what();
                failed = true;
            }
            QMetaObject::invokeMethod(this, [this, part, failed, left, cancel] {
                if (cancel.isCancelled()) return;
                m_lookFailed = m_lookFailed || failed;
                if (!part.comments.isEmpty()) {
                    putOn(part.episode, part.comments);
                    settle();
                    emit mixed();
                }
                if (--*left > 0) return;
                logInfo() << "Danmaku" << m_on.size() << "of the shows picked before have this episode";
                // the site's own go before any other the user has not picked
                if (m_on.isEmpty() && m_ownCount == 0) return lookAround();
                if (!m_byHand) say({});
                if (m_on.isEmpty()) emit foundNone();
            }, Qt::QueuedConnection);
        }));
}

void DanmakuFinder::lookAround(const QStringList &only) {
    // the rows and the message are those of the user's own search, where one was made
    if (!m_byHand) {
        m_listed = true;
        say(tr("Searching…"), true);
    }
    m_runs.add(QtConcurrent::run([this, video = m_video, only, cancel = m_lookCancel] {
        Client client(cancel);
        client.setBypassEnabled(false);
        DanmakuFind::Found result;
        // the comments show at once, while slower platforms still add their rows
        const auto take = [this, cancel](const Episode &episode, const QList<DanmakuComment> &comments) {
            QMetaObject::invokeMethod(this, [this, cancel, episode, comments] {
                if (cancel.isCancelled()) return;
                if (!m_byHand) say({});
                // once the site's own came or the user switched one on, nothing joins unasked
                if (m_touched || m_ownCount > 0) {
                    m_loaded.insert(keyOf(episode), comments);
                    rowsChanged();
                    if (m_on.isEmpty()) emit foundNone();
                    return;
                }
                putOn(episode, comments);
                settle();
                emit mixed();
            }, Qt::QueuedConnection);
        };
        try {
            result = DanmakuFind::forVideo(client, video, teller(cancel, false), take, only);
        } catch (const std::exception &e) {
            logWarn() << "Danmaku" << "the search failed:" << e.what();
            result.failed = true;
        }
        QMetaObject::invokeMethod(this, [this, result, cancel] {
            if (cancel.isCancelled()) return;
            QStringList sites;
            for (const DanmakuFind::Part &part : result.taken) sites << part.episode.site + QLatin1Char(' ') + QString::number(part.comments.size());
            logInfo() << "Danmaku" << "found" << result.episodes.size() << "episodes, taken from" << (sites.isEmpty() ? QStringLiteral("none") : sites.join(QStringLiteral(", ")))
                      << (result.silent.isEmpty() ? QString() : QStringLiteral("no answer from ") + result.silent.join(QStringLiteral(", ")));
            if (!m_byHand) {
                m_silent = result.silent;
                if (rowCount() == 0) setUnfolded(true);
            }
            if (!result.taken.isEmpty()) return emit changed();
            m_lookFailed = m_lookFailed || result.failed || !result.unread.isEmpty() || !result.silent.isEmpty();
            if (!m_byHand) say(!m_on.isEmpty() ? QString() : result.failed ? tr("Could not search for danmaku.")
                : !result.unread.isEmpty() ? tr("Could not load from %1. Try again later.").arg(DanmakuFind::siteName(result.unread[0]))
                : !result.empty.isEmpty() ? tr("%1 has no comments for this episode.").arg(DanmakuFind::siteName(result.empty[0]))
                : result.episodes.isEmpty() ? tr("No danmaku found for this video.")
                : tr("None of these is sure to fit. Switch one on, or search by another title."));
            emit foundNone();
        }, Qt::QueuedConnection);
    }));
}

void DanmakuFinder::searchIfNew(const QString &text) {
    if (!m_listed) search(text);
}

void DanmakuFinder::search(const QString &text) {
    DanmakuFind::Asked asked = DanmakuFind::read(text);
    // E5 alone is an episode of the show that plays
    if (asked.title.isEmpty() && (asked.episode > 0 || asked.season > 0)) asked.title = m_video.hints.show.simplified();
    if (asked.title.isEmpty()) return;
    // for a variety show, anything typed after its name is one of its issues
    if (const QString typed = text.simplified(), show = m_video.hints.show.simplified();
        m_video.variety.variety && !show.isEmpty() && typed.startsWith(show + QLatin1Char(' ')) && asked.episode <= 0)
        asked = {show, 0, 0, VarietyTitle::parse(typed.mid(show.size()).trimmed(), true)};
    m_listed = true;
    Wanted video = m_video;
    video.byHand = true;
    if (asked.season > 0) video.hints.season = asked.season;
    // whatever is typed, it is for the video that plays and as long as that
    if (asked.episode > 0) {
        video.hints.episode = asked.episode;
        video.variety = {};
    } else if (asked.variety.variety) {
        const Issue typed = issueOf(asked.variety.label), plays = issueOf(video.variety.label);
        const bool same = video.variety.variety && asked.variety.extra == video.variety.extra && typed.kind == plays.kind
                          && (asked.variety.issue < 0 || asked.variety.issue == video.variety.issue)
                          && (typed.part.isEmpty() || typed.part == plays.part)
                          && (!asked.variety.date.isValid() || asked.variety.date == video.variety.date);
        if (!same) {
            video.variety = asked.variety;
            video.seconds = 0;
        }
    }
    const bool same = SubDl::isShow({asked.title, asked.season, asked.episode}, video.hints);
    // a file's name can hold the episode too
    if (!same || DanmakuFind::read(video.hints.show).episode > 0) video.hints.show = asked.title;
    if (!same) {
        video.hints.tmdb.clear();
        video.native.clear();
        video.malId = 0;
    }
    m_byHand = true;
    // the rows whose number was still asked for go with it
    for (CancelToken *one : {&m_searchCancel, &m_countCancel}) {
        one->cancel();
        *one = CancelToken{};
    }
    m_counting.clear();
    leave();
    m_unfolded = false;
    setRows({});
    m_asked = video;
    searchFor(video);
}

void DanmakuFinder::retry() {
    if (m_searching || m_silent.isEmpty()) return;
    const QStringList only = std::exchange(m_silent, {});
    if (!m_byHand && m_on.isEmpty() && m_ownCount == 0) lookAround(only);
    else searchFor(m_byHand ? m_asked : m_video, only);
}

void DanmakuFinder::searchFor(const Wanted &video, const QStringList &only) {
    m_silent.clear();
    say(tr("Searching…"), true);
    m_runs.add(QtConcurrent::run([this, video, only, byHand = m_byHand, cancel = m_searchCancel] {
        Client client(cancel);
        const DanmakuFind::Found result = DanmakuFind::search(client, video, teller(cancel, byHand), only);
        QMetaObject::invokeMethod(this, [this, result, cancel] {
            if (cancel.isCancelled()) return;
            m_silent = result.silent;
            if (rowCount() == 0) setUnfolded(true);
            say(!m_rows.isEmpty() ? QString() : result.failed ? tr("Could not search for danmaku.") : tr("No results"));
        }, Qt::QueuedConnection);
    }));
}

void DanmakuFinder::enter(int row) {
    if (!m_inside.isEmpty() || row < 0 || row >= m_rows.size() || m_rows[row].from.isEmpty()) return;
    const Episode show = m_rows[row];
    m_enterCancel = CancelToken{};
    beginResetModel();
    m_inside = show.show;
    m_here = -1;
    m_episodes.clear();
    endResetModel();
    say(tr("Loading…"), m_searching);
    m_runs.add(QtConcurrent::run([this, show, cancel = m_enterCancel] {
        Client client(cancel);
        client.setBypassEnabled(false);
        QList<Episode> all = DanmakuFind::episodes(client, show.from);
        for (Episode &one : all) {
            one.show = show.show;
            one.from = show.from;
        }
        QMetaObject::invokeMethod(this, [this, show, all, cancel] {
            if (cancel.isCancelled()) return;
            beginResetModel();
            m_episodes = all;
            endResetModel();
            for (qsizetype i = 0; i < all.size(); ++i) if (all[i].id == show.id) m_here = int(i);
            say(all.isEmpty() ? tr("Could not load from %1. Try again later.").arg(DanmakuFind::siteName(show.site)) : QString(), m_searching);
        }, Qt::QueuedConnection);
    }));
}

void DanmakuFinder::leave() {
    if (m_inside.isEmpty()) return;
    m_enterCancel.cancel();
    beginResetModel();
    m_inside.clear();
    m_episodes.clear();
    m_rows = ordered(m_rows);
    endResetModel();
    say({}, m_searching);
}

void DanmakuFinder::load(const Episode &episode, bool counting) {
    const QString key = keyOf(episode);
    // one that is wanted does not wait behind those that are only counted
    if (m_loading.contains(key) || (counting && m_counting.contains(key))) return;
    (counting ? m_counting : m_loading).insert(key);
    const auto job = [this, episode, key, counting, length = m_video.seconds, cancel = counting ? m_countCancel : m_fetchCancel] {
        if (cancel.isCancelled()) return;
        Client client(cancel);
        client.setBypassEnabled(false);
        QList<DanmakuComment> comments;
        bool failed = false;
        try {
            comments = DanmakuFind::comments(client, episode, length);
        } catch (const std::exception &e) {
            logWarn() << "Danmaku" << "could not load" << episode.site << e.what();
            failed = true;
        }
        QMetaObject::invokeMethod(this, [this, episode, key, counting, comments, failed, cancel] {
            if (cancel.isCancelled()) return;
            (counting ? m_counting : m_loading).remove(key);
            // the other of the two may still bring it
            if (failed && (m_loading.contains(key) || m_loaded.contains(key))) return;
            const bool wanted = m_wanted.remove(key);
            if (failed) m_failed.insert(key);
            else m_loaded.insert(key, comments);
            // a platform that tells no length shows it by where its comments end
            if (episode.seconds == 0 && m_video.seconds > 0 && !comments.isEmpty() && !endsWith(comments, m_video.seconds, comments.size() < 100 ? 0 : 0.6)) {
                const auto row = std::find_if(m_rows.begin(), m_rows.end(), [&key](const Episode &one) { return keyOf(one) == key && !one.stray; });
                if (row != m_rows.end()) {
                    row->stray = true;
                    row->fits = false;
                    row->place += kStray;
                    // the list answers at once by making its rows anew
                    emit strayed();
                }
            }
            if (wanted) {
                const QString site = DanmakuFind::siteName(episode.site);
                say(failed ? tr("Could not load from %1. Try again later.").arg(site)
                    : comments.isEmpty() ? tr("%1 has no comments for this episode.").arg(site) : QString(), m_searching);
            }
            if (!wanted || comments.isEmpty()) return rowsChanged();
            putOn(episode, comments);
            emit switched(episode, true);
        }, Qt::QueuedConnection);
    };
    m_runs.add(counting ? QtConcurrent::run(&m_counters, job) : QtConcurrent::run(job));
}

void DanmakuFinder::count(int row) {
    if (row < 0 || row >= rowCount()) return;
    const Episode &episode = rows()[row];
    if (!episode.isSet() || episode.site == kOwn || m_loaded.contains(keyOf(episode)) || m_failed.contains(keyOf(episode))) return;
    load(episode, true);
    rowsChanged();
}

void DanmakuFinder::toggle(int row) {
    if (row < 0 || row >= rowCount()) return;
    const Episode episode = rows()[row];
    if (!episode.isSet()) return enter(row);
    m_touched = true;
    if (episode.site == kOwn) {
        m_ownOn = !m_ownOn;
        rowsChanged();
        emit switched({}, m_ownOn);
        return;
    }
    const QString key = keyOf(episode);
    if (m_on.removeIf([&key](const DanmakuFind::Part &part) { return keyOf(part.episode) == key; }) > 0) {
        rowsChanged();
        emit switched(episode, false);
        return;
    }
    if (m_wanted.remove(key)) return rowsChanged();
    if (const QList<DanmakuComment> comments = m_loaded.value(key); !comments.isEmpty()) {
        putOn(episode, comments);
        emit switched(episode, true);
        return;
    }
    m_failed.remove(key);
    m_wanted.insert(key);
    load(episode, false);
    rowsChanged();
}

QVariant DanmakuFinder::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= rowCount()) return {};
    const Episode &row = rows().at(index.row());
    const bool own = row.site == kOwn;
    const QString key = keyOf(row);
    switch (role) {
    case SiteRole: return !m_inside.isEmpty() ? QString() : own ? m_site : DanmakuFind::siteName(row.site);
    case ShowRole: return m_inside.isEmpty() ? row.show : row.name;
    case NameRole: return !m_inside.isEmpty() ? QString() : row.isSet() ? row.name : tr("Choose an episode");
    case SecondsRole: return row.seconds;
    case OnRole: return own ? m_ownOn : isOn(key) || m_wanted.contains(key);
    // -1 until it is known, -2 where it could not be loaded
    case CountRole: return own ? m_ownCount : m_loaded.contains(key) ? int(m_loaded.value(key).size()) : m_failed.contains(key) ? -2 : -1;
    case LoadingRole: return m_loading.contains(key) || m_counting.contains(key);
    case FitsRole: return own || row.isSet();
    case OpensRole: return m_inside.isEmpty() && !own && !row.alone && !row.from.isEmpty();
    case PartRole: return !m_inside.isEmpty() ? QString() : index.row() < m_pinned ? QStringLiteral("on")
                          : index.row() >= m_rows.size() - m_stray ? QStringLiteral("stray") : QStringLiteral("found");
    default: return {};
    }
}

QHash<int, QByteArray> DanmakuFinder::roleNames() const {
    return {{SiteRole, "site"}, {ShowRole, "show"}, {NameRole, "name"}, {SecondsRole, "seconds"}, {OnRole, "on"}, {CountRole, "comments"},
            {LoadingRole, "loading"}, {FitsRole, "fits"}, {OpensRole, "opens"}, {PartRole, "part"}};
}
