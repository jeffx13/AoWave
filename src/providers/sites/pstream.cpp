#include "providers/sites/pstream.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "providers/showdata.h"
#include "net/hlsproxy.h"
#include <QDate>
#include <QJsonArray>
#include <QtConcurrent/QtConcurrentRun>

namespace {

constexpr const char *kTmdb   = "https://api.themoviedb.org/3";
constexpr const char *kImage  = "https://image.tmdb.org/t/p/w500";
constexpr const char *kSubs   = "https://sub.vdrk.site/v1";
constexpr int kAppendLimit    = 19;   // TMDB caps append_to_response at 20

// series is a resolver's word for one; origin is the player's, which the stream host wants
struct Backend { const char *name, *base, *series, *origin; };
constexpr Backend kBackends[] = {
    {"Lil",  "https://lil.raccoonunbutteredbagel.zip",  "show", ""},
    {"Rock", "https://rock.raccoonunbutteredbagel.zip", "tv",   "https://vidrock.to"},
    {"Ly",   "https://ly.raccoonunbutteredbagel.zip",   "tv",   "https://vidly.pro"},
};

bool splitLink(const QString &link, QString &kind, QString &id) {
    const auto parts = link.split('/', Qt::SkipEmptyParts);
    if (parts.size() < 2) return false;
    kind = parts[0];
    id   = parts[1];
    return kind == QLatin1String("movie") || kind == QLatin1String("tv");
}

QString trimIndex(const QString &label) {
    QString base = label;
    while (!base.isEmpty() && base.back().isDigit()) base.chop(1);
    return base.trimmed();
}

}

PStream::PStream(QObject *parent) : Provider(parent) {
    m_headers = {
        {"User-Agent", kFirefoxUserAgent},
        {"Accept-Language", "en-US,en;q=0.5"},
        {"Origin",  "https://aether.st"},
        {"Referer", "https://aether.st/"},
        {"Accept",  "application/json"},
    };
    m_token = Settings::instance().value(
        "pstream/token",
        "eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI1YjEwYWNhZDFhNjY3ZTQwMDEyMGVjMTc1ZDBjZTFmZCIsIm5iZiI6"
        "MTcyNDk1Mjg3MC45NDA4NDcsInN1YiI6IjY2ZDBhOTgyODQ1OWYzM2FmMjBmYjdkNSIsInNjb3BlcyI6WyJh"
        "cGlfcmVhZCJdLCJ2ZXJzaW9uIjoxfQ.ScGHs1VZTLGpUKWPG7EA-2T29OPcqW_qpJjKL5Yhrjc").toString();
}

// the app's language as TMDB writes it
static QString shownLanguage() {
    static const QHash<QString, QString> codes{{"zh_CN", "zh-CN"}, {"zh_TW", "zh-TW"}, {"ja", "ja-JP"}, {"ko", "ko-KR"}};
    return codes.value(Settings::instance().uiLanguage(), QStringLiteral("en-US"));
}

QJsonObject PStream::tmdb(Client *client, const QString &path, QMap<QString, QString> params) const {
    if (!params.contains("language")) params.insert("language", "en-US");
    auto headers = m_headers;
    headers["Authorization"] = "Bearer " + m_token;
    return client->get(kTmdb + path, headers, params).toJsonObject();
}

// a one-kind list omits the kind in its entries; a search names each, people included
QList<ShowData> PStream::collect(const QJsonArray &results, const QString &listed) const {
    QList<ShowData> shows;
    shows.reserve(results.size());
    for (const auto &v : results) {
        const auto r = v.toObject();
        const QString kind = r["media_type"].toString(listed);
        const bool movie = kind == QLatin1String("movie");
        if (!movie && kind != QLatin1String("tv")) continue;
        const int id = r["id"].toInt();
        const QString title = r[movie ? "title" : "name"].toString();
        if (id <= 0 || title.isEmpty()) continue;
        const QString poster = r["poster_path"].toString();
        const QString date = r[movie ? "release_date" : "first_air_date"].toString();
        ShowData &show = shows.emplaceBack(title, QStringLiteral("%1/%2").arg(kind, QString::number(id)),
                                           poster.isEmpty() ? QString() : kImage + poster,
                                           const_cast<PStream *>(this), date.left(4),
                                           movie ? ShowData::Movie : ShowData::TvSeries);
        if (const double vote = r["vote_average"].toDouble(); vote > 0) show.score = QString::number(vote, 'f', 1);
    }
    return shows;
}

QList<ShowData> PStream::search(Client *client, const QString &query, int page) {
    const QJsonArray results = tmdb(client, "/search/multi", {{"query", query}, {"include_adult", "false"},
                                                              {"page", QString::number(page)}})["results"].toArray();
    QList<ShowData> shows = collect(results);
    const auto named = std::find_if(results.begin(), results.end(), [&query](const QJsonValue &one) {
        return one["media_type"].toString() == QLatin1String("person") && one["name"].toString().compare(query.trimmed(), Qt::CaseInsensitive) == 0;
    });
    if (page > 1 || named == results.end()) return shows;
    const QJsonObject work = tmdb(client, QStringLiteral("/person/%1/combined_credits").arg(named->toObject()["id"].toInteger()));
    QList<QJsonObject> parts;
    for (const char *side : {"cast", "crew"})
        for (const QJsonValue &one : work[QLatin1String(side)].toArray())
            if (!one["adult"].toBool()) parts << one.toObject();
    // the best known first
    std::stable_sort(parts.begin(), parts.end(), [](const QJsonObject &a, const QJsonObject &b) { return a["vote_count"].toInteger() > b["vote_count"].toInteger(); });
    QJsonArray sorted;
    for (const QJsonObject &one : std::as_const(parts)) sorted.append(one);
    QSet<QString> seen;
    for (const ShowData &show : std::as_const(shows)) seen.insert(show.link);
    for (const ShowData &show : collect(sorted)) {
        if (seen.contains(show.link)) continue;
        seen.insert(show.link);
        shows.append(show);
    }
    return shows;
}

QString PStream::poster(Client *client, const QString &title) const {
    const QJsonArray found = tmdb(client, "/search/multi", {{"query", title}, {"include_adult", "false"}})["results"].toArray();
    for (const QJsonValue &value : found) {
        const QJsonObject one = value.toObject();
        const QString picture = one["poster_path"].toString();
        for (const char *name : {"title", "name", "original_title", "original_name"})
            if (!picture.isEmpty() && one[QLatin1String(name)].toString().compare(title, Qt::CaseInsensitive) == 0)
                return QStringLiteral("https://image.tmdb.org/t/p/w780") + picture;
    }
    return {};
}

QString PStream::showUrl(const QString &link) const {
    QString kind, id;
    return splitLink(link, kind, id) ? QStringLiteral("https://aether.st/media/tmdb-%1-%2").arg(kind, id) : QString();
}

QString PStream::tmdbRef(const QString &showLink) const {
    QString kind, id;
    return splitLink(showLink, kind, id) ? kind + QLatin1Char('/') + id : QString();
}

QVariantList PStream::sorts(int ) const {
    return {option(QStringLiteral("latest"), tr("Latest")), option(QStringLiteral("popular"), tr("Popular")),
            option(QStringLiteral("rated"), tr("Top rated"), {{"figure", "score"}})};
}

QVariantList PStream::filterGroups(Client *client, int typeIndex) {
    const bool movie = typeIndex == 0;
    QVariantList genres;
    const QJsonArray list = tmdb(client, movie ? "/genre/movie/list" : "/genre/tv/list", {{"language", shownLanguage()}})["genres"].toArray();
    for (const QJsonValue &genre : list)
        genres.append(option(QString::number(genre["id"].toInt()), genre["name"].toString()));
    QVariantList groups{
        group(QStringLiteral("genre"), tr("Genre"), genres),
        group(QStringLiteral("year"), tr("Year"), yearOptions(QDate::currentDate().year(), 1950)),
        group(QStringLiteral("country"), tr("Country"),
              countryOptions({"US", "GB", "JP", "KR", "CN", "HK", "TW", "IN", "FR", "DE", "ES", "IT", "CA", "AU", "TH"})),
        group(QStringLiteral("language"), tr("Language"),
              languageOptions({"en", "ja", "ko", "zh", "cn", "fr", "es", "de", "it", "hi", "th", "pt"})),
    };
    if (!movie) groups.append(statusGroup({QStringLiteral("airing"), QStringLiteral("finished")}));
    return groups;
}

QList<ShowData> PStream::browse(Client *client, const BrowseRequest &request, int page) {
    const bool movie = request.typeIndex == 0;
    const QString kind = movie ? "movie" : "tv";
    const QString dated = movie ? "primary_release_date" : "first_air_date";
    QMap<QString, QString> params{{"include_adult", "false"}, {"page", QString::number(page)}};
    if (request.sort == QLatin1String("popular")) {
        params["sort_by"] = "popularity.desc";
    } else if (request.sort == QLatin1String("rated")) {
        // a floor keeps out titles a handful of perfect votes would put first
        params["sort_by"] = "vote_average.desc";
        params["vote_count.gte"] = "300";
    } else {
        params["sort_by"] = dated + ".desc";
        params[dated + ".lte"] = QDate::currentDate().toString(Qt::ISODate);
        // one vote keeps out the stubs nobody has seen
        params["vote_count.gte"] = "1";
    }
    if (const QString genre = request.filter("genre"); !genre.isEmpty()) params["with_genres"] = genre;
    if (const QString year = request.filter("year"); !year.isEmpty())
        params[movie ? "primary_release_year" : "first_air_date_year"] = year;
    if (const QString status = request.filter("status"); !status.isEmpty())
        params["with_status"] = status == "airing" ? "0" : "3|4";
    if (const QString country = request.filter("country"); !country.isEmpty()) params["with_origin_country"] = country;
    if (const QString language = request.filter("language"); !language.isEmpty())
        params["with_original_language"] = language;
    return collect(tmdb(client, "/discover/" + kind, params)["results"].toArray(), kind);
}

static QString picture(const QJsonValue &path, const char *size) {
    const QString file = path.toString();
    if (file.isEmpty()) return {};
    // a review's avatar may be a whole address behind the slash
    if (file.startsWith(QLatin1String("/http"))) return file.mid(1);
    return QStringLiteral("https://image.tmdb.org/t/p/%1%2").arg(QLatin1String(size), file);
}

void PStream::fillDetails(ShowData &show, const QJsonObject &json, bool movie) const {
    show.wideCover = picture(json["backdrop_path"], "w1280");
    const QJsonObject credits = json[movie ? "credits" : "aggregate_credits"].toObject();
    for (const QJsonValue &value : credits["cast"].toArray()) {
        if (show.cast.size() >= 30) break;
        const QJsonObject person = value.toObject();
        const QString role = movie ? person["character"].toString()
                                   : person["roles"].toArray().at(0).toObject()["character"].toString();
        show.cast.append({person["name"].toString(), role, picture(person["profile_path"], "w185")});
    }
    for (const QJsonValue &value : json["created_by"].toArray())
        show.crew.append({value["name"].toString(), tr("Creator"), picture(value["profile_path"], "w185")});
    const QMap<QString, QString> jobs{{"Director", tr("Director")}, {"Screenplay", tr("Screenplay")}, {"Writer", tr("Writer")},
                                      {"Novel", tr("Novel")}, {"Original Music Composer", tr("Music")}};
    if (movie)
        for (const QJsonValue &value : credits["crew"].toArray())
            if (const QString job = jobs.value(value["job"].toString()); !job.isEmpty())
                show.crew.append({value["name"].toString(), job, picture(value["profile_path"], "w185")});

    const QString original = json[movie ? "original_title" : "original_name"].toString();
    if (original != json[movie ? "title" : "name"].toString()) show.addFact("names", original);
    QStringList countries, companies, networks;
    for (const QJsonValue &value : json["origin_country"].toArray()) countries << value.toString();
    QStringList countryNames;
    for (const QVariant &country : countryOptions(countries)) countryNames << country.toMap().value("label").toString();
    show.addFact("region", countryNames.join(QStringLiteral(", ")));
    // xx is a film without words
    if (const QString language = json["original_language"].toString(); !language.isEmpty() && language != QLatin1String("xx"))
        show.addFact("language", languageName(language));
    for (const QJsonValue &value : json["production_companies"].toArray()) companies << value["name"].toString();
    show.addFact("studio", companies.mid(0, 3).join(QStringLiteral(", ")));
    for (const QJsonValue &value : json["networks"].toArray()) networks << value["name"].toString();
    show.addFact("network", networks.join(QStringLiteral(", ")));
    if (const int minutes = movie ? json["runtime"].toInt() : json["episode_run_time"].toArray().at(0).toInt(); minutes > 0)
        show.addFact("length", tr("%1 min").arg(minutes));
    show.addCount("ratings", json["vote_count"].toInteger());

    const QString kind = movie ? QStringLiteral("movie") : QStringLiteral("tv");
    for (const QJsonValue &value : json["recommendations"].toObject()["results"].toArray()) {
        const QJsonObject item = value.toObject();
        const QString itemKind = item["media_type"].toString(kind);
        show.related.append({item[itemKind == QLatin1String("movie") ? "title" : "name"].toString(),
                             itemKind + QLatin1Char('/') + QString::number(item["id"].toInteger()),
                             picture(item["poster_path"], "w342"),
                             item[itemKind == QLatin1String("movie") ? "release_date" : "first_air_date"].toString().left(4), true});
    }
}

CommentPage PStream::fetchComments(Client *client, const CommentRequest &request) {
    CommentPage page;
    QString kind, id;
    if (!request.parentId.isEmpty() || !splitLink(request.showLink, kind, id)) return page;
    const int at = qMax(1, request.cursor.toInt());
    const QJsonObject json = tmdb(client, QStringLiteral("/%1/%2/reviews").arg(kind, id), {{"page", QString::number(at)}});
    page.total = json["total_results"].toInteger(-1);
    for (const QJsonValue &value : json["results"].toArray()) {
        const QJsonObject review = value.toObject();
        Comment comment;
        comment.id = review["id"].toString();
        comment.author = review["author"].toString();
        const QJsonObject details = review["author_details"].toObject();
        comment.avatar = picture(details["avatar_path"], "w92");
        comment.text = review["content"].toString().replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
        comment.markdown = true;
        if (const double rating = details["rating"].toDouble(); rating > 0)
            comment.text.prepend(QStringLiteral("★ %1/10\n").arg(rating));
        comment.postedAt = QDateTime::fromString(review["created_at"].toString(), Qt::ISODateWithMs).toSecsSinceEpoch();
        page.comments.append(std::move(comment));
    }
    if (at < json["total_pages"].toInt()) page.next = QString::number(at + 1);
    return page;
}

PStream::Aired::Aired(const QJsonObject &series) {
    if (const QJsonValue last = series.value("last_episode_to_air"); last.isObject()) {
        season = last["season_number"].toInt();
        episode = last["episode_number"].toInt();
    }
    int earlier = 0, own = 0;
    for (const QJsonValue &v : series["seasons"].toArray()) {
        const int n = v["season_number"].toInt(-1), count = v["episode_count"].toInt();
        if (n > 0 && n < season) earlier += count;
        else if (n == season) own = count;
    }
    // a number past its own season's count runs on from the seasons before, as One Piece's does
    total = own > 0 && episode > own ? episode : earlier + episode;
}

// in the app's language, which the show itself comes with only by a second request for all of it
QStringList PStream::genreNames(Client *client, const QString &kind, const QJsonArray &genres) const {
    QHash<qint64, QString> shown;
    if (const QString language = shownLanguage(); !language.startsWith(QLatin1String("en")) && !genres.isEmpty())
        for (const QJsonValue &genre : tmdb(client, QStringLiteral("/genre/%1/list").arg(kind), {{"language", language}})["genres"].toArray())
            shown.insert(genre["id"].toInteger(), genre["name"].toString());
    QStringList names;
    for (const QJsonValue &genre : genres) {
        const QString own = shown.value(genre["id"].toInteger());
        names << (own.isEmpty() ? genre["name"].toString() : own);
    }
    return names;
}

// English where nobody has written it in the app's language
static QString overview(const QJsonObject &json) {
    const QString language = shownLanguage();
    for (const QJsonValue &one : json["translations"].toObject()["translations"].toArray())
        if (one["iso_639_1"].toString() + QLatin1Char('-') + one["iso_3166_1"].toString() == language)
            if (const QString text = one["data"].toObject()["overview"].toString(); !text.trimmed().isEmpty()) return text;
    return json["overview"].toString();
}

int PStream::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    QString kind, id;
    if (!splitLink(show.link, kind, id)) return 0;
    const bool isMovie = (kind == QLatin1String("movie"));
    show.type = isMovie ? ShowData::Movie : ShowData::TvSeries;

    QMap<QString, QString> more;
    if (parts.testFlag(Details))
        more.insert("append_to_response", isMovie ? "credits,recommendations,translations" : "aggregate_credits,recommendations,translations");
    auto json = tmdb(client, QStringLiteral("/%1/%2").arg(kind, id), more);
    if (json.isEmpty()) return 0;
    if (parts.testFlag(Details)) fillDetails(show, json, isMovie);
    const auto speak = [&show, language = json["original_language"].toString(), title = json[isMovie ? "original_title" : "original_name"].toString()] {
        if (!show.playlist()) return;
        show.playlist()->native = title;
        // TMDB's cn is Cantonese, and xx no words at all
        if (language != QLatin1String("xx"))
            show.playlist()->spoken = language == QLatin1String("cn") ? QStringLiteral("zh") : language;
    };

    if (isMovie) {
        if (parts.testFlag(Details)) {
            show.description = Html::fromPlainText(overview(json));
            show.releaseDate = json["release_date"].toString();
            show.status      = json["status"].toString();
            if (json["vote_average"].toDouble() > 0)
                show.score   = QString::number(json["vote_average"].toDouble(), 'f', 1);
            show.genres = genreNames(client, kind, json["genres"].toArray());
        }
        if (parts.testFlag(CountOnly)) return 1;
        if (parts.testFlag(Episodes))
            show.addFilm(show.link, json["title"].toString());
        speak();
        return 1;
    }

    if (parts.testFlag(Details)) {
        show.description = Html::fromPlainText(overview(json));
        show.status      = json["status"].toString();
        if (json["vote_average"].toDouble() > 0)
            show.score   = QString::number(json["vote_average"].toDouble(), 'f', 1);
        show.releaseDate = json["first_air_date"].toString();
        // a finished series gives its whole run, a running one its latest episode
        const QString last = json["last_air_date"].toString();
        if (show.ended() != 1) show.updateTime = last;
        else if (!show.releaseDate.isEmpty() && !last.isEmpty() && last != show.releaseDate) show.releaseDate += " to " + last;
        show.genres = genreNames(client, kind, json["genres"].toArray());
    }

    const Aired aired(json);
    show.nextEpisodeDay = QDate::fromString(json["next_episode_to_air"].toObject()["air_date"].toString(), Qt::ISODate);
    if (!parts.testFlag(Episodes)) return aired.total;

    QList<int> seasons;
    for (const auto &v : json["seasons"].toArray())
        if (const int n = v.toObject()["season_number"].toInt(-1); n > 0 && aired.reaches(n, 0)) seasons.append(n);
    std::sort(seasons.begin(), seasons.end());

    int count = 0;
    for (int i = 0; i < seasons.size(); i += kAppendLimit) {
        QStringList batch;
        for (int j = i; j < qMin(i + kAppendLimit, int(seasons.size())); ++j)
            batch << QStringLiteral("season/%1").arg(seasons[j]);
        auto bundle = tmdb(client, QStringLiteral("/tv/%1").arg(id),
                           {{"append_to_response", batch.join(',')}});
        if (bundle.isEmpty() && !client->isCancelled()) throw AppException(client->lastError(), name());
        for (const QString &key : std::as_const(batch)) {
            const auto episodes = bundle[key].toObject()["episodes"].toArray();
            for (const auto &v : episodes) {
                const auto e = v.toObject();
                const int sn = e["season_number"].toInt();
                const int en = e["episode_number"].toInt();
                if (en <= 0 || !aired.reaches(sn, en)) continue;
                show.addEpisode(sn, float(en),
                                QStringLiteral("tv/%1/%2/%3").arg(id).arg(sn).arg(en),
                                e["name"].toString());
                if (const auto added = show.playlist()->last()) {
                    if (const QString still = e["still_path"].toString(); !still.isEmpty())
                        added->thumbnail = QStringLiteral("https://image.tmdb.org/t/p/w300") + still;
                    const QDate airDate = QDate::fromString(e["air_date"].toString(), Qt::ISODate);
                    if (airDate.isValid()) added->airedAt = airDate.startOfDay().toSecsSinceEpoch();
                }
                ++count;
            }
        }
    }
    speak();
    if (count == 0 && aired.total == 0 && !client->isCancelled()) client->setLastError(tr("No episodes have aired yet."));
    return count > 0 ? count : aired.total;
}

QList<VideoServer> PStream::loadServers(Client * , const PlaylistItem *episode) const {
    QList<VideoServer> servers;
    for (const Backend &backend : kBackends) servers.emplaceBack(backend.name, episode->link);
    return servers;
}

Source PStream::extractSource(Client *client, VideoServer server) {
    Source source;

    QString kind, id;
    if (!splitLink(server.link, kind, id)) return source;
    const auto backend = std::find_if(std::begin(kBackends), std::end(kBackends),
                                      [&server](const Backend &b) { return server.name == QLatin1String(b.name); });
    if (backend == std::end(kBackends)) return source;
    const auto parts = server.link.split('/', Qt::SkipEmptyParts);
    const bool isMovie = (kind == QLatin1String("movie"));
    const QString suffix = isMovie ? QString()
                                   : QStringLiteral("/%1/%2").arg(parts.value(2), parts.value(3));

    const QString subsUrl = QStringLiteral("%1/%2/%3%4").arg(kSubs, kind, id, suffix);
    auto subsJob = QtConcurrent::run([this, subClient = *client, subsUrl]() mutable {
        return subClient.get(subsUrl, m_headers).toJsonArray();
    });

    // Lil reads its own source's pages first, which takes it up to 15 s
    const auto ask = [&] {
        return Client(*client).setTimeout(20000)
            .get(QStringLiteral("%1/%2/%3%4").arg(QLatin1String(backend->base), isMovie ? kind : QLatin1String(backend->series), id, suffix), m_headers);
    };
    auto response = ask();
    // a 500 is Lil's own slip, gone by the next ask
    if (response.code == 500) response = ask();
    const QJsonObject json = response.toJsonObject();
    const QJsonValue found = json.value("stream");
    const QString stream = found.toString(found["url"].toString());
    if (stream.isEmpty()) {
        subsJob.waitForFinished();
        if (client->isCancelled()) return source;
        logWarn() << "Sources" << name() + QLatin1Char(':') << backend->name << "has no stream for" << server.link
                  << response.code << response.errorBody.left(120);
        // an answer that broke off says nothing about the episode
        if (response.code >= 400 ? response.code < 500 && response.code != 429 : response.code > 0 && response.error.isEmpty())
            throw AppException(tr("P-Stream does not carry this episode. Try another provider."), name());
        throw AppException(tr("P-Stream did not respond. Try again in a minute."), name());
    }

    // Lil's link opens only under the name and language that asked for it
    for (const char *header : {"User-Agent", "Accept-Language"}) source.addHeader(header, m_headers.value(header));
    QString playUrl = stream;
    if (const QString origin = QLatin1String(backend->origin); !origin.isEmpty()) {
        source.addHeader("Origin", origin);
        source.addHeader("Referer", origin + '/');
        if (HlsProxy *proxy = HlsProxy::instance(); proxy && QUrl(stream).path().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive))
            playUrl = proxy->playlistUrl(stream, origin + '/', origin);
    } else {
        // past a burst, Lil's host hands out one piece every 2 s and refuses a longer queue
        source.connections = 4;
    }
    source.videos.emplaceBack(QUrl(playUrl), json["title"].toString());

    const QJsonArray subs = subsJob.result();
    QSet<QString> languages;
    for (const auto &v : subs) {
        const auto s = v.toObject();
        const QString file = s["file"].toString();
        const QString label = s["label"].toString();
        if (file.isEmpty() || label.isEmpty()) continue;
        const QString base = trimIndex(label);
        if (base.isEmpty() || languages.contains(base)) continue;
        languages.insert(base);
        source.subtitles.emplaceBack(QUrl(file), base, base == QLatin1String("English") ? "en" : "");
    }

    logInfo() << "Sources" << name() + QLatin1Char(':') << "Extracted" << source.videos.size() << "video,"
           << source.subtitles.size() << "subtitle tracks";
    return source;
}
