#include "providers/sites/anikoto.h"
#include <QUrl>
#include <QUrlQuery>
#include <QDateTime>
#include <QRegularExpression>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMessageAuthenticationCode>
#include "system/platform.h"
#include "net/hlsproxy.h"
#include "net/html.h"
#include "app/exception.h"

namespace {

QJsonObject decryptMegaPlaySource(const QString &encoded) {
    const QByteArray cipherText = QByteArray::fromBase64(encoded.toLatin1(),
        QByteArray::Base64UrlEncoding | QByteArray::AbortOnBase64DecodingErrors);
    const QByteArray key = QByteArrayLiteral("i?LMTAx0Q6,:}50U") + QByteArray(16, '\0');
    const QByteArray plain = Aes::cbcDecrypt(key, QByteArrayLiteral("W0;27ToaUpl_P%'c"), cipherText);
    if (plain.isEmpty()) return {};

    QJsonParseError error;
    const QJsonDocument document = QJsonDocument::fromJson(plain, &error);
    return error.error == QJsonParseError::NoError ? document.object() : QJsonObject{};
}

QString sourceUrl(const QJsonValue &value) {
    if (value.isString()) return value.toString();
    if (value.isArray()) {
        for (const QJsonValue &entry : value.toArray()) {
            const QString found = sourceUrl(entry);
            if (!found.isEmpty()) return found;
        }
        return {};
    }
    const QJsonObject object = value.toObject();
    for (const char *key : {"file", "url", "src"}) {
        const QString found = object.value(QLatin1String(key)).toString();
        if (!found.isEmpty()) return found;
    }
    for (const char *key : {"sources", "source", "links"}) {
        const QString found = sourceUrl(object.value(QLatin1String(key)));
        if (!found.isEmpty()) return found;
    }
    return {};
}

QString addMegaPlayCdnToken(const QString &source) {
    QUrl url(source);
    if (!url.isValid()) return source;
    QUrlQuery query(url);
    query.removeAllQueryItems(QStringLiteral("token"));

    static const QRegularExpression pathKey(
        QStringLiteral(R"(/([a-f0-9]{32})/([a-f0-9]{32})/)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto match = pathKey.match(url.path());
    if (!match.hasMatch()) return source;

    const qint64 expiry = QDateTime::currentSecsSinceEpoch() + 90;
    const QByteArray claim = QStringLiteral("%1|%2/%3")
        .arg(QString::number(expiry), match.captured(1).toLower(), match.captured(2).toLower())
        .toUtf8();
    const QByteArray signature = QMessageAuthenticationCode::hash(
        claim, QByteArrayLiteral("MpCdnT0k3n!9f2K#xQ7vL5mR8wN1pY4s"), QCryptographicHash::Sha256);
    const QByteArray token = claim.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals)
        + '.' + signature.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    query.addQueryItem(QStringLiteral("token"), QString::fromLatin1(token));
    url.setQuery(query);
    return url.toString(QUrl::FullyEncoded);
}

}

Client::Response Anikoto::request(Client *client, const QString &url,
                                const QMap<QString, QString> &headers, bool endAt404) const {
    Client scoped = client->withSession(QStringLiteral("anikoto"));
    const QUrl resolved = QUrl(hostUrl()).resolved(QUrl(url));
    const auto response = scoped.get(resolved.toString(), headers);
    if (client->isCancelled() || (endAt404 && response.code == 404)) return {};
    if (response.code < 200 || response.code >= 300 || !response.error.isEmpty())
        throw AppException(tr("%1%2 returned %3: %4")
                               .arg(resolved.host(), resolved.path()).arg(response.code)
                               .arg(response.error.isEmpty() ? tr("request failed") : response.error), name());
    return response;
}

QJsonObject Anikoto::requestJson(Client *client, const QString &url, const QMap<QString, QString> &headers) const {
    const QJsonDocument json = request(client, url, headers).toJson();
    if (client->isCancelled()) return {};
    if (json.isNull())
        throw AppException(tr("AniKoto returned an invalid API response for %1")
                               .arg(QUrl(hostUrl()).resolved(QUrl(url)).path()), name());
    return json.object();
}

QList<ShowData> Anikoto::parseShowList(const QString &html, bool resultsOnly) {
    QList<ShowData> shows;
    auto doc = Html::parse(html);
    if (!doc) return shows;
    auto posters = doc.select(QStringLiteral("%1//div[contains(@class,'poster') and @data-tip]")
                                  .arg(resultsOnly ? QStringLiteral("//div[@id='list-items']") : QString()));
    for (const auto &p : std::as_const(posters)) {
        QString id = p.attr("data-tip");
        if (id.isEmpty()) continue;
        auto img = p.selectFirst(".//img");
        QString cover = img ? img.attr("src") : QString();
        QString title = img ? img.attr("alt") : QString();
        auto name = p.selectFirst("..//a[contains(@class,'d-title')]");
        if (name) {
            QString t = name.text().simplified();
            if (!t.isEmpty()) title = t;
        }
        if (title.isEmpty()) continue;
        shows.emplaceBack(title, id, cover, this, "", ShowData::Anime);
        static const QRegularExpression episodePart(QStringLiteral("/ep-[^/]*$"));
        if (name) shows.back().siteUrl = QUrl(hostUrl()).resolved(QUrl(name.attr("href"))).toString().remove(episodePart);
    }
    return shows;
}

QList<ShowData> Anikoto::search(Client *client, const QString &query, int page, int typeIndex) {
    if (query.trimmed().isEmpty()) return {};
    return browse(client, {query, typeIndex}, page);
}

QVariantList Anikoto::sorts(int ) const {
    return {option(QStringLiteral("latest"), tr("Latest")), option(QStringLiteral("added"), tr("Newly added")),
            option(QStringLiteral("popular"), tr("Popular")), option(QStringLiteral("rated"), tr("Top rated"))};
}

// genres and years from the site's form; its types list odd tags too, so those are fixed
QVariantList Anikoto::filterGroups(Client *client, int ) {
    // a failed read keeps the fixed groups, and the site's own come back on the next browse
    QString form;
    try {
        form = request(client, hostUrl() + "filter", m_headers).body;
    } catch (const AppException &e) {
        e.log("Sources");
    }
    const auto doc = Html::parse(form);
    const auto inputs = [&doc](const char *field) {
        QVariantList choices;
        if (!doc) return choices;
        for (const auto &input : doc.select(QStringLiteral("//input[@name='%1[]']").arg(QLatin1String(field)))) {
            const auto label = input.selectFirst(QStringLiteral("following-sibling::label[1]"));
            const QString value = input.attr(QStringLiteral("value"));
            choices.append(option(value, label ? label.text().simplified() : value));
        }
        return choices;
    };
    QVariantList types, ratings;
    for (const char *type : {"TV", "Movie", "OVA", "ONA", "Special", "Music"})
        types.append(option(QLatin1String(type), QLatin1String(type)));
    for (const char *rating : {"G", "PG", "PG-13", "R", "R+"})
        ratings.append(option(QLatin1String(rating), QLatin1String(rating)));
    const QVariantList genres = inputs("genre"), years = inputs("year");
    QVariantList groups;
    if (!genres.isEmpty()) groups << group(QStringLiteral("genre"), tr("Genre"), genres);
    groups << group(QStringLiteral("type"), tr("Type"), types)
           << seasonGroup({QStringLiteral("winter"), QStringLiteral("spring"), QStringLiteral("summer"), QStringLiteral("fall")});
    if (!years.isEmpty()) groups << group(QStringLiteral("year"), tr("Year"), years);
    groups << statusGroup({QStringLiteral("airing"), QStringLiteral("finished"), QStringLiteral("upcoming")})
           << group(QStringLiteral("language"), tr("Language"),
                    {option(QStringLiteral("sub"), tr("Sub")), option(QStringLiteral("dub"), tr("Dub"))})
           << group(QStringLiteral("rating"), tr("Age rating"), ratings);
    return groups;
}

QList<ShowData> Anikoto::browse(Client *client, const BrowseRequest &asked, int page) {
    static const QHash<QString, QString> kStatus = {
        {"airing", "currently-airing"}, {"finished", "finished-airing"}, {"upcoming", "not-yet-aired"}};
    static const QHash<QString, QString> kSorts = {
        {"added", "latest-added"}, {"popular", "most-viewed"}, {"rated", "score"}};
    const QString sort = !asked.query.trimmed().isEmpty() ? QStringLiteral("default")
                                                          : kSorts.value(asked.sort, QStringLiteral("latest-updated"));
    QString url = hostUrl() + "filter?keyword=" + QUrl::toPercentEncoding(asked.query) + "&sort=" + sort
                + "&page=" + QString::number(page);
    const auto add = [&url](const char *field, const QString &value) {
        if (!value.isEmpty()) url += QStringLiteral("&%1%5B%5D=").arg(QLatin1String(field)) + QUrl::toPercentEncoding(value);
    };
    add("genre", asked.filter("genre"));
    add("term_type", asked.filter("type"));
    add("season", asked.filter("season"));
    add("year", asked.filter("year"));
    add("status", kStatus.value(asked.filter("status")));
    add("language", asked.filter("language"));
    add("rating", asked.filter("rating"));
    return parseShowList(request(client, url, m_headers, page > 1).body, true);
}

int Anikoto::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    const QString epUrl = hostUrl() + "ajax/episode/list/" + show.link + "?vrf=";
    const QString epHtml = requestJson(client, epUrl, m_headers).value("result").toString();
    const auto doc = Html::parse(epHtml);
    const auto eps = doc ? doc.select("//a[@data-ids and @data-num]") : QVector<Html::Node>{};

    if (parts.testFlag(Episodes)) {
        for (const auto &ep : std::as_const(eps)) {
            const QString ids = ep.attr("data-ids");
            if (ids.isEmpty()) continue;
            show.addEpisode(0, ep.attr("data-num").toFloat(), ids, ep.attr("data-title").simplified());
        }
    }

    if (parts.testFlag(Details) && !client->isCancelled()) {
        try {
            loadDetails(client, show);
        } catch (const AppException &e) {
            // with the episodes in hand, a summary page that fails costs only the summary
            if (eps.isEmpty()) throw;
            e.log("Sources");
        }
    }
    return eps.size();
}

static QString metaField(const Html &page, const char *label) {
    auto node = page.selectFirst(QStringLiteral("//div[contains(@class,'bmeta')]//div[contains(text(),'%1')]/span")
                                     .arg(QLatin1String(label)));
    // the site spaces each comma of a list ("TOHO animation , MAPPA")
    return node ? node.text().simplified().replace(QStringLiteral(" ,"), QStringLiteral(",")) : QString();
}

void Anikoto::loadDetails(Client *client, ShowData &show) const {
    const auto tip = Html::parse(request(client, hostUrl() + "ajax/anime/tooltip/" + show.link, m_headers).body);
    const auto watchLink = tip ? tip.selectFirst("//div[contains(@class,'actions')]//a[contains(@class,'watch')]")
                               : Html::Node{};
    const QString watchUrl = watchLink ? watchLink.attr("href") : QString();
    if (watchUrl.isEmpty()) return;
    show.siteUrl = QUrl(hostUrl()).resolved(QUrl(watchUrl)).toString();

    const auto page = Html::parse(request(client, watchUrl, m_headers).body);
    if (!page) return;

    if (auto synopsis = page.selectFirst("//div[contains(@class,'synopsis')]//div[contains(@class,'content')]"))
        show.description = Html::fromPlainText(synopsis.text().simplified());

    show.status      = metaField(page, "Status");
    // unknown end date renders as Nov 30, 1899
    static const QRegularExpression unknownEnd(QStringLiteral(" to [^,]+, 1899$"));
    show.releaseDate = isoDates(metaField(page, "Aired").remove(unknownEnd));
    show.score       = metaField(page, "MAL");

    const auto genreLinks = page.select("//div[contains(@class,'bmeta')]//div[contains(text(),'Genres')]/span/a");
    for (const auto &genre : genreLinks) {
        const QString name = genre.text().simplified();
        if (!name.isEmpty()) show.genres.push_back(name);
    }

    if (auto countdown = page.selectFirst("//div[contains(@class,'next-episode')]//span[@data-target]")) {
        if (const qint64 epoch = countdown.attr("data-target").toLongLong(); epoch > 0)
            show.nextEpisodeAt = QDateTime::fromSecsSinceEpoch(epoch);
    }

    if (auto names = page.selectFirst("//div[contains(@class,'names')]")) {
        QStringList each = names.text().split(QLatin1Char(';'), Qt::SkipEmptyParts);
        for (QString &name : each) name = name.trimmed();
        show.addFact("names", each.join(QStringLiteral("; ")));
    }
    show.addFact("type", metaField(page, "Type"));
    show.addFact("season", metaField(page, "Premiered"));
    // the site writes "24m min"
    show.addFact("length", metaField(page, "Duration").replace(QStringLiteral("m min"), QStringLiteral(" min")));
    show.addFact("studio", metaField(page, "Studios"));
    show.addFact("producer", metaField(page, "Producers"));
    if (auto rating = page.selectFirst("//div[contains(@class,'icons')]/i[contains(@class,'rating')]"))
        show.addFact("rating", rating.text());

    // the watch order; one without a poster id is not on the site, and a failed read costs only Related
    QString order;
    try {
        order = requestJson(client, hostUrl() + "api/watch-order/" + show.link, m_headers).value("result").toString();
    } catch (const AppException &e) {
        e.log("Sources");
    }
    if (const auto related = Html::parse(order)) {
        for (const auto &item : related.select("//div[contains(@class,'flexserieslist')]")) {
            const QString id = item.selectFirst(".//div[contains(@class,'poster')]").attr("data-tip");
            const QString title = item.selectFirst(".//a[contains(@class,'name')]").text().simplified();
            if (title.isEmpty() || id == show.link) continue;
            QStringList note;
            for (const auto &meta : item.select(".//div[contains(@class,'meta')]/span"))
                if (const QString part = meta.text().simplified(); !part.isEmpty()) note << part;
            show.related.append({title, id, item.selectFirst(".//img").attr("src"), note.join(QStringLiteral(" · "))});
        }
    }
}

QString Anikoto::commentEpisode(Client *client, const QString &showLink, const QString &episodeLink) const {
    {
        QMutexLocker locker(&m_commentIdsMutex);
        const auto known = m_commentIds.constFind(showLink);
        if (known != m_commentIds.cend() && known->contains(episodeLink)) return known->value(episodeLink);
    }
    const QString html = requestJson(client, hostUrl() + "ajax/episode/list/" + showLink + "?vrf=", m_headers).value("result").toString();
    const auto doc = Html::parse(html);
    if (!doc) return {};
    QHash<QString, QString> ids;
    for (const auto &episode : doc.select("//a[@data-ids and @data-id]")) {
        const QString id = episode.attr("data-id");
        if (ids.isEmpty()) ids.insert(QString(), id);
        if (const QString link = episode.attr("data-ids"); !ids.contains(link)) ids.insert(link, id);
    }
    if (ids.isEmpty()) return {};
    QMutexLocker locker(&m_commentIdsMutex);
    m_commentIds.insert(showLink, ids);
    return ids.value(episodeLink);
}

QList<Comment> Anikoto::parseComments(const QString &html) {
    QList<Comment> comments;
    const auto doc = Html::parse(html);
    if (!doc) return comments;
    for (const auto &line : doc.select("//div[contains(@class,'cw_l-line')]")) {
        Comment comment;
        comment.id = line.attr("data-comment-id");
        if (comment.id.isEmpty()) comment.id = line.attr("id").remove(QStringLiteral("cm-"));
        comment.author = line.selectFirst(".//span[contains(@class,'ak-id')]/text()").text().simplified();
        comment.avatar = line.selectFirst(".//img[contains(@class,'user-avatar-img')]").attr("src");
        const auto body = line.selectFirst(".//div[contains(@class,'cm-body')]");
        // the raw text keeps its lines; the shown one has the gifs its links became
        for (const auto &picture : body.select(".//img")) comment.pictures.append(picture.attr("src"));
        comment.text = QString::fromUtf8(QByteArray::fromBase64(body.attr("data-cm-raw-b64").toLatin1())).trimmed();
        if (comment.text.isEmpty()) comment.text = body.text().simplified();
        comment.text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
        for (const QString &picture : std::as_const(comment.pictures)) comment.text.remove(picture);
        comment.text = comment.text.trimmed();
        comment.spoiler = body.attr("data-cm-spoil") == QLatin1String("1");
        comment.pinned = bool(line.selectFirst(".//div[contains(@class,'ipinned')]"));
        comment.posted = line.selectFirst(".//div[contains(@class,'time')]").text().simplified();
        // older comments read "on 8/11/26", newer ones "3 hours ago"
        if (comment.posted.startsWith(QLatin1String("on ")))
            if (const QDate day = QDate::fromString(comment.posted.mid(3), QStringLiteral("M/d/yy"), 2000); day.isValid())
                comment.postedAt = QDateTime(day, QTime(12, 0)).toSecsSinceEpoch();
        comment.likes = line.selectFirst(".//div[contains(@class,'ib-like')]//span[contains(@class,'value')]").text().toLongLong();
        static const QRegularExpression count(QStringLiteral("(\\d+)"));
        comment.replyCount = count.match(line.selectFirst(".//button[contains(@class,'cm-btn-show-rep')]").text()).captured(1).toInt();
        if (!comment.id.isEmpty()) comments.append(std::move(comment));
    }
    return comments;
}

CommentPage Anikoto::fetchComments(Client *client, const CommentRequest &request) {
    CommentPage page;
    if (!request.parentId.isEmpty()) {
        const QString html = requestJson(client, hostUrl() + "ajax/comment/replies/" + request.parentId, m_headers).value("html").toString();
        page.comments = parseComments(html);
        return page;
    }
    const QString episode = commentEpisode(client, request.showLink, request.episodeLink);
    if (episode.isEmpty()) return page;
    const int at = qMax(1, request.cursor.toInt());
    const QString url = QStringLiteral("%1ajax/comment/widget/%2?episodeId=%3&sort=%4&type=%5&page=%6%7")
        .arg(hostUrl(), request.showLink, episode, request.newest ? QStringLiteral("newest") : QStringLiteral("top"),
             request.episodeLink.isEmpty() ? QStringLiteral("all") : QStringLiteral("episode"), QString::number(at),
             at > 1 ? QStringLiteral("&list=1") : QString());
    const QJsonObject json = requestJson(client, url, m_headers);
    const QString html = json.value("html").toString();
    page.comments = parseComments(html);
    static const QRegularExpression total(QStringLiteral("(\\d+)\\s*<span>\\s*Comments"));
    if (const auto match = total.match(html); match.hasMatch()) page.total = match.captured(1).toLongLong();
    if (const int next = json.value("nextPage").toInt(); next > at) page.next = QString::number(next);
    return page;
}

QList<VideoServer> Anikoto::loadServers(Client *client, const PlaylistItem *episode) const {
    QList<VideoServer> servers;
    QString url = hostUrl() + "ajax/server/list?servers=" + QUrl::toPercentEncoding(episode->link);
    QString html = requestJson(client, url, m_headers).value("result").toString();
    auto doc = Html::parse(html);
    if (!doc) return servers;

    auto typeDivs = doc.select("//div[contains(@class,'type') and @data-type]");
    for (const auto &td : std::as_const(typeDivs)) {
        const QString type = td.attr("data-type");
        const bool isDub = type == QStringLiteral("dub");
        const QString suffix = isDub ? QStringLiteral(" Dub")
                             : type == QStringLiteral("hsub") ? QStringLiteral(" HSub")
                                                               : QStringLiteral(" Sub");
        const auto audio = isDub ? VideoServer::Dub : VideoServer::Sub;
        auto lis = td.select(".//li[@data-link-id]");
        for (const auto &li : std::as_const(lis)) {
            QString linkId = li.attr("data-link-id");
            if (linkId.isEmpty()) continue;
            servers.emplaceBack(li.text().simplified() + suffix, linkId, audio);
        }
    }
    return servers;
}

Source Anikoto::extractSource(Client *client, VideoServer server) {
    QString getUrl = hostUrl() + "ajax/server?get=" + QUrl::toPercentEncoding(server.link);
    QJsonObject result = requestJson(client, getUrl, m_headers).value("result").toObject();
    QString embedUrl = result.value("url").toString();
    if (embedUrl.isEmpty()) return {};
    return extractEmbed(client, embedUrl, server);
}

Source Anikoto::extractEmbed(Client *client, const QString &embedUrl, const VideoServer &server) const {
    Source info;
    QUrl u(embedUrl);
    QString origin = u.scheme() + "://" + u.host();

    QMap<QString, QString> pageHeaders = m_headers;
    pageHeaders["Referer"] = hostUrl();
    QString page = request(client, embedUrl, pageHeaders).body;

    static const QRegularExpression idRe(R"RX(id="megaplay-player"[^>]*?data-id="(\d+)")RX");
    auto m = idRe.match(page);
    QString id = m.hasMatch() ? m.captured(1) : QString();
    if (id.isEmpty()) {
        static const QRegularExpression anyId(R"RX(data-id="(\d+)")RX");
        auto m2 = anyId.match(page);
        if (m2.hasMatch()) id = m2.captured(1);
    }
    if (id.isEmpty()) return info;

    QMap<QString, QString> srcHeaders = m_headers;
    srcHeaders["Referer"] = embedUrl;
    QStringList failures;
    Client scoped = client->withSession(QStringLiteral("anikoto"));
    for (const QString &endpoint : {QStringLiteral("stream/getSourcesNew"), QStringLiteral("stream/getSources")}) {
        const QString srcUrl = origin + "/" + endpoint + "?id=" + id;
        const auto response = scoped.get(srcUrl, srcHeaders);
        if (client->isCancelled()) return {};
        if (response.code < 200 || response.code >= 300 || !response.error.isEmpty()) {
            failures << QStringLiteral("%1 returned %2%3")
                            .arg(endpoint).arg(response.code)
                            .arg(response.error.isEmpty() ? QString() : QStringLiteral(" (%1)").arg(response.error));
            continue;
        }

        const QJsonObject json = response.toJsonObject();
        if (json.isEmpty()) {
            failures << endpoint + QStringLiteral(" returned invalid JSON");
            continue;
        }

        QJsonObject decrypted;
        const QString encrypted = json.value(QStringLiteral("enc")).toString();
        if (!encrypted.isEmpty()) {
            decrypted = decryptMegaPlaySource(encrypted);
            if (decrypted.isEmpty()) {
                failures << endpoint + QStringLiteral(" returned an unreadable encrypted source");
                continue;
            }
        }

        QString file = sourceUrl(decrypted);
        if (file.isEmpty()) file = sourceUrl(json.value(QStringLiteral("sources")));
        if (file.isEmpty()) file = sourceUrl(json.value(QStringLiteral("source")));
        if (file.isEmpty()) {
            failures << endpoint + QStringLiteral(" did not include a playable source");
            continue;
        }
        const QString rawFile = file;
        const QString streamReferer = origin + "/";

        QJsonArray tracks = json.value(QStringLiteral("tracks")).toArray();
        if (tracks.isEmpty()) tracks = decrypted.value(QStringLiteral("tracks")).toArray();
        for (const QJsonValue &t : std::as_const(tracks)) {
            QJsonObject to = t.toObject();
            if (to.value("kind").toString() != "captions") continue;
            QString subUrl = to.value("file").toString();
            if (!subUrl.isEmpty())
                info.subtitles.emplaceBack(QUrl(subUrl), to.value("label").toString());
        }
        // subtitle host 403s without the embed Referer
        info.addHeader("Referer", streamReferer);
        info.addHeader("User-Agent", m_headers["User-Agent"]);

        info.refreshPrimaryVideoUrl = [rawFile, streamReferer] {
            const QString freshFile = addMegaPlayCdnToken(rawFile);
            HlsProxy *proxy = HlsProxy::instance();
            return QUrl(proxy ? proxy->playlistUrl(freshFile, streamReferer) : freshFile);
        };
        info.videos.emplaceBack(info.refreshPrimaryVideoUrl(), server.name);
        return info;
    }

    throw AppException(tr("MegaPlay could not resolve player %1: %2")
                           .arg(id, failures.isEmpty() ? tr("no source endpoint responded")
                                                      : failures.join(QStringLiteral("; "))),
                       name());
}
