#include "library/keepsakes.h"
#include "app/logger.h"
#include "app/settings.h"
#include "library/library.h"
#include "library/store.h"
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QRandomGenerator>
#include <QSaveFile>
#include <QSqlError>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>

using Store::prepared;

namespace {

constexpr int kFrames = 80;
constexpr int kFrameWidth = 960;
// one untouched this long may as well be a new one
constexpr int kForgottenDays = 30;

bool run(QSqlQuery &query) {
    if (query.exec()) return true;
    logError() << "Keepsakes" << query.lastError().text();
    return false;
}

QDate dayOf(const QVariant &value) { return QDate::fromString(value.toString(), Qt::ISODate); }

QDate mondayOf(QDate day) { return day.addDays(1 - day.dayOfWeek()); }

// a null string is a NULL to SQLite
QString text(const QString &string) { return string.isNull() ? QStringLiteral("") : string; }

QString framesDir() { return Settings::dataDir() + QStringLiteral("/cache/frames"); }

}

Keepsakes::Keepsakes(Library &library, QObject *parent) : QObject(parent), m_library(library) {
    // a copy read back or a show forgotten takes them along
    connect(&library, &Library::marksChanged, this, [this] {
        emit notesChanged();
        emit photosChanged();
    });
    connect(&library, &Library::watchTimeChanged, this, &Keepsakes::countStickers);
    readStickers();
}

Keepsakes::~Keepsakes() {
    finish();
}

void Keepsakes::finish() {
    m_cancel.cancel();
    m_runs.waitAll("Keepsakes");
}

QString Keepsakes::note(const QString &link) const {
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT text FROM notes WHERE show_link = ?"), {link});
    return run(query) && query.next() ? query.value(0).toString() : QString();
}

void Keepsakes::setNote(const QString &link, const QString &title, const QString &provider, const QString &cover, const QString &words) {
    if (link.isEmpty()) return;
    const QString kept = words.trimmed();
    if (kept == note(link)) return;
    if (!kept.isEmpty()) m_library.nameShow(link, title, provider, cover);
    QSqlQuery query = kept.isEmpty()
        ? prepared(m_library.database(), QStringLiteral("DELETE FROM notes WHERE show_link = ?"), {link})
        : prepared(m_library.database(), QStringLiteral("INSERT OR REPLACE INTO notes (show_link, text, changed_at) VALUES (?, ?, ?)"),
                   {link, kept, QDateTime::currentMSecsSinceEpoch()});
    if (run(query)) emit notesChanged();
}

QVariantList Keepsakes::findNotes(const QString &words, int limit) const {
    QVariantList found;
    const QString wanted = words.simplified();
    if (wanted.isEmpty()) return found;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT n.show_link, s.title, s.provider, s.cover, n.text FROM notes n "
                                                                    "LEFT JOIN shows s ON s.link = n.show_link ORDER BY n.changed_at DESC"));
    if (!run(query)) return found;
    while (query.next() && found.size() < limit) {
        const QString note = query.value(4).toString().simplified();
        const qsizetype at = note.indexOf(wanted, 0, Qt::CaseInsensitive);
        if (at < 0) continue;
        const qsizetype from = at < 40 ? 0 : note.lastIndexOf(QLatin1Char(' '), at - 24) + 1;
        const QString part = (from > 0 ? QStringLiteral("…") : QString()) + note.mid(from, 120) + (from + 120 < note.size() ? QStringLiteral("…") : QString());
        found.append(QVariantMap{{"link", query.value(0)}, {"title", query.value(1)}, {"provider", query.value(2)},
                                 {"cover", query.value(3)}, {"text", part}});
    }
    return found;
}

QVariantList Keepsakes::photos(const QString &link) const {
    QVariantList photos;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT file, episode, at, taken_at FROM photos WHERE show_link = ? "
                                                                    "ORDER BY taken_at DESC, rowid DESC"), {link});
    if (!run(query)) return photos;
    while (query.next())
        if (const QString file = query.value(0).toString(); QFileInfo::exists(file))
            photos.append(QVariantMap{{"file", QUrl::fromLocalFile(file).toString()}, {"episode", query.value(1)},
                                      {"at", query.value(2)}, {"taken", query.value(3)}});
    return photos;
}

void Keepsakes::addPhoto(const QString &file, const QString &link, const QString &episode, double at) {
    if (link.isEmpty()) return;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("INSERT OR REPLACE INTO photos (file, show_link, episode, at, taken_at) VALUES (?, ?, ?, ?, ?)"),
                               {QDir::cleanPath(file), link, text(episode), at, QDateTime::currentSecsSinceEpoch()});
    if (!run(query)) return;
    emit photosChanged();
    emit photoTaken({{"file", QUrl::fromLocalFile(file).toString()}, {"link", link}, {"episode", episode}, {"at", at}});
}

QVariantList Keepsakes::dropPhoto(const QString &file) {
    const QVariantList path{QUrl(file).toLocalFile()};
    QSqlQuery row = prepared(m_library.database(), QStringLiteral("SELECT file, show_link, episode, at, taken_at FROM photos WHERE file = ?"), path);
    if (!run(row) || !row.next()) return {};
    const QVariantList photo{row.value(0), row.value(1), row.value(2), row.value(3), row.value(4)};
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("DELETE FROM photos WHERE file = ?"), path);
    if (run(query)) emit photosChanged();
    return photo;
}

void Keepsakes::restorePhoto(const QVariantList &photo) {
    if (photo.isEmpty()) return;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("INSERT OR REPLACE INTO photos (file, show_link, episode, at, taken_at) VALUES (?, ?, ?, ?, ?)"), photo);
    if (run(query)) emit photosChanged();
}

void Keepsakes::readStickers() {
    QVariantList all;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT id, kind, why, earned_at, page, x, y, turn FROM stickers ORDER BY earned_at DESC, id DESC"));
    if (run(query))
        while (query.next()) {
            const QString kind = query.value(1).toString(), why = query.value(2).toString();
            const bool show = kind == QLatin1String("season") || kind == QLatin1String("ten");
            all.append(QVariantMap{{"id", query.value(0)}, {"kind", kind}, {"why", why}, {"link", show ? why : QString()},
                                   {"title", show ? m_library.titleOf(why) : QString()},
                                   {"cover", show ? m_library.savedEntry(why).cover : QString()}, {"at", query.value(3)},
                                   {"page", query.value(4)}, {"x", query.value(5)}, {"y", query.value(6)}, {"turn", query.value(7)}});
        }
    if (all == m_stickers) return;
    m_stickers = all;
    emit stickersChanged();
}

void Keepsakes::countStickers() {
    QList<std::tuple<QString, QString, qint64>> earned;
    const auto each = [&](const char *sql, const std::function<void(QSqlQuery &)> &take) {
        QSqlQuery query = prepared(m_library.database(), QLatin1String(sql));
        if (run(query))
            while (query.next()) take(query);
    };
    const auto when = [](const QVariant &day) { return dayOf(day).startOfDay().toSecsSinceEpoch(); };
    each("SELECT show_link, MIN(day) FROM watch_time WHERE completed > 0 GROUP BY show_link", [&](QSqlQuery &row) {
        earned.append({QStringLiteral("season"), row.value(0).toString(), when(row.value(1))});
    });
    each("SELECT show_link, updated_at, service, score FROM tracker_links WHERE score > 0", [&](QSqlQuery &row) {
        const double full = fullScore ? fullScore(row.value(2).toString()) : 0;
        if (full > 0 && row.value(3).toDouble() >= full) earned.append({QStringLiteral("ten"), row.value(0).toString(), row.value(1).toLongLong()});
    });
    each("SELECT hour, MIN(day) FROM watch_time WHERE hour IN (3, 5) AND seconds > 300 GROUP BY hour", [&](QSqlQuery &row) {
        earned.append({row.value(0).toInt() == 3 ? QStringLiteral("night") : QStringLiteral("dawn"), QString(), when(row.value(1))});
    });
    int episodes = 0, run = 0;
    QDate last;
    each("SELECT day, SUM(finished), SUM(seconds) FROM watch_time GROUP BY day ORDER BY day", [&](QSqlQuery &row) {
        const int before = episodes, today = row.value(1).toInt();
        const QDate day = dayOf(row.value(0));
        episodes += today;
        if (before == 0 && episodes > 0) earned.append({QStringLiteral("first"), QString(), when(row.value(0))});
        for (const int mark : {10, 50, 100, 200, 300, 500, 750, 1000, 1500, 2000, 3000, 5000})
            if (before < mark && episodes >= mark) earned.append({QStringLiteral("episodes"), QString::number(mark), when(row.value(0))});
        if (today >= 10) earned.append({QStringLiteral("spree"), QString(), when(row.value(0))});
        if (row.value(2).toDouble() < 300) return;
        run = last.isValid() && last.daysTo(day) == 1 ? run + 1 : 1;
        last = day;
        for (const int mark : {7, 30, 100, 365})
            if (run == mark) earned.append({QStringLiteral("streak"), QString::number(mark), when(row.value(0))});
    });
    QVariantList fresh;
    for (const auto &[kind, why, at] : std::as_const(earned)) {
        QSqlQuery insert = prepared(m_library.database(), QStringLiteral("INSERT OR IGNORE INTO stickers (kind, why, earned_at) VALUES (?, ?, ?)"), {kind, text(why), at});
        if (::run(insert) && insert.numRowsAffected() > 0) fresh << insert.lastInsertId();
    }
    // also what went with a show, or moved with it
    readStickers();
    // the first count of a run announces none, as those were earned before it
    if (std::exchange(m_counted, true))
        for (const QVariant &one : std::as_const(m_stickers))
            if (fresh.contains(one.toMap().value("id"))) emit stickerEarned(one.toMap());
}

void Keepsakes::stick(int id, const QString &page, double x, double y, double turn) {
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("UPDATE stickers SET page = ?, x = ?, y = ?, turn = ? WHERE id = ?"), {text(page), x, y, turn, id});
    if (run(query)) readStickers();
}

QVariantList Keepsakes::picks(int most) const {
    QVariantList all;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral(
        "SELECT s.link, s.title, s.provider, s.cover, s.library_type = 1, s.last_played_at FROM shows s "
        "LEFT JOIN episodes e ON e.show_link = s.link AND e.link = s.place "
        "WHERE s.library_type = 1 OR (s.library_type IN (0, 2) AND s.place <> '' AND s.last_played_at > 0 AND s.last_played_at < ? "
        "AND (s.total_episodes <= 0 OR CASE WHEN s.place_count >= 0 THEN s.place_count ELSE IFNULL(e.row, -1) + 1 END < s.total_episodes))"),
        {QDateTime::currentDateTime().addDays(-kForgottenDays).toSecsSinceEpoch()});
    if (!run(query)) return all;
    while (query.next())
        all.append(QVariantMap{{"link", query.value(0)}, {"title", query.value(1)}, {"provider", query.value(2)}, {"cover", query.value(3)},
                               {"planned", query.value(4).toBool()}, {"at", query.value(5)}});
    std::shuffle(all.begin(), all.end(), *QRandomGenerator::global());
    return most > 0 ? all.mid(0, most) : all;
}

QStringList Keepsakes::covers(int most) const {
    QStringList found;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT cover FROM shows WHERE library_type >= 0 AND cover <> '' ORDER BY RANDOM() LIMIT ?"), {most});
    if (run(query)) while (query.next()) found << query.value(0).toString();
    return found;
}

QDate Keepsakes::firstMonday() const {
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT MIN(day) FROM watch_time WHERE seconds > 0"));
    const QDate first = run(query) && query.next() ? dayOf(query.value(0)) : QDate();
    return first.isValid() ? mondayOf(first) : first;
}

int Keepsakes::issues() const {
    const QDate first = firstMonday();
    return first.isValid() ? int(first.daysTo(mondayOf(QDate::currentDate())) / 7) : 0;
}

QVariantMap Keepsakes::issue(int number) const {
    const QDate first = firstMonday();
    if (!first.isValid() || number < 1) return {};
    const QDate from = first.addDays(7 * (number - 1));
    QVariantMap issue = span(from, from.addDays(6));
    issue.insert(QStringLiteral("number"), number);
    QSqlQuery before = prepared(m_library.database(), QStringLiteral("SELECT SUM(seconds) FROM watch_time WHERE day BETWEEN ? AND ?"),
                                {from.addDays(-7).toString(Qt::ISODate), from.addDays(-1).toString(Qt::ISODate)});
    issue.insert(QStringLiteral("before"), run(before) && before.next() ? before.value(0).toDouble() : 0.0);
    return issue;
}

int Keepsakes::months() const {
    const QDate first = firstMonday(), today = QDate::currentDate();
    return first.isValid() ? (today.year() - first.year()) * 12 + today.month() - first.month() : 0;
}

QVariantMap Keepsakes::month(int ago) const {
    const QDate today = QDate::currentDate(), from = QDate(today.year(), today.month(), 1).addMonths(-ago), to = from.addMonths(1).addDays(-1);
    QVariantMap month = span(from, to);
    const qint64 begins = from.startOfDay().toSecsSinceEpoch(), ends = to.endOfDay().toSecsSinceEpoch();
    QVariantList photos, stickers;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral("SELECT file, show_link, episode, taken_at FROM photos WHERE taken_at BETWEEN ? AND ? ORDER BY taken_at"),
                               {begins, ends});
    if (run(query))
        while (query.next())
            if (const QString file = query.value(0).toString(); QFileInfo::exists(file))
                photos.append(QVariantMap{{"file", QUrl::fromLocalFile(file).toString()}, {"link", query.value(1)}, {"episode", query.value(2)}, {"taken", query.value(3)}});
    for (const QVariant &one : m_stickers)
        if (const qint64 at = one.toMap().value(QStringLiteral("at")).toLongLong(); at >= begins && at <= ends) stickers << one;
    month.insert({{"photos", photos}, {"stickers", stickers}});
    return month;
}

QVariantList Keepsakes::finished() const {
    QVariantList shows;
    QSqlQuery query = prepared(m_library.database(), QStringLiteral(
        "SELECT w.show_link, s.title, s.provider, MAX(w.day), s.cover FROM watch_time w LEFT JOIN shows s ON s.link = w.show_link "
        "WHERE w.completed > 0 GROUP BY w.show_link ORDER BY 4 DESC"));
    if (!run(query)) return shows;
    while (query.next())
        shows.append(QVariantMap{{"link", query.value(0)}, {"title", query.value(1)}, {"provider", query.value(2)},
                                 {"cover", query.value(4)}, {"at", query.value(3)}});
    return shows;
}

QVariantMap Keepsakes::story(const QString &link) const {
    QSqlQuery query = prepared(m_library.database(), QStringLiteral(
        "SELECT MIN(day), MAX(day), COUNT(DISTINCT day), SUM(seconds), SUM(finished), SUM(CASE WHEN hour BETWEEN 1 AND 4 THEN seconds ELSE 0 END) "
        "FROM watch_time WHERE show_link = ?"), {link});
    if (!run(query) || !query.next() || query.isNull(0)) return {};
    QVariantMap story{{"from", query.value(0)}, {"to", query.value(1)}, {"days", query.value(2)}, {"seconds", query.value(3)},
                      {"episodes", query.value(4)}, {"late", query.value(5)}, {"note", note(link)}, {"photos", photos(link)}, {"score", 0}, {"full", 10}};
    QSqlQuery scored = prepared(m_library.database(), QStringLiteral("SELECT service, score FROM tracker_links WHERE show_link = ? AND score > 0 ORDER BY begins DESC"), {link});
    if (run(scored) && scored.next())
        story.insert({{"score", scored.value(1)}, {"full", fullScore ? fullScore(scored.value(0).toString()) : 10}});
    return story;
}

QVariantMap Keepsakes::span(const QDate &from, const QDate &to) const {
    const QVariantList week{from.toString(Qt::ISODate), to.toString(Qt::ISODate)};
    const auto ask = [&](const char *sql, const QVariantList &binds) {
        QSqlQuery query = prepared(m_library.database(), QLatin1String(sql), binds);
        run(query);
        return query;
    };
    QVariantMap issue{{"from", week[0]}, {"to", week[1]}};

    QVariantList days(from.daysTo(to) + 1, 0.0);
    double seconds = 0;
    int episodes = 0;
    QSqlQuery perDay = ask("SELECT day, SUM(seconds), SUM(finished) FROM watch_time WHERE day BETWEEN ? AND ? GROUP BY day", week);
    while (perDay.next()) {
        days[from.daysTo(dayOf(perDay.value(0)))] = perDay.value(1);
        seconds += perDay.value(1).toDouble();
        episodes += perDay.value(2).toInt();
    }
    issue.insert({{"days", days}, {"seconds", seconds}, {"episodes", episodes}});

    QVariantList all, done, begun;
    QSqlQuery perShow = ask("SELECT w.show_link, s.title, s.provider, SUM(w.seconds) AS spent, SUM(w.finished), SUM(w.completed), "
                            "(SELECT MIN(day) FROM watch_time first WHERE first.show_link = w.show_link), s.cover "
                            "FROM watch_time w LEFT JOIN shows s ON s.link = w.show_link "
                            "WHERE w.day BETWEEN ? AND ? GROUP BY w.show_link ORDER BY spent DESC", week);
    while (perShow.next()) {
        const QString link = perShow.value(0).toString(), title = perShow.value(1).toString();
        if (perShow.value(5).toInt() > 0) done << title;
        if (perShow.value(6).toString() >= week[0].toString()) begun << title;
        all.append(QVariantMap{{"link", link}, {"title", title}, {"provider", perShow.value(2)}, {"seconds", perShow.value(3)},
                               {"episodes", perShow.value(4)}, {"cover", perShow.value(7)}});
    }
    issue.insert({{"shows", all.mid(0, 8)}, {"all", all}, {"done", done}, {"begun", begun}});

    QSqlQuery late = ask("SELECT w.hour, w.day, s.title FROM watch_time w LEFT JOIN shows s ON s.link = w.show_link "
                         "WHERE w.day BETWEEN ? AND ? AND w.hour BETWEEN 1 AND 4 AND w.seconds > 300 ORDER BY w.hour DESC, w.seconds DESC LIMIT 1", week);
    if (late.next()) issue.insert(QStringLiteral("late"), QVariantMap{{"hour", late.value(0)}, {"day", late.value(1)}, {"title", late.value(2)}});
    QSqlQuery spree = ask("SELECT s.title, w.day, SUM(w.finished) AS n FROM watch_time w LEFT JOIN shows s ON s.link = w.show_link "
                          "WHERE w.day BETWEEN ? AND ? GROUP BY w.show_link, w.day "
                          "HAVING n > 2 ORDER BY n DESC LIMIT 1", week);
    if (spree.next()) issue.insert(QStringLiteral("spree"), QVariantMap{{"title", spree.value(0)}, {"day", spree.value(1)}, {"episodes", spree.value(2)}});
    return issue;
}

QString Keepsakes::poster(const QString &link, const QString &title) {
    if (const auto known = m_posters.constFind(link); known != m_posters.cend()) return *known;
    if (!largePoster || link.isEmpty() || title.isEmpty()) return {};
    m_posters.insert(link, {});
    m_runs.add(QtConcurrent::run([this, link, title, type = m_library.savedEntry(link).showType, find = largePoster, cancel = m_cancel] {
        QString found;
        bool answered = true;
        try {
            found = find(title, type, cancel);
        } catch (const std::exception &error) {
            answered = false;
            if (!cancel.isCancelled()) logWarn() << "Keepsakes" << "No larger poster:" << error.what();
        }
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, link, found, answered] {
            if (!answered) m_posters.remove(link);
            else m_posters.insert(link, found);
            if (!found.isEmpty()) emit posterFound(link);
        }, Qt::QueuedConnection);
    }));
    return {};
}

QString Keepsakes::frameFile(const QString &link) {
    return framesDir() + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(link.toUtf8(), QCryptographicHash::Sha1).toHex()) + QStringLiteral(".jpg");
}

QString Keepsakes::lastFrame(const QString &link) const {
    const QFileInfo file(frameFile(link));
    if (link.isEmpty() || !file.exists()) return {};
    // another picture under the same name is to be read anew
    QUrl url = QUrl::fromLocalFile(file.filePath());
    url.setQuery(QString::number(file.lastModified().toSecsSinceEpoch()));
    return url.toString();
}

void Keepsakes::moveFrame(const QString &from, const QString &to) {
    if (from != to && QFile::rename(frameFile(from), frameFile(to))) emit frameKept(to);
}

void Keepsakes::keepFrame(const QString &link, const QImage &picture) {
    if (link.isEmpty() || picture.isNull()) return;
    m_runs.add(QtConcurrent::run([this, link, picture] {
        QDir().mkpath(framesDir());
        QSaveFile file(frameFile(link));
        if (!file.open(QIODevice::WriteOnly) || !picture.scaledToWidth(qMin(kFrameWidth, picture.width()), Qt::SmoothTransformation).save(&file, "JPG", 86) || !file.commit()) {
            logWarn() << "Keepsakes" << "could not keep a picture:" << file.errorString();
            return;
        }
        const QFileInfoList all = QDir(framesDir()).entryInfoList({QStringLiteral("*.jpg")}, QDir::Files, QDir::Time);
        for (qsizetype i = kFrames; i < all.size(); ++i) QFile::remove(all[i].filePath());
        QMetaObject::invokeMethod(this, [this, link] { emit frameKept(link); }, Qt::QueuedConnection);
    }));
}
