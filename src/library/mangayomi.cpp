#include "library/mangayomi.h"
#include "app/settings.h"
#include "library/library.h"
#include "library/store.h"
#include "providers/provider.h"
#include "system/platform.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSqlError>
#include <algorithm>
#include <private/qzipreader_p.h>
#include <private/qzipwriter_p.h>

namespace {

using Store::prepared;
using Store::Progress;

const QString kEntry = QStringLiteral(".backup.db");
// Mangayomi's ItemType and Status
constexpr int kAnime = 1;
constexpr int kUnknown = 3;

// names as dev/mangayomi's extensions have them
const QList<Mangayomi::Extension> &extensions() {
    static const QList<Mangayomi::Extension> list{
        {QStringLiteral("爱壹帆"), QStringLiteral("爱壹帆 iyf.tv"), QStringLiteral("zh")},
        {QStringLiteral("哔哩哔哩"), QStringLiteral("哔哩哔哩"), QStringLiteral("zh")},
        {QStringLiteral("OleVod"), QStringLiteral("OleVod 欧乐影院"), QStringLiteral("zh")},
        {QStringLiteral("Duboku"), QStringLiteral("Duboku 独播库"), QStringLiteral("zh")},
        {QStringLiteral("Anikoto"), QStringLiteral("Anikoto"), QStringLiteral("en")},
        {QStringLiteral("AnimePahe"), QStringLiteral("AnimePahe"), QStringLiteral("en")},
        {QStringLiteral("AllAnime"), QStringLiteral("AllAnime"), QStringLiteral("en")},
        {QStringLiteral("P-Stream"), QStringLiteral("P-Stream"), QStringLiteral("en")},
    };
    return list;
}

QByteArray unpacked(const QString &path, QString &problem) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        problem = file.errorString();
        return {};
    }
    // bit 0 of the first zip entry's flags marks a password
    if (const QByteArray head = file.peek(8); head.startsWith("PK\x03\x04") && head.size() == 8 && (head.at(6) & 1)) {
        problem = QCoreApplication::translate("Mangayomi", "It has a password. Save one without a password in Mangayomi and open that.");
        return {};
    }
    const QZipReader zip(&file);
    for (const QZipReader::FileInfo &entry : zip.fileInfoList())
        if (entry.filePath.endsWith(kEntry)) return zip.fileData(entry.filePath);
    return {};
}

}

const QStringList &Mangayomi::lists() {
    static const QStringList names{QStringLiteral("Watching"), QStringLiteral("Planned"), QStringLiteral("Paused"),
                                   QStringLiteral("Dropped"), QStringLiteral("Completed")};
    return names;
}

const Mangayomi::Extension *Mangayomi::byProvider(const QString &provider) {
    for (const Extension &site : extensions())
        if (site.provider == provider) return &site;
    return nullptr;
}

const Mangayomi::Extension *Mangayomi::byName(const QString &name) {
    for (const Extension &site : extensions())
        if (site.name == name) return &site;
    return nullptr;
}

QString Mangayomi::episodeUrl(const QString &provider, const QString &link) {
    if (provider == QLatin1String("AnimePahe")) return link.startsWith(QLatin1Char('/')) ? link.mid(1) : link;
    if (provider == QStringLiteral("哔哩哔哩")) return link.section(QLatin1Char('&'), 0, 1);
    return link;
}

QString Mangayomi::episodeName(double number, const QString &title) {
    if (number >= 0) return QStringLiteral("Episode %1").arg(number);
    return title.isEmpty() ? QStringLiteral("Episode") : title.left(500);
}

double Mangayomi::episodeNumber(const QString &name) {
    static const QRegularExpression numbered(QStringLiteral("^Episode (\\d+(?:\\.\\d+)?)$"));
    const QRegularExpressionMatch match = numbered.match(name);
    return match.hasMatch() ? match.captured(1).toDouble() : -1;
}

Mangayomi::EpisodeState Mangayomi::stateOf(const QJsonObject &chapter) {
    EpisodeState state;
    state.read = chapter.value(QLatin1String("isRead")).toBool();
    // "1" stands for a mark or an unmark with no position; a list refresh there leaves it empty
    const QString page = chapter.value(QLatin1String("lastPageRead")).toString();
    state.touched = !page.isEmpty();
    const qint64 position = page.toLongLong();
    // a number from the hub, text in a backup
    const qint64 length = chapter.value(QLatin1String("duration")).toVariant().toLongLong();
    if (length > 0) state.seconds = double(length) / 1000.0;
    if (position >= 1000 && length > 0) state.fraction = std::clamp(double(position) / double(length), 0.0, 1.0);
    return state;
}

QString Mangayomi::coverOf(const QJsonObject &manga) {
    const QString cover = manga.value(QLatin1String("imageUrl")).toString();
    return webAddress(QUrl(cover)) ? cover : QString();
}

Mangayomi::Backup Mangayomi::writeBackup(const Library &library, const QString &path) {
    Backup done;
    const QSqlDatabase db = library.database();
    QSqlQuery query(db);
    const auto select = [&](const QString &sql) {
        if (done.problem.isEmpty() && !query.exec(sql)) done.problem = query.lastError().text();
        return done.problem.isEmpty();
    };

    struct Show { qint64 id; const Extension *site; QString place; qint64 playedAt; };
    QHash<QString, Show> shows;
    QJsonArray categories, manga, chapters, history;
    for (int i = 0; i < lists().size(); ++i)
        categories.append(QJsonObject{{QStringLiteral("id"), i + 1}, {QStringLiteral("name"), lists().at(i)},
                                      {QStringLiteral("forItemType"), kAnime}, {QStringLiteral("pos"), i},
                                      {QStringLiteral("hide"), false}, {QStringLiteral("shouldUpdate"), true}});
    // a play taken out of History stays out of it wherever the backup is opened
    if (select(QStringLiteral("SELECT link, provider, title, cover, library_type, place, CASE hidden WHEN 0 THEN last_played_at ELSE 0 END, changed_at "
                              "FROM shows WHERE library_type >= 0 OR (last_played_at > 0 AND hidden = 0) ORDER BY library_type, sort_order")))
        while (query.next()) {
            const QString link = query.value(0).toString(), cover = query.value(3).toString();
            const Extension *site = byProvider(query.value(1).toString());
            if (!site || link.isEmpty()) continue;
            const int list = query.value(4).toInt();
            const Show show{++done.shows, site, query.value(5).toString(), query.value(6).toLongLong() * 1000};
            shows.insert(link, show);
            manga.append(QJsonObject{{QStringLiteral("id"), show.id}, {QStringLiteral("itemType"), kAnime},
                                     {QStringLiteral("source"), site->name}, {QStringLiteral("lang"), site->lang},
                                     {QStringLiteral("link"), link}, {QStringLiteral("name"), query.value(2).toString()},
                                     {QStringLiteral("imageUrl"), cover.isEmpty() ? QJsonValue() : QJsonValue(cover)},
                                     {QStringLiteral("author"), QString()}, {QStringLiteral("genre"), QJsonArray()},
                                     {QStringLiteral("status"), kUnknown}, {QStringLiteral("isLocalArchive"), false},
                                     {QStringLiteral("favorite"), list >= 0},
                                     {QStringLiteral("categories"), list >= 0 ? QJsonArray{list + 1} : QJsonArray()},
                                     {QStringLiteral("dateAdded"), list >= 0 ? query.value(7).toLongLong() : 0},
                                     {QStringLiteral("lastRead"), show.playedAt},
                                     {QStringLiteral("updatedAt"), query.value(7).toLongLong()}});
        }

    const double watched = Settings::instance().watchedFraction();
    if (select(QLatin1String("SELECT show_link, link, number, title, changed_at, ") + QLatin1String(Store::kProgress)
               + QLatin1String(" FROM episodes WHERE link NOT LIKE 'row:%' ORDER BY show_link, row < 0, row")))
        while (query.next()) {
            const auto show = shows.constFind(query.value(0).toString());
            if (show == shows.cend()) continue;
            const QString link = query.value(1).toString();
            const Progress stored = Progress::read(query, 5);
            const double mark = qMax(0.0, stored.mark());
            const bool read = mark >= watched;
            const qint64 id = chapters.size() + 1;
            chapters.append(QJsonObject{{QStringLiteral("id"), id}, {QStringLiteral("mangaId"), show->id},
                                        {QStringLiteral("name"), episodeName(query.value(2).toDouble(), query.value(3).toString())},
                                        {QStringLiteral("url"), episodeUrl(show->site->provider, link)},
                                        {QStringLiteral("isRead"), read}, {QStringLiteral("isBookmarked"), false},
                                        {QStringLiteral("isFiller"), false},
                                        {QStringLiteral("lastPageRead"), read ? QStringLiteral("1")
                                             : mark > 0 && stored.duration > 0 ? QString::number(stored.position) : QString()},
                                        {QStringLiteral("duration"), stored.duration > 0 ? QJsonValue(QString::number(stored.duration)) : QJsonValue()},
                                        {QStringLiteral("updatedAt"), query.value(4).toLongLong()}});
            if (show->playedAt > 0 && show->place == link)
                history.append(QJsonObject{{QStringLiteral("id"), history.size() + 1}, {QStringLiteral("mangaId"), show->id},
                                           {QStringLiteral("chapterId"), id}, {QStringLiteral("itemType"), kAnime},
                                           {QStringLiteral("date"), QString::number(show->playedAt)},
                                           {QStringLiteral("readingTimeSeconds"), 0}, {QStringLiteral("updatedAt"), show->playedAt}});
        }
    if (!done.problem.isEmpty()) return done;

    const QByteArray json = QJsonDocument(QJsonObject{{QStringLiteral("version"), QStringLiteral("2")},
                                                      {QStringLiteral("categories"), categories}, {QStringLiteral("manga"), manga},
                                                      {QStringLiteral("chapters"), chapters}, {QStringLiteral("history"), history}})
                                .toJson(QJsonDocument::Compact);
    const QString part = path + QStringLiteral(".part");
    bool written = false;
    {
        QZipWriter zip(part);
        zip.addFile(QFileInfo(path).completeBaseName() + kEntry, json);
        zip.close();
        written = zip.status() == QZipWriter::NoError;
    }
    if (!written || !Platform::replaceFile(part, path)) {
        QFile::remove(part);
        done.problem = QCoreApplication::translate("StoredData", "The file could not be written.");
    }
    return done;
}

Mangayomi::Backup Mangayomi::readBackup(Library &library, const QString &path) {
    Backup done;
    const QJsonObject backup = QJsonDocument::fromJson(unpacked(path, done.problem)).object();
    if (!done.problem.isEmpty()) return done;
    if (backup.value(QLatin1String("version")).toString() != QLatin1String("2")) {
        done.problem = QCoreApplication::translate("Mangayomi", "This is no backup made by a present version of Mangayomi.");
        return done;
    }

    QHash<qint64, int> listOf;
    for (const QJsonValue &value : backup.value(QLatin1String("categories")).toArray())
        if (const int list = int(lists().indexOf(value[QLatin1String("name")].toString()));
            list >= 0 && value[QLatin1String("forItemType")].toInt() == kAnime)
            listOf.insert(value[QLatin1String("id")].toInteger(), list);
    QHash<qint64, QList<QJsonObject>> chaptersOf;
    for (const QJsonValue &value : backup.value(QLatin1String("chapters")).toArray())
        chaptersOf[value[QLatin1String("mangaId")].toInteger()].append(value.toObject());
    struct Play { qint64 at = 0, chapter = 0; };
    QHash<qint64, Play> playOf;
    for (const QJsonValue &value : backup.value(QLatin1String("history")).toArray()) {
        const Play play{value[QLatin1String("date")].toString().toLongLong() / 1000, value[QLatin1String("chapterId")].toInteger()};
        if (Play &last = playOf[value[QLatin1String("mangaId")].toInteger()]; play.at > last.at) last = play;
    }

    QSqlDatabase db = library.database();
    const auto run = [&](QSqlQuery &query) {
        if (done.problem.isEmpty() && !query.exec()) done.problem = query.lastError().text();
        return done.problem.isEmpty();
    };
    const double watched = Settings::instance().watchedFraction();
    const bool keepsHistory = Settings::instance().keepHistory();
    if (!db.transaction()) done.problem = db.lastError().text();
    for (const QJsonValue &value : backup.value(QLatin1String("manga")).toArray()) {
        const QJsonObject manga = value.toObject();
        const QString show = manga.value(QLatin1String("link")).toString();
        if (manga.value(QLatin1String("itemType")).toInt() != kAnime || show.isEmpty()) continue;
        const Extension *site = byName(manga.value(QLatin1String("source")).toString());
        if (!site) {
            ++done.others;
            continue;
        }
        const qint64 id = manga.value(QLatin1String("id")).toInteger();
        int list = -1;
        if (manga.value(QLatin1String("favorite")).toBool()) {
            list = Library::Watching;
            for (const QJsonValue &category : manga.value(QLatin1String("categories")).toArray())
                if (const auto named = listOf.constFind(category.toInteger()); named != listOf.cend()) {
                    list = *named;
                    break;
                }
        }

        // the same link on another site is another show, but AoWave keys shows by link
        QSqlQuery known = prepared(db, QStringLiteral("SELECT provider, library_type, last_played_at, place FROM shows WHERE link = ?"), {show});
        if (!run(known)) break;
        const bool here = known.next();
        if (const QString provider = known.value(0).toString(); here && !provider.isEmpty() && provider != site->provider) continue;
        const bool listed = here && known.value(1).toInt() >= 0;
        const qint64 playedHere = here ? known.value(2).toLongLong() : 0;
        const QString placeHere = here ? known.value(3).toString() : QString();
        const Play play = playOf.value(id);
        if (list < 0 && !listed && (!keepsHistory || play.at <= 0)) continue;

        library.nameShow(show, manga.value(QLatin1String("name")).toString(), site->provider, coverOf(manga));
        if (list >= 0 && !listed) {
            QSqlQuery add = prepared(db, QStringLiteral("UPDATE shows SET library_type = ?, changed_at = ?, sort_order = "
                                                        "(SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?) WHERE link = ?"),
                                     {list, QDateTime::currentMSecsSinceEpoch(), list, show});
            if (!run(add)) break;
        }

        struct Stored { QString link; double mark; qint64 duration; };
        QHash<QString, Stored> stored;
        QSet<int> taken;
        QSqlQuery marks = prepared(db, QLatin1String("SELECT link, row, ") + QLatin1String(Store::kProgress)
                                           + QLatin1String(" FROM episodes WHERE show_link = ? ORDER BY row < 0, row"), {show});
        if (!run(marks)) break;
        while (marks.next()) {
            const QString link = marks.value(0).toString();
            const Progress progress = Progress::read(marks, 2);
            taken.insert(marks.value(1).toInt());
            if (const QString url = episodeUrl(site->provider, link); !stored.contains(url)) stored.insert(url, {link, progress.mark(), progress.duration});
        }

        QString played, last;
        const QList<QJsonObject> chapters = chaptersOf.value(id);
        for (int row = 0; row < chapters.size(); ++row) {
            const QJsonObject &chapter = chapters.at(row);
            const QString url = chapter.value(QLatin1String("url")).toString();
            if (url.isEmpty()) continue;
            const EpisodeState state = stateOf(chapter);
            const bool atPlay = play.at > 0 && chapter.value(QLatin1String("id")).toInteger() == play.chapter;
            const double there = state.read ? 1 : qMax(0.0, state.fraction);
            const auto it = stored.constFind(url);
            const double was = it != stored.cend() ? it->mark : 0;
            // one unmarked here stays so until watched there
            const double mark = was < 0 && there < watched ? was : std::max(was, there);
            const QString link = it != stored.cend() ? it->link
                                 : site->provider == QLatin1String("AnimePahe") ? QLatin1Char('/') + url : url;
            if (it == stored.cend() ? mark > 0 || atPlay : mark != was) {
                const QString name = chapter.value(QLatin1String("name")).toString();
                const double number = episodeNumber(name);
                QSqlQuery save = prepared(db, QStringLiteral("INSERT INTO episodes (show_link, link, row, number, title, titled, watched, position, duration, uncounted) "
                                                             "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(show_link, link) DO UPDATE SET "
                                                             "watched = excluded.watched, position = excluded.position, duration = excluded.duration, "
                                                             "uncounted = excluded.uncounted, changed_at = excluded.changed_at"),
                                          QVariantList{show, link, taken.contains(row) ? -1 : row, number, number < 0 ? name : QString(), number < 0}
                                              + Progress::of(mark, state.seconds, it != stored.cend() ? it->duration : 0).binds());
                if (!run(save)) break;
            }
            if (atPlay) played = link;
            if (mark >= watched) last = link;
        }

        const bool later = play.at > playedHere;
        const QString place = later && !played.isEmpty() ? played : placeHere.isEmpty() ? last : placeHere;
        if (place != placeHere) {
            QSqlQuery move = prepared(db, QStringLiteral("UPDATE shows SET place = ?, place_count = -1 WHERE link = ?"), {place, show});
            if (!run(move)) break;
        }
        if (const int now = listed ? known.value(1).toInt() : list; now >= 0 && (!listed || place != placeHere)) done.moved.append({show, site->provider, now, listed});
        if (later && keepsHistory) {
            QSqlQuery seen = prepared(db, QStringLiteral("UPDATE shows SET last_played_at = ?, hidden = 0 WHERE link = ?"), {play.at, show});
            if (!run(seen)) break;
        }
        ++done.shows;
    }
    if (done.problem.isEmpty() && !db.commit()) done.problem = db.lastError().text();
    if (!done.problem.isEmpty()) db.rollback();
    else if (done.shows == 0)
        done.problem = done.others > 0 ? QCoreApplication::translate("Mangayomi", "No show in it is from a site AoWave has.")
                                       : QCoreApplication::translate("Mangayomi", "There is no show in it to add.");
    return done;
}
