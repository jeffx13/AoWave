#include "media/player/subtitlesearch.h"
#include "app/async.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "media/player/mpvplayer.h"
#include "media/player/skiptimes.h"
#include "media/player/tracks.h"
#include "net/client.h"
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <utility>

namespace {

constexpr const char *kApi = "https://api.subdl.com/api/v1/subtitles";
constexpr const char *kFiles = "https://dl.subdl.com";
constexpr const char *kJimaku = "https://jimaku.cc/api";

SubDl::Result fileToResult(const QJsonObject &file, const QJsonObject &release) {
    SubDl::Result r;
    r.fileId          = file["file_n_id"].toVariant().toString();
    r.name            = file["name"].toString();
    r.releaseName     = release["release_name"].toString();
    r.language        = file["language"].toString();
    r.author          = release["author"].toString();
    r.season          = file["season"].toInt();
    r.episode         = file["episode"].toInt();
    r.size            = file["size"].toInteger();
    r.hearingImpaired = file["hi"].toBool();
    r.url             = QUrl(QLatin1String(kFiles)).resolved(QUrl(file["url"].toString()));
    return r;
}

const QRegularExpression &seasonEpisodeRe() {
    static const QRegularExpression re(
        QStringLiteral(R"((?:^|\s)(?:s(?:eason)?\s*(\d{1,3})(?:\s*e(?:pisode)?\s*(\d{1,4}))?)"
                       R"(|(?:(\d{1,3})x(\d{1,4}))|e(?:p(?:isode)?)?\s*(\d{1,4}))(?=\s|$))"),
        QRegularExpression::CaseInsensitiveOption);
    return re;
}

struct SeasonEpisode { int season = 0; int episode = 0; qsizetype at = -1, length = 0; };

SeasonEpisode seasonEpisodeIn(const QString &text) {
    const auto match = seasonEpisodeRe().match(text);
    if (!match.hasMatch()) return {};
    const QString season  = match.captured(1).isEmpty() ? match.captured(3) : match.captured(1);
    const QString episode = !match.captured(2).isEmpty() ? match.captured(2)
                          : !match.captured(4).isEmpty() ? match.captured(4) : match.captured(5);
    return {season.toInt(), episode.toInt(), match.capturedStart(), match.capturedLength()};
}

SeasonEpisode seasonEpisodeFromName(const QString &name) {
    static const QRegularExpression separators(QStringLiteral("[._\\-]+"));
    SeasonEpisode found = seasonEpisodeIn(QString(name).replace(separators, QStringLiteral(" ")));
    if (found.episode > 0) return found;
    // "Show - 07v2 [1080p]", "[Group][Show][07]", "第07話", "#07" and a file named by its number alone
    static const QRegularExpression bare(QString::fromUtf8(
        R"([ _]-[ _](\d{1,4})(?:v\d)?(?=[ _.\[(]|$)|\[(\d{1,3})(?:v\d)?\]|第\s*(\d{1,4})\s*[話话集回]|#(\d{1,4})\b|^(\d{1,3})(?=(?:\.[a-z-]{2,8})+$))"),
        QRegularExpression::CaseInsensitiveOption);
    // a year is no episode
    if (const auto match = bare.match(name); match.hasMatch() && match.captured(match.lastCapturedIndex()).toInt() < 1900)
        found.episode = match.captured(match.lastCapturedIndex()).toInt();
    return found;
}

QString squashed(const QString &text) {
    QString out;
    for (const QChar c : text.toCaseFolded())
        if (c.isLetterOrNumber()) out += c;
    return out;
}

bool isBusy(const QString &error) {
    return error.trimmed().compare(QLatin1String("service_busy"), Qt::CaseInsensitive) == 0;
}

bool isNoSubtitleMatch(const QString &error) {
    const QString message = error.trimmed().toLower();
    return message == QLatin1String("can't find movie or tv")
        || message == QLatin1String("no results found")
        || message == QLatin1String("no subtitles found")
        || message == QLatin1String("no matching subtitles found")
        || message == QLatin1String("movie or tv not found");
}
}

QString SubDl::Result::origin() const {
    static const QRegularExpression controls(QStringLiteral("[\\x00-\\x1f]+"));
    QStringList parts{source, author, releaseName.isEmpty() ? name : releaseName};
    for (QString &part : parts) part.replace(controls, QStringLiteral(" "));
    return parts.join(QLatin1Char('\t'));
}

QString SubDl::Result::upload() const {
    return source == QLatin1String("SubDL") ? url.path().section(QLatin1Char('/'), 0, -2) + language : url.toString();
}

QString SubDl::languageOf(const QString &code) {
    return code == QLatin1String("ZH_BG") ? QStringLiteral("zh-Hant") : code == QLatin1String("BR_PT") ? QStringLiteral("pt") : TrackLanguage::of(code);
}

bool SubDl::asked(const QString &codes, const QString &language) {
    const QStringList all = codes.split(QLatin1Char(','));
    return std::any_of(all.cbegin(), all.cend(), [&](const QString &code) { return TrackLanguage::same(languageOf(code), language); });
}

QVariantList SubDl::languages() {
    static const QVariantList list = [] {
        static constexpr std::pair<const char *, const char *> table[] = {
            {"AR", "Arabic"},      {"BN", "Bengali"},     {"BG", "Bulgarian"},  {"ZH", "Chinese"},
            {"ZH_BG", "Chinese (Big5)"}, {"HR", "Croatian"}, {"CS", "Czech"},    {"DA", "Danish"},
            {"NL", "Dutch"},       {"EN", "English"},     {"ET", "Estonian"},   {"FI", "Finnish"},
            {"FR", "French"},      {"DE", "German"},      {"EL", "Greek"},      {"HE", "Hebrew"},
            {"HI", "Hindi"},       {"HU", "Hungarian"},   {"ID", "Indonesian"}, {"IT", "Italian"},
            {"JA", "Japanese"},    {"KO", "Korean"},      {"LV", "Latvian"},    {"LT", "Lithuanian"},
            {"MS", "Malay"},       {"NO", "Norwegian"},   {"FA", "Persian"},    {"PL", "Polish"},
            {"PT", "Portuguese"},  {"BR_PT", "Portuguese (Brazil)"}, {"RO", "Romanian"}, {"RU", "Russian"},
            {"SR", "Serbian"},     {"SK", "Slovak"},      {"SL", "Slovenian"},  {"ES", "Spanish"},
            {"SV", "Swedish"},     {"TL", "Tagalog"},     {"TA", "Tamil"},      {"TE", "Telugu"},
            {"TH", "Thai"},        {"TR", "Turkish"},     {"UK", "Ukrainian"},  {"UR", "Urdu"},
            {"VI", "Vietnamese"}};
        QVariantList rows;
        for (const auto &[code, name] : table)
            rows.append(QVariantMap{{QStringLiteral("code"), QLatin1String(code)},
                                    {QStringLiteral("name"), QLatin1String(name)}});
        return rows;
    }();
    return list;
}

namespace {

QList<SubDl::Result> searchPage(Client *client, QMap<QString, QString> params, int page) {
    if (page > 1) params.insert(QStringLiteral("page"), QString::number(page));
    QJsonObject json;
    // SubDL answers service_busy at busy moments
    for (int attempt = 0;; ++attempt) {
        const auto response = client->get(kApi, {}, params);
        json = response.toJsonObject();
        const bool busy = response.code <= 0 || response.code == 429 || response.code == 503
                          || isBusy(json["error"].toString());
        if (!busy) {
            if (response.code != 200) {
                const QString error = json["error"].toString();
                throw AppException(error.isEmpty() ? QObject::tr("SubDL answered HTTP %1.").arg(response.code) : error,
                                   QObject::tr("Subtitles"));
            }
            break;
        }
        if (attempt == 2 || client->isCancelled())
            throw AppException(response.code <= 0 ? QObject::tr("SubDL did not respond. Try again in a minute.")
                                                  : QObject::tr("SubDL is busy. Try again in a minute."),
                               QObject::tr("Subtitles"));
        const int wait = json["retryAfterSeconds"].toInt();
        client->sleep(wait > 0 ? qMin(wait, 8) * 1000 : 1500 * (attempt + 1));
    }

    if (json.isEmpty()) throw AppException(QObject::tr("SubDL returned an invalid response."), QObject::tr("Subtitles"));
    if (!json["status"].toBool()) {
        const QString error = json["error"].toString();
        if (isNoSubtitleMatch(error)) return {};
        throw AppException(error.isEmpty() ? QObject::tr("SubDL rejected the search.") : error, QObject::tr("Subtitles"));
    }

    QList<SubDl::Result> results;
    for (const QJsonValue &value : json["subtitles"].toArray()) {
        const QJsonObject release = value.toObject();
        for (const QJsonValue &file : release["unpack_files"].toArray()) {
            SubDl::Result r = fileToResult(file.toObject(), release);
            if (!r.fileId.isEmpty() && r.url.scheme() == QLatin1String("https")
                && r.url.host() == QLatin1String("dl.subdl.com"))
                results.append(r);
        }
    }
    return results;
}

}

SubDl::Query SubDl::parseQuery(QString text) {
    static const QRegularExpression separators(QStringLiteral("[._]+"));
    static const QRegularExpression ordinal(QStringLiteral(R"(\b(\d{1,2})(?:st|nd|rd|th)\s+season\b)"), QRegularExpression::CaseInsensitiveOption);
    text.replace(separators, QStringLiteral(" "));
    text = text.simplified();
    Query parsed;
    if (const auto match = ordinal.match(text); match.hasMatch()) {
        parsed.season = match.captured(1).toInt();
        text.remove(match.capturedStart(), match.capturedLength());
    }
    // a season in the show's own name goes before the one beside the episode
    for (int look = 0; look < 2 && parsed.episode == 0; ++look) {
        const SeasonEpisode found = seasonEpisodeIn(text);
        if (found.at < 0) break;
        if (parsed.season == 0) parsed.season = found.season;
        parsed.episode = found.episode;
        text.remove(found.at, found.length);
    }
    parsed.title = text.simplified();
    return parsed;
}

SubDl::Query SubDl::ofFile(QString name, int episode) {
    static const QRegularExpression separators(QStringLiteral("[._]+")), groups(QStringLiteral(R"(^(?:\s*\[[^\]]*\])+\s*)"));
    static const QRegularExpression noTitle(QStringLiteral(R"(^(?:e|ep|episode|s|season)?\s*\d*$)"), QRegularExpression::CaseInsensitiveOption);
    name = name.replace(separators, QStringLiteral(" ")).remove(groups);
    const QRegularExpression marker(QString::fromUtf8(
        R"((?:[\s-]+(?:s\d{1,2}\s*)?(?:e(?:p(?:isode)?)?\s*)?0*%1(?:v\d)?(?![\p{L}\d])|\s*第\s*0*%1\s*[話话集回]))").arg(episode),
        QRegularExpression::CaseInsensitiveOption);
    Query found = parseQuery(name.left(qMax<qsizetype>(0, marker.match(name).capturedStart())));
    if (noTitle.match(found.title).hasMatch()) found.title.clear();
    return found;
}

QList<SubDl::Result> SubDl::forEpisode(QList<Result> results, int season, int episode, const QString &episodeTitle) {
    static const QRegularExpression numbered(QStringLiteral(R"(^\s*(?:e|ep|episode)?\s*\d+\s*$)"),
                                             QRegularExpression::CaseInsensitiveOption);
    const QString title = episodeTitle.size() >= 3 && !numbered.match(episodeTitle).hasMatch()
                              ? squashed(episodeTitle) : QString();
    struct Ranked { Result result; int score; };
    QList<Ranked> kept;
    QSet<QString> seen;
    for (Result &r : results) {
        if (seen.contains(r.fileId)) continue;
        seen.insert(r.fileId);
        const SeasonEpisode named = seasonEpisodeFromName(r.name);
        if (r.episode <= 0) r.episode = named.episode;
        const int fileSeason = r.season > 0 ? r.season : named.season;
        if (r.episode > 0 && r.episode != episode) continue;
        if (season > 0 && fileSeason > 0 && fileSeason != season) continue;
        int score = r.episode == episode ? 4 : 0;
        if (named.episode == episode) score += 1;
        if (!title.isEmpty() && squashed(r.name).contains(title)) score += 2;
        if (season > 0 && fileSeason == season) score += 1;
        kept.append({r, score});
    }
    std::stable_sort(kept.begin(), kept.end(), [](const Ranked &a, const Ranked &b) { return a.score > b.score; });
    QList<Result> ordered;
    ordered.reserve(kept.size());
    for (const Ranked &ranked : std::as_const(kept)) ordered.append(ranked.result);
    return ordered;
}

bool SubDl::isShow(const Query &asked, const Hints &hints) {
    return !hints.show.isEmpty() && asked.title.compare(parseQuery(hints.show).title, Qt::CaseInsensitive) == 0;
}

QList<SubDl::Result> SubDl::search(Client *client, const Query &parsed,
                                   const QString &apiKey, const QString &languages, const Hints &hints, int pages) {
    if (apiKey.isEmpty())
        throw AppException(QObject::tr("No SubDL API key. Add one in Settings > Sound and text."), QObject::tr("Subtitles"));
    if (parsed.title.isEmpty()) return {};

    const bool sameShow = isShow(parsed, hints);
    const QStringList tmdb = sameShow ? hints.tmdb.split(QLatin1Char('/')) : QStringList();
    const bool byId = tmdb.size() == 2 && !tmdb[1].isEmpty();

    QMap<QString, QString> params = {
        {"api_key", apiKey},
        {"languages", languages},
        {"subs_per_page", "30"},
        {"unpack", "1"},
    };
    if (byId) {
        params.insert(QStringLiteral("tmdb_id"), tmdb[1]);
        params.insert(QStringLiteral("type"), tmdb[0]);
    } else {
        params.insert(QStringLiteral("film_name"), parsed.title);
        if (parsed.season > 0 || parsed.episode > 0) params.insert(QStringLiteral("type"), QStringLiteral("tv"));
    }
    if (parsed.season > 0) params.insert(QStringLiteral("season_number"), QString::number(parsed.season));
    if (parsed.episode > 0) params.insert(QStringLiteral("episode_number"), QString::number(parsed.episode));

    const bool knownEpisode = sameShow && parsed.episode == hints.episode && (parsed.season == hints.season || hints.season <= 0);
    const auto fetch = [&] {
        QList<Result> results;
        for (int page = 1; page <= (parsed.episode > 0 ? pages : 1); ++page) {
            QList<Result> batch;
            try {
                batch = searchPage(client, params, page);
            } catch (const AppException &e) {
                // a later page failing still leaves the first ones to pick from
                if (page == 1) throw;
                logWarn() << "Subtitles" << "SubDL page" << page << "failed:" << e.what();
                break;
            }
            if (batch.isEmpty() || client->isCancelled()) break;
            results += batch;
        }
        return parsed.episode > 0 ? forEpisode(results, parsed.season, parsed.episode, knownEpisode ? hints.episodeTitle : QString()) : results;
    };
    QList<Result> results = fetch();
    if (results.isEmpty() && params.remove(QStringLiteral("episode_number")) > 0) results = fetch();
    if (results.isEmpty() && params.remove(QStringLiteral("season_number")) > 0) {
        if (!byId) params.remove(QStringLiteral("type"));
        results = fetch();
    }
    const QStringList order = languages.split(QLatin1Char(','));
    std::stable_sort(results.begin(), results.end(), [&order](const Result &a, const Result &b) { return order.indexOf(a.language) < order.indexOf(b.language); });
    return results;
}

QList<SubDl::Result> SubDl::searchJimaku(Client *client, const Query &asked, const QString &apiKey, const Hints &hints) {
    if (asked.title.isEmpty() || (isShow(asked, hints) && !hints.spoken.isEmpty() && hints.spoken != QLatin1String("ja"))) return {};
    Client plain = *client;
    plain.setBypassEnabled(false);
    const auto ask = [&](const QString &path, const QMap<QString, QString> &params) {
        for (int attempt = 0;; ++attempt) {
            const auto response = plain.get(QLatin1String(kJimaku) + path, {{"Authorization", apiKey}, {"User-Agent", "VideoPlayer/1.0"}}, params);
            const bool broke = response.code <= 0 || (response.code == 200 && !response.error.isEmpty());
            if (response.code == 200 && !broke) return response.toJsonArray();
            if (response.code == 429 && attempt == 0 && !plain.isCancelled()) {
                plain.sleep(qBound(500, int(response.header("x-ratelimit-reset-after").toDouble() * 1000), 10000));
                continue;
            }
            throw AppException(response.code == 401 ? QObject::tr("Jimaku did not accept the key. Check it in Settings > Sound and text.")
                               : broke ? QObject::tr("Jimaku did not respond. Try again in a minute.")
                                       : QObject::tr("Jimaku answered HTTP %1.").arg(response.code), QObject::tr("Subtitles"));
        }
    };

    QList<qint64> entries;
    const auto take = [&](const QJsonArray &list, bool byName) {
        for (const QJsonValue &entry : list) {
            const QStringList names{entry["name"].toString(), entry["english_name"].toString(), entry["japanese_name"].toString()};
            if (entries.size() < 2 && (!byName || SkipTimes::namesMatch(names, asked.title))) entries << entry["id"].toInteger();
        }
    };
    const auto search = [&](const char *anime, const char *key, const QString &value) {
        return ask(QStringLiteral("/entries/search"), {{"anime", QLatin1String(anime)}, {QLatin1String(key), value}});
    };
    // a drama can share its name with an anime, so its own number goes first
    if (const QStringList tmdb = isShow(asked, hints) ? hints.tmdb.split(QLatin1Char('/')) : QStringList(); tmdb.size() == 2)
        take(search("false", "tmdb_id", tmdb.join(QLatin1Char(':'))), false);
    // each season of an anime has a number of its own at AniList, which Jimaku files it under
    QStringList titles{asked.title};
    if (asked.season > 1) titles.prepend(QStringLiteral("%1 Season %2").arg(asked.title).arg(asked.season));
    int asks = 0;
    Client anilist = plain.withSession(QStringLiteral("anilist"));
    for (const QString &title : std::as_const(titles)) {
        if (!entries.isEmpty() || asks > 0 || client->isCancelled()) break;
        QList<SkipTimes::Candidate> shows;
        try {
            shows = SkipTimes::searchCandidates(anilist, title);
        } catch (const AppException &e) {
            logWarn() << "Subtitles" << "AniList:" << e.what();
            break;
        }
        // what comes after a later season is most often the first
        const int most = asked.season > 1 ? 1 : 2;
        for (const SkipTimes::Candidate &show : std::as_const(shows))
            if (entries.isEmpty() && show.anilistId > 0 && SkipTimes::namesMatch(show.names, asked.title) && ++asks <= most)
                take(search("true", "anilist_id", QString::number(show.anilistId)), false);
    }
    if (asked.season <= 1 || asks == 0)
        for (const char *anime : {"true", "false"})
            if (entries.isEmpty()) take(search(anime, "query", asked.title), true);

    static const QStringList kinds{"srt", "ass", "ssa", "vtt"};
    QList<Result> results;
    for (const qint64 entry : std::as_const(entries)) {
        QMap<QString, QString> params;
        if (asked.episode > 0) params.insert(QStringLiteral("episode"), QString::number(asked.episode));
        for (const QJsonValue &file : ask(QStringLiteral("/entries/%1/files").arg(entry), params)) {
            Result r;
            r.source = QStringLiteral("Jimaku");
            r.name = file["name"].toString();
            r.url = QUrl(file["url"].toString());
            r.fileId = r.url.toString();
            r.language = QStringLiteral("JA");
            r.episode = asked.episode;
            r.size = file["size"].toInteger();
            if (kinds.contains(QFileInfo(r.name).suffix().toLower()) && r.url.scheme() == QLatin1String("https")
                && r.url.host() == QLatin1String("jimaku.cc"))
                results.append(r);
        }
    }
    return results;
}

QString SubDl::cachePath(const QString &fileId) {
    const QString key = QString::fromLatin1(QCryptographicHash::hash(fileId.toUtf8(), QCryptographicHash::Sha256).toHex());
    return Settings::tempDir() + QStringLiteral("/subtitles/") + key + QStringLiteral(".srt");
}

QString SubDl::fetch(Client *client, const Result &result) {
    const QString path = cachePath(result.fileId);
    if (const qint64 cached = QFileInfo(path).size();
        cached > 0 && (result.size <= 0 || cached == result.size))
        return path;

    const auto response = client->getBytes(result.url.toString());
    if (response.code != 200 || response.bytes.isEmpty())
        throw AppException(QObject::tr("Could not download %1.").arg(result.name), QObject::tr("Subtitles"));

    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        throw AppException(QObject::tr("Could not save the subtitle."), QObject::tr("Subtitles"));
    if (file.write(response.bytes) != response.bytes.size() || !file.commit())
        throw AppException(QObject::tr("Could not save the subtitle."), QObject::tr("Subtitles"));
    return path;
}

namespace {

// how alike two releases are, from 0 to 1; what sets their episodes apart weighs on all alike
double likeness(const QString &one, const QString &other) {
    const auto words = [](const QString &release) {
        static const QRegularExpression apart(QStringLiteral(R"([^\p{L}\p{N}]+)"));
        const QStringList list = release.toLower().split(apart, Qt::SkipEmptyParts);
        return QSet<QString>(list.cbegin(), list.cend());
    };
    const QSet<QString> a = words(one), b = words(other);
    const double shared = double((a & b).size()), all = double(a.size() + b.size()) - shared;
    return all > 0 ? shared / all : 0;
}

}

namespace {

// the alphabet of a language as Cues::scriptLanguage names it, empty for the Latin one
QString lettersOf(const QString &language) {
    static const QHash<QString, QString> letters{
        {"zh", "zh"}, {"ja", "ja"}, {"ko", "ko"}, {"th", "th"}, {"he", "he"}, {"el", "el"}, {"ru", "ru"}, {"uk", "ru"}, {"bg", "ru"},
        {"sr", "ru"}, {"mk", "ru"}, {"be", "ru"}, {"ar", "ar"}, {"fa", "ar"}, {"ur", "ar"}, {"hi", "hi"}, {"mr", "hi"}, {"ne", "hi"}};
    return letters.value(language.section(QLatin1Char('-'), 0, 0));
}

}

bool FindRequest::possible() const {
    return !hints.show.isEmpty() && (!subdlKey.isEmpty() || (!jimakuKey.isEmpty() && language == QLatin1String("ja")));
}

FoundSubtitle findSubtitle(Client &client, const FindRequest &request) {
    const SubDl::Query named = SubDl::parseQuery(request.hints.show);
    const SubDl::Query asked{named.title, request.hints.season > 0 ? request.hints.season : named.season, request.hints.episode};
    const QStringList followed = request.release.split(QLatin1Char('\t'));
    // Jimaku knows Japanese best; the last episode's source goes first
    QStringList sources;
    if (!request.jimakuKey.isEmpty() && request.language == QLatin1String("ja")) sources << QStringLiteral("Jimaku");
    if (!request.subdlKey.isEmpty()) sources << QStringLiteral("SubDL");
    std::stable_partition(sources.begin(), sources.end(), [&](const QString &source) { return source == followed.first(); });

    const auto rank = [&](const SubDl::Result &r) {
        const QString origin = r.origin();
        const bool author = !r.author.isEmpty() && r.source == followed.first() && r.author == followed.value(1);
        // SubDL calls both Chinese scripts by one name
        const QString told = TrackLanguage::of(SubDl::languageOf(r.language), r.name + QLatin1Char(' ') + r.releaseName);
        const double script = told == request.language ? 0.5 : TrackLanguage::same(told, request.language) ? 0 : -0.5;
        // a few lines of a film fit as well as all of them
        static const QRegularExpression few(QStringLiteral(R"((?<![a-z])(forced|foreign|signs)(?![a-z]))"), QRegularExpression::CaseInsensitiveOption);
        return author + script + likeness(origin.section(QLatin1Char('\t'), 2), followed.value(2)) - 0.1 * r.hearingImpaired
               - 0.5 * few.match(r.name).hasMatch();
    };
    FoundSubtitle spare;
    for (const QString &source : std::as_const(sources)) {
        QList<SubDl::Result> results;
        try {
            results = source == QLatin1String("Jimaku")
                ? SubDl::searchJimaku(&client, asked, request.jimakuKey, request.hints)
                : SubDl::search(&client, asked, request.subdlKey, Settings::subdlCodes(request.language), request.hints, 1);
        } catch (const AppException &e) {
            if (client.isCancelled()) return {};
            e.log("Subtitles");
            spare.problem = e.message();
            continue;
        }
        std::stable_sort(results.begin(), results.end(), [&](const SubDl::Result &a, const SubDl::Result &b) { return rank(a) > rank(b); });
        logInfo() << "Subtitles" << source << "has" << results.size() << request.language << "for" << asked.title << asked.season << asked.episode;
        for (const SubDl::Result &r : results.first(qMin<qsizetype>(4, results.size()))) {
            QString path;
            try {
                path = SubDl::fetch(&client, r);
            } catch (const AppException &e) {
                if (!client.isCancelled()) e.log("Subtitles");
                spare.problem = e.message();
            }
            if (client.isCancelled()) return {};
            QFile file(path);
            if (path.isEmpty() || !file.open(QIODevice::ReadOnly)) continue;
            const CueSheet sheet = Cues::parse(Cues::decode(file.readAll(), request.language));
            // its words say whether it is what its label promises
            const auto speaks = [&request](const QString &told) {
                if (told.isEmpty()) return lettersOf(request.language).isEmpty();
                const QString lang = TrackLanguage::truer(request.language, told), chinese = QStringLiteral("zh");
                return lang == request.language || (lang.startsWith(chinese) && request.language.startsWith(chinese));
            };
            const bool otherHalf = !sheet.other.isEmpty() && !speaks(sheet.lang);
            const QString script = otherHalf ? sheet.otherLang : sheet.lang;
            const bool right = speaks(script);
            const CueFit fit = right ? Cues::fit(otherHalf ? sheet.other : sheet.cues, request.reference) : CueFit{};
            logInfo() << "Subtitles" << r.source << r.name << (fit.good ? "fits:" : right ? "keeps another time:" : "is in another language:")
                      << QString::asprintf("%.0f%%, %.2f s", fit.share * 100, fit.shift);
            if (!fit.good) continue;
            const bool chinese = script.startsWith(QLatin1String("zh-"));
            const FoundSubtitle found{path, r.name, r.origin(), chinese ? script : request.language, fit, {}};
            if (!chinese || TrackLanguage::same(script, request.language)) return found;
            // the other Chinese script is better than none
            if (spare.path.isEmpty()) spare = found;
        }
    }
    return spare;
}

namespace {

QStringList releaseTags(const QString &text) {
    constexpr int kMaxTags = 4;
    struct Pattern { QRegularExpression re; const char *suffix; };
    static const Pattern patterns[] = {
        {QRegularExpression(R"(\b(2160p|1440p|1080p|720p|480p)\b)", QRegularExpression::CaseInsensitiveOption), ""},
        {QRegularExpression(R"(\b(BluRay|BDRip|BRRip|WEB-?DL|WEBRip|HDTV|DVDRip|REMUX)\b)", QRegularExpression::CaseInsensitiveOption), ""},
        {QRegularExpression(R"(\b(x265|x264|HEVC|AVC)\b)", QRegularExpression::CaseInsensitiveOption), ""},
        {QRegularExpression(R"(\b(\d{2}(?:\.\d{1,3})?)\s*FPS\b)", QRegularExpression::CaseInsensitiveOption), " fps"},
    };

    QStringList tags;
    for (const Pattern &p : patterns) {
        auto it = p.re.globalMatch(text);
        while (it.hasNext() && tags.size() < kMaxTags) {
            const QString tag = it.next().captured(1) + QLatin1String(p.suffix);
            if (!tags.contains(tag, Qt::CaseInsensitive)) tags.append(tag);
        }
    }
    return tags;
}

// the chip beside it says the language
QString prettyName(const QString &name, const QString &language) {
    static const QRegularExpression extension(R"(\.(srt|ass|ssa|vtt|sub|txt)$)", QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression last(R"([.\s_-]+([a-z]{2,10}(?:-[a-z]{2,4})?)$)", QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression separators(R"([._]+)");
    QString s = name;
    s.remove(extension);
    if (const auto match = last.match(s); match.hasMatch()
        && TrackLanguage::same(TrackLanguage::of(match.captured(1)).section(QLatin1Char('-'), 0, 0), language.section(QLatin1Char('-'), 0, 0)))
        s.truncate(match.capturedStart());
    s.replace(separators, QStringLiteral(" "));
    return s.simplified();
}

}

SubtitleSearch::SubtitleSearch(QObject *parent) : QAbstractListModel(parent) {
    connect(&m_searchWatcher, &QFutureWatcher<Outcome>::finished, this, [this]() {
        if (!m_searchCancel.isCancelled()) {
            const Outcome outcome = m_searchWatcher.result();
            if (outcome.error.isEmpty()) {
                setResults(outcome.results);
                m_searched = m_searching;
            }
            setError(outcome.error);
        }
        emit isLoadingChanged();
    });
    connect(&m_fetchWatcher, &QFutureWatcher<void>::finished, this, [this] {
        const QString fileId = std::exchange(m_queuedFileId, QString());
        const int row = fileId.isEmpty() ? -1 : rowForFileId(fileId);
        if (row < 0) return;
        m_rows[row].fetching = false;
        if (const auto *player = mpv(); player && player->episodeKey() == m_queuedFor) use(row, m_rows[row].asked);
        else emit dataChanged(index(row), index(row), {FetchingRole});
    });
}

void SubtitleSearch::setError(const QString &error) {
    if (m_error == error) return;
    m_error = error;
    emit errorChanged();
}

MpvPlayer *SubtitleSearch::mpv() {
    auto *player = MpvPlayer::instance();
    if (player && !m_mpvConnected) {
        m_mpvConnected = true;
        connect(player->subtitles(), &Subtitles::slotsChanged, this, &SubtitleSearch::refreshSlots);
    }
    return player;
}

SubtitleSearch::~SubtitleSearch() {
    m_searchCancel.cancel();
    m_fetchCancel.cancel();
    waitFor(m_searchWatcher, "SubtitleSearch search");
    waitFor(m_fetchWatcher,  "SubtitleSearch fetch");
}

int SubtitleSearch::rowForFileId(const QString &fileId) const {
    for (int i = 0; i < m_rows.size(); ++i)
        if (m_rows[i].result.fileId == fileId) return i;
    return -1;
}

int SubtitleSearch::slotFor(const QString &localPath) {
    auto *player = mpv();
    return !player || localPath.isEmpty() ? 0 : player->subtitles()->slotOf(QUrl::fromLocalFile(localPath));
}

void SubtitleSearch::refreshSlots() {
    bool changed = false;
    for (Row &row : m_rows) {
        const int slot = slotFor(row.localPath);
        if (slot != row.slot) { row.slot = slot; changed = true; }
    }
    if (changed)
        emit dataChanged(index(0), index(m_rows.size() - 1), {SlotRole});
}

int SubtitleSearch::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_rows.size();
}

QVariant SubtitleSearch::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const Row &row = m_rows[index.row()];
    switch (role) {
    case DisplayNameRole: return row.displayName;
    // most files are named after their release
    case ReleaseRole:     return squashed(row.result.name).contains(squashed(row.result.releaseName)) ? QString() : row.result.releaseName;
    case LanguageRole:    return row.result.language;
    case AuthorRole:      return row.result.author;
    case EpisodeRole:     return row.result.episode > 0 ? QString("E%1").arg(row.result.episode) : QString();
    case HiRole:          return row.result.hearingImpaired;
    case TagsRole:        return row.tags;
    case SlotRole:        return row.slot;
    case FetchingRole:    return row.fetching;
    case SourceRole:      return row.result.source;
    default:              return {};
    }
}

QHash<int, QByteArray> SubtitleSearch::roleNames() const {
    return {{DisplayNameRole, "displayName"}, {ReleaseRole,   "release"},
            {LanguageRole,    "language"},    {AuthorRole,    "author"},
            {EpisodeRole,     "episodeLabel"},{HiRole,        "hearingImpaired"},
            {TagsRole,        "tags"},        {SlotRole,      "slot"},
            {FetchingRole,    "fetching"},    {SourceRole,    "source"}};
}

void SubtitleSearch::setResults(const QList<SubDl::Result> &results) {
    QList<Row> rows;
    rows.reserve(results.size());
    for (const SubDl::Result &r : results) {
        Row row{r, prettyName(r.name, SubDl::languageOf(r.language)), releaseTags(r.releaseName + QChar(' ') + r.name), {}, 0, false};
        if (const QString cached = SubDl::cachePath(r.fileId); QFileInfo(cached).size() > 0) {
            row.localPath = cached;
            row.slot = slotFor(cached);
        }
        rows.append(std::move(row));
    }

    beginResetModel();
    m_rows = std::move(rows);
    endResetModel();
    emit countChanged();
}

namespace {

// SubDL mislabels whole uploads, which only the words of a file here can tell
QString trueLanguage(const SubDl::Result &result) {
    QFile file(SubDl::cachePath(result.fileId));
    if (!file.open(QIODevice::ReadOnly)) return result.language;
    const QString said = SubDl::languageOf(result.language);
    const CueSheet sheet = Cues::parse(Cues::decode(file.readAll(), said));
    const QString told = TrackLanguage::truer(said, sheet.lang);
    if (TrackLanguage::same(said, told) || TrackLanguage::same(said, sheet.otherLang)) return result.language;
    return Settings::subdlCodes(told).section(QLatin1Char(','), 0, 0);
}

// one file speaks for its upload, so the first of each near the top is read before the list shows
void checkLanguages(const Client &client, QList<SubDl::Result> &results, const QString &languages) {
    constexpr int kUploads = 8;
    QHash<QString, QFuture<QString>> reading;
    for (const SubDl::Result &result : std::as_const(results)) {
        if (result.source != QLatin1String("SubDL") || reading.contains(result.upload()) || reading.size() == kUploads) continue;
        reading.insert(result.upload(), QtConcurrent::run([result, own = client]() mutable {
            try {
                (void)SubDl::fetch(&own, result);
            } catch (const AppException &e) {
                if (!own.isCancelled()) e.log("Subtitles");
            }
            return trueLanguage(result);
        }));
    }
    results.removeIf([&](const SubDl::Result &result) {
        const auto read = reading.constFind(result.upload());
        const QString told = read != reading.cend() ? read->result() : result.language;
        return !SubDl::asked(languages, SubDl::languageOf(told == result.language ? trueLanguage(result) : told));
    });
}

struct Asked { QString query, languages, subdlKey, jimakuKey; };

Asked askedNow(const QString &query) {
    const Settings &settings = Settings::instance();
    return {query.trimmed(), settings.subdlLanguages(), settings.subdlApiKey(), settings.jimakuApiKey()};
}

// the same words for another episode are another search
QString named(const Asked &asked, const QVariantMap &hints) {
    QStringList parts{asked.query, asked.languages, asked.subdlKey, asked.jimakuKey};
    for (const char *hint : {"show", "season", "episode"}) parts << hints.value(QLatin1String(hint)).toString();
    return parts.join(QChar(0x1f));
}

}

void SubtitleSearch::search(const QString &query, const QVariantMap &hintMap) {
    const Asked asked = askedNow(query);
    const SubDl::Hints hints{hintMap.value("show").toString(), hintMap.value("tmdb").toString(),
                             hintMap.value("title").toString(), hintMap.value("season").toInt(),
                             hintMap.value("episode").toInt(), hintMap.value("spoken").toString()};
    if (asked.query.isEmpty()) return;

    m_query = asked.query;
    m_languages = asked.languages;
    m_searching = named(asked, hintMap);
    emit queryChanged();
    // what another episode's search found would load under this one
    if (m_searching != m_searched) {
        m_searched.clear();
        setResults({});
    }

    const bool jimaku = !asked.jimakuKey.isEmpty() && asked.languages.split(QLatin1Char(',')).contains(QLatin1String("JA"));
    if (asked.subdlKey.isEmpty() && !jimaku) {
        m_searchCancel.cancel();
        setError(tr("No SubDL API key. Add one in Settings > Sound and text."));
        return;
    }

    setError({});
    m_searchCancel.cancel();
    m_searchCancel = CancelToken{};
    m_searchWatcher.setFuture(QtConcurrent::run([asked, jimaku, hints, cancel = m_searchCancel] {
        Client client(cancel);
        Outcome outcome;
        const SubDl::Query parsed = SubDl::parseQuery(asked.query);
        const auto add = [&](auto &&from) {
            try {
                outcome.results += from();
            } catch (const AppException &e) {
                if (cancel.isCancelled()) return;
                e.log("Subtitles");
                outcome.error = e.message();
            } catch (const std::exception &e) {
                logWarn() << "Subtitles" << e.what();
                outcome.error = QObject::tr("Could not search for subtitles.");
            }
        };
        if (!asked.subdlKey.isEmpty()) add([&] { return SubDl::search(&client, parsed, asked.subdlKey, asked.languages, hints); });
        if (jimaku) {
            // Jimaku's go among SubDL's Japanese results, wherever that language ranks
            const QList<SubDl::Result> found = std::exchange(outcome.results, {});
            add([&] { return SubDl::searchJimaku(&client, parsed, asked.jimakuKey, hints); });
            const QStringList order = asked.languages.split(QLatin1Char(','));
            outcome.results += found;
            std::stable_sort(outcome.results.begin(), outcome.results.end(), [&order](const SubDl::Result &a, const SubDl::Result &b) {
                return order.indexOf(a.language) < order.indexOf(b.language);
            });
        }
        // results from one source outweigh the other's error
        if (!outcome.results.isEmpty()) outcome.error.clear();
        checkLanguages(client, outcome.results, asked.languages);
        return outcome;
    }));
    emit isLoadingChanged();
}

void SubtitleSearch::use(int row, int slot) {
    if (row < 0 || row >= m_rows.size()) return;
    auto *player = mpv();
    if (!player || (player->state() == MpvPlayer::Stopped && !player->isLoading())) {
        MainWindow::instance().reportInfo(tr("Play something first."));
        return;
    }

    // Settings > Files and data empties the cache under a list still on screen
    if (!m_rows[row].localPath.isEmpty() && QFileInfo(m_rows[row].localPath).size() <= 0) m_rows[row].localPath.clear();
    m_rows[row].asked = slot;
    if (!m_rows[row].localPath.isEmpty()) {
        open(m_rows[row]);
        return;
    }
    // the last pick waits for the running fetch, unless that is its own
    const bool running = m_rows[row].fetching && m_rows[row].result.fileId != m_queuedFileId;
    if (running || m_fetchWatcher.isRunning()) {
        if (const int queued = rowForFileId(m_queuedFileId); queued >= 0 && queued != row) {
            m_rows[queued].fetching = false;
            emit dataChanged(index(queued), index(queued), {FetchingRole});
        }
        m_queuedFileId = running ? QString() : m_rows[row].result.fileId;
        m_queuedFor = player->episodeKey();
        m_rows[row].fetching = true;
        emit dataChanged(index(row), index(row), {FetchingRole});
        return;
    }
    fetch(row);
}

void SubtitleSearch::open(const Row &row) {
    // while another server opens there is no file yet to put it on
    if (auto *player = mpv(); player->isLoading()) {
        connect(player, &MpvPlayer::fileLoaded, this, [this, row, episode = player->episodeKey()] {
            if (mpv()->episodeKey() == episode) open(row);
        }, Qt::SingleShotConnection);
        return;
    }
    mpv()->subtitles()->open(QUrl::fromLocalFile(row.localPath), row.result.name, SubDl::languageOf(row.result.language), row.result.origin(), row.asked);
}

void SubtitleSearch::fetch(int row) {
    const SubDl::Result result = m_rows[row].result;
    m_rows[row].fetching = true;
    emit dataChanged(index(row), index(row), {FetchingRole});

    m_fetchCancel = CancelToken{};
    const QString episode = mpv() ? mpv()->episodeKey() : QString();
    m_fetchWatcher.setFuture(QtConcurrent::run([this, result, episode, cancel = m_fetchCancel] {
        Client client(cancel);
        QString path;
        try {
            path = SubDl::fetch(&client, result);
        } catch (const std::exception &e) {
            logWarn() << "Subtitles" << e.what();
            if (!cancel.isCancelled()) MainWindow::instance().reportWarning(QString::fromUtf8(e.what()), tr("Subtitles"));
        }
        const QString language = trueLanguage(result);
        QMetaObject::invokeMethod(this, [this, result, language, path, episode] {
            const int row = rowForFileId(result.fileId);
            if (row < 0) return;
            m_rows[row].fetching = false;
            m_rows[row].localPath = path;
            emit dataChanged(index(row), index(row), {FetchingRole, SlotRole});
            auto *player = mpv();
            const bool wanted = !path.isEmpty() && player && player->episodeKey() == episode;
            if (!SubDl::asked(m_languages, SubDl::languageOf(language))) leaveOut(row, language, wanted);
            // the search that runs by itself may have shown it meanwhile
            else if (wanted && !player->subtitles()->isOn(QUrl::fromLocalFile(path), m_rows[row].asked)) open(m_rows[row]);
        }, Qt::QueuedConnection);
    }));
}

void SubtitleSearch::leaveOut(int row, const QString &language, bool tryNext) {
    const SubDl::Result left = m_rows[row].result;
    const int slot = m_rows[row].asked;
    for (int i = count() - 1; i >= 0; --i) {
        if (m_rows[i].result.upload() != left.upload()) continue;
        beginRemoveRows({}, i, i);
        m_rows.removeAt(i);
        endRemoveRows();
        if (i < row) --row;
    }
    emit countChanged();
    if (!tryNext) return;
    int next = -1;
    for (int i = 0; i < count() && next < 0; ++i)
        if (const int at = (row + i) % count(); m_rows[at].result.language == left.language && m_rows[at].slot == 0) next = at;
    mpv()->showText((next < 0 ? tr("That one is in %1 · no other found") : tr("That one is in %1 · trying the next"))
                        .arg(TrackLanguage::displayName(SubDl::languageOf(language))), QStringLiteral("captions"));
    if (next >= 0) use(next, slot);
}

void SubtitleSearch::searchIfNew(const QString &query, const QVariantMap &hints) {
    const QString asked = named(askedNow(query), hints);
    // the panel asks as its page is picked and again as it opens
    if (asked != m_searched && !(isLoading() && asked == m_searching)) search(query, hints);
}
