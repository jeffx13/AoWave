#include "providers/sites/olevod.h"
#include "app/exception.h"
#include "net/hlsproxy.h"
#include <algorithm>
#include <QCryptographicHash>
#include <QDateTime>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonObject>
#include <QMutex>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>

QString Olevod::vv(qint64 unixSeconds) {
    const QString ts = QString::number(unixSeconds);
    QString bits[4];
    for (const QChar &c : ts) {
        const QString b = QString::number(c.unicode(), 2);
        for (int i = 0; i < 4; ++i)
            bits[i] += (i < 3) ? b.mid(2 + i, 1) : b.mid(5);
    }
    QString groups[4];
    for (int i = 0; i < 4; ++i) {
        const QString hex = bits[i].isEmpty() ? QString()
                                              : QString::number(bits[i].toULongLong(nullptr, 2), 16);
        groups[i] = hex.isEmpty() ? QStringLiteral("000") : hex.rightJustified(3, '0').left(3);
    }
    const QString n = QString::fromLatin1(
        QCryptographicHash::hash(ts.toUtf8(), QCryptographicHash::Md5).toHex());
    return n.mid(0, 3) + groups[0] + n.mid(6, 5) + groups[1] + n.mid(14, 5) + groups[2]
         + n.mid(22, 5) + groups[3] + n.mid(30);
}

QString Olevod::signedUrl(const QString &path) {
    return QString("%1%2?_vv=%3").arg(kApi, path, vv(QDateTime::currentSecsSinceEpoch()));
}

QList<ShowData> Olevod::parseList(const QJsonArray &items, int type) {
    QList<ShowData> shows;
    shows.reserve(items.size());
    for (const QJsonValue &v : items) {
        const QJsonObject o = v.toObject();
        const QString id = QString::number(o.value("id").toInt());
        const QString title = o.value("name").toString();
        if (id == "0" || title.isEmpty()) continue;
        QString cover = o.value("picThumb").toString();
        if (cover.isEmpty()) cover = o.value("pic").toString();
        if (!cover.isEmpty() && !cover.startsWith("http")) cover = kStatic + cover;
        ShowData &show = shows.emplaceBack(title, id, cover, this, o.value("remarks").toString(), type);
        // the site's own 0-10 score, so generous that many shows have 10
        if (const double score = o.value("score").toDouble(); score > 0) show.score = QString::number(score);
        if (o.contains("hits")) show.viewCount = o.value("hits").toInteger();
    }
    return shows;
}

QVariantList Olevod::sorts(int ) const {
    return {option(QStringLiteral("latest"), tr("Latest")),
            option(QStringLiteral("popular"), tr("Popular"), {{"figure", "views"}}),
            option(QStringLiteral("rated"), tr("Top rated"), {{"figure", "score"}})};
}

QList<ShowData> Olevod::browse(Client *client, const BrowseRequest &request, int page) {
    const int i = qBound(0, request.typeIndex, int(std::size(kTypeIds)) - 1);
    static const QHash<QString, QString> orders{{QStringLiteral("popular"), QStringLiteral("hot")},
                                                {QStringLiteral("rated"), QStringLiteral("score")}};
    // 0 is any; the slot after 3 would be a language, which the site ignores
    const auto slot = [&request](const char *key) {
        const QString value = request.filter(key);
        return value.isEmpty() ? QStringLiteral("0") : QString::fromUtf8(QUrl::toPercentEncoding(value));
    };
    const QStringList parts{QStringLiteral("/v1/pub/vod/list/true/3/0"), slot("area"), QString::number(kTypeIds[i]),
                            slot("genre"), slot("year"), orders.value(request.sort, QStringLiteral("update")),
                            QString::number(qMax(1, page)), QString::number(kPageSize)};
    return parseList(client->get(signedUrl(parts.join(QLatin1Char('/'))), m_headers)
                         .toJsonObject().value("data").toObject()
                         .value("list").toArray(), kShowTypes[i]);
}

QList<ShowData> Olevod::search(Client *client, const QString &query, int page) {
    if (query.trimmed().isEmpty()) return {};
    // past about three searches a second the site finds nothing, and this makes four
    {
        static QMutex turn;
        static QElapsedTimer last;
        QMutexLocker lock(&turn);
        if (last.isValid()) client->sleep(int(qMax<qint64>(0, 1500 - last.elapsed())));
        last.start();
    }
    // an all-types search is mostly the site's shorts and also lists VIP copies of films
    QList<QFuture<QList<ShowData>>> types;
    for (size_t i = 0; i < std::size(kTypeIds); ++i)
        types << QtConcurrent::run([this, worker = *client, i, path = QString("/v1/pub/index/search/%1/0/%2/%3/0")
                                        .arg(QString::fromUtf8(QUrl::toPercentEncoding(query)), QString::number(kTypeIds[i]),
                                             QString::number(qMax(1, page)))]() mutable {
            // a type left out in silence would read as nothing found
            const QJsonArray buckets = getOrThrow(&worker, {}, name(), signedUrl(path), m_headers)
                                           .toJsonObject().value("data")["data"].toArray();
            for (const QJsonValue &bucket : buckets)
                if (bucket["type"].toString() == QLatin1String("vod"))
                    return parseList(bucket["list"].toArray(), kShowTypes[i]);
            return QList<ShowData>();
        });
    QList<ShowData> shows;
    for (const auto &type : std::as_const(types)) shows += type.result();
    // films come first, and the show asked for may be a series
    std::ranges::stable_partition(shows, [title = query.trimmed()](const ShowData &show) { return show.title == title; });
    return shows;
}

QVariantList Olevod::filterGroups(Client *client, int typeIndex) {
    const int typeId1 = kTypeIds[qBound(0, typeIndex, int(std::size(kTypeIds)) - 1)];
    const QJsonArray types = client->get(signedUrl("/v1/pub/vod/list/type"), m_headers)
                                 .toJsonObject().value("data").toArray();
    for (const QJsonValue &entry : types) {
        const QJsonObject type = entry.toObject();
        if (type.value("typeId").toInt() != typeId1) continue;
        const auto options = [&type](const char *key) {
            QVariantList list;
            for (const QJsonValue &value : type.value(QLatin1String(key)).toArray())
                list.append(option(value.toString(), value.toString()));
            return list;
        };
        QVariantList genres;
        for (const QJsonValue &child : type.value("children").toArray())
            genres.append(option(QString::number(child["typeId"].toInt()), child["typeName"].toString()));
        return {group(QStringLiteral("genre"), tr("Genre"), genres),
                group(QStringLiteral("area"), tr("Region"), options("area")),
                group(QStringLiteral("year"), tr("Year"), options("year"))};
    }
    return {};
}

int Olevod::loadShow(Client *client, ShowData &show, LoadParts parts) const {
    const QString path = QString("/v1/pub/vod/detail/%1/true").arg(show.link);
    const QJsonObject data = client->get(signedUrl(path), m_headers)
                                 .toJsonObject().value("data").toObject();
    if (data.isEmpty()) return 0;
    for (size_t i = 0; i < std::size(kTypeIds); ++i)
        if (data.value("typeId1").toInt() == kTypeIds[i]) show.type = kShowTypes[i];

    const QJsonArray urls = data.value("urls").toArray();
    int playable = 0;
    for (const QJsonValue &v : urls)
        if (!v.toObject().value("url").toString().isEmpty()) ++playable;
    if (playable == 0 && !urls.isEmpty() && !parts.testFlag(CountOnly))
        throw AppException(tr("%1 is only available to OleVod VIP members.")
                               .arg(data.value("name").toString(show.title)), name());

    if (show.title.isEmpty()) show.title = data.value("name").toString();
    // the count leaves variety extras out, so it builds the list too
    if (parts.testFlag(Episodes) || parts.testFlag(CountOnly)) {
        for (const QJsonValue &v : urls) {
            const QJsonObject e = v.toObject();
            const QString link = e.value("url").toString();
            if (link.isEmpty()) continue;
            show.addNumberedEpisode(0, link, e.value("title").toString());
        }
    }
    if (parts.testFlag(CountOnly)) return 0;

    if (parts.testFlag(Details)) {
        show.description = Html::fromPlainText(data.value("content").toString());
        // the site writes 0 for a year or a count it does not know
        if (const QString year = data.value("year").toVariant().toString(); year != QLatin1String("0")) show.releaseDate = year;
        show.status      = data.value("remarks").toString();
        // member-only episodes have no link, so the list leaves them out; Details says how many
        if (const qsizetype locked = urls.size() - playable; locked > 0) {
            const QString note = locked == 1 ? tr("1 episode for OleVod VIP members only")
                                             : tr("%1 episodes for OleVod VIP members only").arg(locked);
            show.status = show.status.isEmpty() ? note : show.status + QStringLiteral(" · ") + note;
        }
        if (const qint64 stamp = data.value("vodTime").toVariant().toLongLong(); stamp > 0) {
            const auto time = stamp > 100000000000LL ? QDateTime::fromMSecsSinceEpoch(stamp)
                                                     : QDateTime::fromSecsSinceEpoch(stamp);
            show.updateTime = time.toString(QStringLiteral("yyyy-MM-dd HH:mm"));
        }
        if (const double score = data.value("score").toDouble(); score > 0) show.score = QString::number(score);
        if (const qint64 hits = data.value("hits").toInteger(); hits > 0) show.views = countText(hits, language());
        if (const QString type = data.value("typeIdName").toString(); !type.isEmpty()) show.genres.push_back(type);
        ShowData::addPeople(show.cast, data.value("actor").toString());
        ShowData::addPeople(show.crew, data.value("director").toString(), tr("Director"));
        ShowData::addPeople(show.crew, data.value("writer").toString(), tr("Writer"));
        show.addFact("names", data.value("sub").toString());
        show.addFact("region", data.value("area").toString());
        show.addFact("language", data.value("lang").toString());
        if (const QString length = data.value("duration").toVariant().toString(); length != QLatin1String("0"))
            show.addFact("length", length);
        show.addCount("likes", data.value("up").toInteger());
        show.addCount("dislikes", data.value("down").toInteger());
        show.addCount("comments", data.value("commentTotal").toInteger());
        show.addCount("ratings", data.value("scoreNum").toInteger());
    }
    return playable;
}

static qint64 epochOf(const QJsonValue &value) {
    const qint64 stamp = value.toVariant().toLongLong();
    if (stamp > 100000000000LL) return stamp / 1000;
    if (stamp > 0) return stamp;
    const QDateTime at = QDateTime::fromString(value.toString(), QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    return at.isValid() ? at.toSecsSinceEpoch() : 0;
}

static Comment oleComment(const QJsonObject &item) {
    Comment comment;
    comment.id = item.value("commentId").toVariant().toString();
    comment.author = item.value("commentName").toString();
    for (const char *key : {"commentAvatar", "userAvatar", "avatar", "headImg"})
        if (comment.avatar.isEmpty()) comment.avatar = item.value(QLatin1String(key)).toString();
    readCommentHtml(comment, item.value("commentContent").toString(), QUrl(QStringLiteral("https://www.olevod.com/")));
    comment.postedAt = epochOf(item.value("commentTime"));
    if (comment.postedAt == 0) comment.posted = item.value("commentTime").toString();
    comment.likes = item.value("commentUp").toInteger();
    comment.replyCount = int(item.value("commentReply").toInteger(item.value("children").toArray().size()));
    return comment;
}

// replies come whole with their comment
CommentPage Olevod::fetchComments(Client *client, const CommentRequest &request) {
    CommentPage page;
    if (!request.parentId.isEmpty()) return page;
    const int at = qMax(1, request.cursor.toInt());
    const QJsonObject data = client->get(signedUrl(QStringLiteral("/v1/pub/comment/list/1/%1/%2/20").arg(request.showLink).arg(at)),
                                         m_headers).toJsonObject().value("data").toObject();
    page.total = data.value("total").toInteger(-1);
    const QJsonArray items = data.value("list").toArray();
    for (const QJsonValue &value : items) {
        const QJsonObject item = value.toObject();
        Comment comment = oleComment(item);
        QList<Comment> replies;
        for (const QJsonValue &child : item.value("children").toArray()) replies.append(oleComment(child.toObject()));
        comment.replyCount = int(replies.size());
        if (!replies.isEmpty()) page.replies.insert(comment.id, replies);
        page.comments.append(std::move(comment));
    }
    if (items.size() >= 20 && (page.total < 0 || at * 20 < page.total)) page.next = QString::number(at + 1);
    return page;
}

QList<VideoServer> Olevod::loadServers(Client * , const PlaylistItem *episode) const {
    return { VideoServer("OleVod", episode->link) };
}

Source Olevod::extractSource(Client * , VideoServer server) {
    Source info;
    if (server.link.isEmpty()) return info;
    const QString url = HlsProxy::instance() ? HlsProxy::instance()->playlistUrl(server.link, hostUrl())
                                             : server.link;
    info.videos.emplaceBack(QUrl(url));
    info.addHeader("Referer", hostUrl());
    info.addHeader("Origin", "https://www.olevod.com");
    info.addHeader("User-Agent", m_headers.value("User-Agent"));
    return info;
}
