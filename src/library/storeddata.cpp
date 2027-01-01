#include "library/storeddata.h"
#include "app/logger.h"
#include "app/mainwindow.h"
#include "app/settings.h"
#include "library/choices.h"
#include "library/library.h"
#include "library/mangayomi.h"
#include "library/store.h"
#include "net/client.h"
#include "net/cloudflare.h"
#include "system/platform.h"
#include <QDate>
#include <QDirIterator>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSqlError>
#include <QtConcurrent/QtConcurrentRun>

namespace {

// the first part that fits counts a file
const QList<std::pair<QString, QStringList>> &places() {
    static const QList<std::pair<QString, QStringList>> list{
        {"sites",    {"browser/", "cache/browser/", "provider-cookies.json"}},
        {"pictures", {"cache/images/", "cache/frames/"}},
        {"shaders",  {"cache/mpv/", "cache/patched-shaders/", "cache/warmup/"}},
        {"danmaku",  {"cache/danmaku/", "cache/subtitles/"}},
        {"names",    {"cache/anime-list.json"}},
        {"library",  {"store.db"}},
        {"logs",     {"logs/"}}};
    return list;
}

// "AoWv", so no other SQLite file passes for a copy
constexpr int kCopyId = 0x416F5776;
const QStringList kCopied{QStringLiteral("shows"), QStringLiteral("episodes"), QStringLiteral("files"),
                          QStringLiteral("choices"), QStringLiteral("tracker_links"), QStringLiteral("watch_time"),
                          QStringLiteral("notes"), QStringLiteral("photos"), QStringLiteral("stickers")};

int number(QSqlQuery &query, const QString &sql) { return query.exec(sql) && query.next() ? query.value(0).toInt() : -1; }

}

StoredData::StoredData(Library &library, QObject *parent) : QObject(parent), m_library(library) {
    QDir temp(Settings::tempDir());
    for (const QString &left : temp.entryList({QStringLiteral("before-copy-*")}, QDir::Files)) temp.remove(left);
    Choices &choices = Choices::instance();
    choices.titleOf = [&library](const QString &link) { return library.titleOf(link); };
    connect(&choices, &Choices::changed, this, &StoredData::countsChanged);
    connect(&Settings::instance(), &Settings::storedChanged, this, &StoredData::countsChanged);
    for (const auto signal : {&Library::marksChanged, &Library::watchTimeChanged, &Library::libraryChanged})
        connect(&library, signal, this, &StoredData::countsChanged);
}

StoredData::~StoredData() {
    finish();
    Choices::instance().titleOf = {};
}

void StoredData::finish() {
    m_cancel.cancel();
    waitFor(m_work, "Stored data");
}

QVariantMap StoredData::sweep(const QString &dataDir, const QString &skipped, const QStringList &emptied, const QString &site, const CancelToken &cancel) {
    QVariantMap bytes{{QStringLiteral("other"), 0.0}, {QStringLiteral("all"), 0.0}};
    for (const auto &[part, under] : places()) bytes.insert(part, 0.0);
    const QString skip = skipped.isEmpty() ? QString() : QDir::cleanPath(skipped) + QLatin1Char('/');
    const QString one = QLatin1String("browser/") + site + QLatin1Char('/');
    QDirIterator it(dataDir, QDir::Files | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
    while (it.hasNext() && !(emptied.isEmpty() && cancel.isCancelled())) {
        const QFileInfo file = it.nextFileInfo();
        const QString path = file.filePath(), name = path.mid(dataDir.size() + 1);
        if (!skip.isEmpty() && path.startsWith(skip, Qt::CaseInsensitive)) continue;
        QString part = QStringLiteral("other");
        for (const auto &[place, under] : places())
            if (std::any_of(under.cbegin(), under.cend(), [&](const QString &at) { return name.startsWith(at); })) { part = place; break; }
        const bool goes = emptied.contains(part) && (site.isEmpty() || name.startsWith(one) || name.startsWith(QLatin1String("cache/") + one));
        if (goes && QFile::remove(path)) continue;
        QStringList sums{part, QStringLiteral("all")};
        if (const QString folder = name.section(QLatin1Char('/'), name.startsWith(QLatin1String("cache/")) ? 2 : 1,
                                                name.startsWith(QLatin1String("cache/")) ? 2 : 1);
            part == QLatin1String("sites") && !folder.isEmpty())
            sums << QLatin1String("sites/") + folder;
        for (const QString &sum : std::as_const(sums)) bytes[sum] = bytes.value(sum).toDouble() + double(file.size());
    }
    return bytes;
}

void StoredData::work(const QStringList &emptied, const QString &site) {
    if (std::exchange(m_busy, true)) return;
    emit busyChanged();
    m_cancel = CancelToken{};
    const double before = m_bytes.value(QStringLiteral("all")).toDouble();
    m_work = QtConcurrent::run([this, emptied, site, before, cancel = m_cancel] {
        const QString data = Settings::dataDir(), downloads = Settings::instance().downloadDir();
        QVariantMap bytes = sweep(data, downloads, emptied, site, cancel);
        // the browser lets go of a site's files a moment after it closes
        for (int tries = 0; emptied.contains(QStringLiteral("sites")) && tries < 6 && !cancel.isCancelled(); ++tries) {
            Client(cancel, false).sleep(500);
            bytes = sweep(data, downloads, emptied, site);
        }
        QMetaObject::invokeMethod(this, [this, bytes, before, emptied] {
            m_bytes = bytes;
            m_busy = false;
            emit bytesChanged();
            emit busyChanged();
            if (!emptied.isEmpty())
                MainWindow::instance().reportDone(tr("Freed %1.").arg(QLocale().formattedDataSize(
                    qMax<qint64>(0, qint64(before - bytes.value(QStringLiteral("all")).toDouble())), 1, QLocale::DataSizeTraditionalFormat)));
        }, Qt::QueuedConnection);
    });
}

void StoredData::measure() { work({}, {}); }

void StoredData::empty(const QString &part, const QString &site) {
    if (m_busy) return;
    if (part == QLatin1String("sites")) Cloudflare::forgetSites(site.isEmpty() ? QStringList() : QStringList{site});
    if (part == QLatin1String("logs")) Log::emptyFile();
    work(part == QLatin1String("made") ? QStringList{QStringLiteral("shaders"), QStringLiteral("danmaku"), QStringLiteral("names")}
                                       : QStringList{part}, site);
}

QVariantMap StoredData::counts() const {
    QSqlQuery query(m_library.database());
    return {{QStringLiteral("shows"), number(query, QStringLiteral("SELECT COUNT(*) FROM (SELECT link FROM shows WHERE last_played_at > 0 "
                                                                   "UNION SELECT show_link FROM episodes WHERE position > 0 "
                                                                   "AND show_link NOT IN (SELECT link FROM shows WHERE library_type >= 0))"))},
            {QStringLiteral("files"), number(query, QStringLiteral("SELECT COUNT(*) FROM files"))},
            {QStringLiteral("days"), number(query, QStringLiteral("SELECT COUNT(DISTINCT day) FROM watch_time"))},
            {QStringLiteral("searches"), Settings::instance().history(QStringLiteral("search/history")).size()},
            {QStringLiteral("choices"), Choices::instance().all().size()},
            {QStringLiteral("servers"), Settings::instance().section(Config::ServerPicks).size()}};
}

QVariantList StoredData::list(const QString &kind) const {
    QVariantList rows;
    const Settings &settings = Settings::instance();
    const auto add = [&rows](const QString &id, const QString &title, QVariantMap more) {
        more.insert({{QStringLiteral("id"), id}, {QStringLiteral("title"), title.isEmpty() ? id : title}});
        rows << more;
    };
    QSqlQuery query(m_library.database());
    if (kind == QLatin1String("history")) {
        if (query.exec(QStringLiteral("SELECT link, title, IFNULL(provider, ''), last_played_at FROM shows WHERE last_played_at > 0 UNION ALL "
                                      "SELECT show_link, '', '', MAX(last_played_at) FROM episodes WHERE position > 0 "
                                      "AND show_link NOT IN (SELECT link FROM shows WHERE library_type >= 0 OR last_played_at > 0) GROUP BY show_link UNION ALL "
                                      "SELECT path, '', NULL, last_played_at FROM files ORDER BY 4 DESC")))
            while (query.next()) {
                const QString id = query.value(0).toString(), title = query.value(1).toString();
                const bool file = query.value(2).isNull();
                add(id, file ? QFileInfo(id).fileName() : title.isEmpty() ? m_library.titleOf(id) : title,
                    {{QStringLiteral("provider"), query.value(2)}, {QStringLiteral("file"), file}, {QStringLiteral("at"), query.value(3)}});
            }
    } else if (kind == QLatin1String("statistics")) {
        if (query.exec(QStringLiteral("SELECT w.show_link, s.title, s.provider, SUM(w.seconds), MAX(w.day) FROM watch_time w "
                                      "LEFT JOIN shows s ON s.link = w.show_link GROUP BY w.show_link ORDER BY 5 DESC, 4 DESC")))
            while (query.next())
                add(query.value(0).toString(), query.value(1).toString(),
                    {{QStringLiteral("provider"), query.value(2)}, {QStringLiteral("seconds"), query.value(3)}, {QStringLiteral("day"), query.value(4)}});
    } else if (kind == QLatin1String("searches")) {
        for (const QString &search : settings.history(QStringLiteral("search/history"))) add(search, search, {});
    } else if (kind == QLatin1String("choices")) {
        QList<Choices::Show> all = Choices::instance().all();
        std::stable_sort(all.begin(), all.end(), [](const auto &a, const auto &b) { return a.changedAt > b.changedAt; });
        for (const Choices::Show &show : std::as_const(all))
            add(show.link, m_library.titleOf(show.link), {{QStringLiteral("kinds"), show.kinds}, {QStringLiteral("at"), show.changedAt / 1000}});
        const QMap<QString, QString> servers = settings.section(Config::ServerPicks);
        for (auto it = servers.cbegin(); it != servers.cend(); ++it)
            add(QLatin1String("server/") + it.key(), it.key(), {{QStringLiteral("server"), it.value()}});
    } else if (kind == QLatin1String("sites")) {
        QMap<QString, QVariant> sites;
        for (const QString &owner : Cloudflare::storedSites()) sites.insert(owner, 0.0);
        for (const QString &place : {QStringLiteral("/browser"), QStringLiteral("/cache/browser")})
            for (const QFileInfo &folder : QDir(Settings::dataDir() + place).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot))
                sites.insert(folder.fileName(), 0.0);
        for (auto it = sites.cbegin(); it != sites.cend(); ++it)
            add(it.key(), it.key(), {{QStringLiteral("bytes"), m_bytes.value(QLatin1String("sites/") + it.key())}});
    }
    return rows;
}

static QVariantMap takeChoices(const QStringList &shows) {
    const QVariantList taken = Choices::instance().take(shows);
    return taken.isEmpty() ? QVariantMap() : QVariantMap{{QStringLiteral("choices"), taken}};
}

int StoredData::keep(const QVariantMap &dropped) {
    if (dropped.isEmpty()) return 0;
    m_dropped.insert(++m_last, dropped);
    emit countsChanged();
    return m_last;
}

int StoredData::drop(const QString &kind, int months, const QStringList &ids) {
    Settings &settings = Settings::instance();
    const QDateTime since = QDateTime::currentDateTime().addMonths(-months);
    const qint64 before = months > 0 ? since.toSecsSinceEpoch() : 0;
    if (kind == QLatin1String("history")) return keep(m_library.dropHistory(ids, before));
    if (kind == QLatin1String("statistics"))
        return keep(m_library.dropWatchTime(ids, months > 0 ? since.date().toString(Qt::ISODate) : QString()));
    if (kind == QLatin1String("searches")) {
        const QString key = QStringLiteral("search/history");
        const QStringList all = settings.history(key);
        if (all.isEmpty()) return 0;
        for (const QString &search : ids.isEmpty() ? all : ids) settings.removeFromHistory(key, search);
        return keep({{key, all}});
    }
    if (kind != QLatin1String("choices")) return 0;
    QStringList shows;
    QMap<QString, QString> servers = settings.section(Config::ServerPicks);
    const QMap<QString, QString> had = servers;
    for (const Choices::Show &show : Choices::instance().all())
        if (ids.isEmpty() ? before == 0 || show.changedAt < before * 1000 : ids.contains(show.link)) shows << show.link;
    // the server a site starts on has no age
    servers.removeIf([&](QMap<QString, QString>::iterator pick) { return ids.isEmpty() ? before == 0 : ids.contains(QLatin1String("server/") + pick.key()); });
    QVariantMap dropped = takeChoices(shows);
    if (servers != had) {
        settings.setSection(Config::ServerPicks, servers);
        emit serversChanged();
        QVariantMap gone;
        for (auto it = had.cbegin(); it != had.cend(); ++it)
            if (!servers.contains(it.key())) gone.insert(it.key(), it.value());
        dropped.insert(QStringLiteral("servers"), gone);
    }
    return keep(dropped);
}

int StoredData::dropShow(const QString &link) {
    QVariantMap dropped = m_library.dropShow(link);
    dropped.insert(takeChoices({link}));
    return keep(dropped);
}

void StoredData::undo(int number) {
    const QVariantMap dropped = m_dropped.take(number);
    if (dropped.isEmpty()) return;
    if (const QString copy = dropped.value(QStringLiteral("copy")).toString(); !copy.isEmpty()) {
        QString problem = takeCopy(copy);
        emit copied(dropped.value(QStringLiteral("replaces")).toBool() && !problem.isEmpty());
        if (problem.isEmpty()) {
            QFile::remove(copy);
            return;
        }
        // kept outside temp, which the next start clears
        const QString kept = Settings::dataDir() + QDateTime::currentDateTime().toString(QStringLiteral("'/before-copy-'yyyyMMdd-HHmmss'.aowave'"));
        if (Platform::replaceFile(copy, kept)) problem += QLatin1Char('\n') + tr("What was there before is in %1.").arg(QDir::toNativeSeparators(kept));
        MainWindow::instance().reportWarning(problem, tr("Your data"));
        return;
    }
    Settings &settings = Settings::instance();
    m_library.putBack(dropped);
    Choices::instance().restore(dropped.value(QStringLiteral("choices")).toList());
    const QString key = QStringLiteral("search/history");
    if (const QStringList searches = dropped.value(key).toStringList(); !searches.isEmpty()) settings.restoreHistory(key, searches);
    if (const QVariantMap gone = dropped.value(QStringLiteral("servers")).toMap(); !gone.isEmpty()) {
        QMap<QString, QString> servers = settings.section(Config::ServerPicks);
        for (auto it = gone.cbegin(); it != gone.cend(); ++it)
            if (!servers.contains(it.key())) servers.insert(it.key(), it.value().toString());
        settings.setSection(Config::ServerPicks, servers);
        emit serversChanged();
    }
    emit countsChanged();
}

void StoredData::settle(int number) {
    const QVariantMap dropped = m_dropped.take(number);
    const QString copy = dropped.value(QStringLiteral("copy")).toString();
    if (copy.isEmpty()) return;
    QFile::remove(copy);
    emit copied(dropped.value(QStringLiteral("replaces")).toBool());
}

QString StoredData::writeCopy(const QString &path) const {
    const QString part = path + QStringLiteral(".part");
    QFile::remove(part);
    QSqlDatabase db = m_library.database();
    QSqlQuery attach = Store::prepared(db, QStringLiteral("ATTACH ? AS copy"), {part});
    if (!attach.exec()) return attach.lastError().text();
    QString problem;
    const auto run = [&](QSqlQuery &step) {
        if (problem.isEmpty() && !step.exec()) problem = step.lastError().text();
    };
    const auto sql = [&](const QString &text, const QVariantList &binds = {}) {
        QSqlQuery step = Store::prepared(db, text, binds);
        run(step);
    };
    if (!db.transaction()) problem = db.lastError().text();
    for (const QString &table : kCopied) sql(QStringLiteral("CREATE TABLE copy.%1 AS SELECT * FROM main.%1").arg(table));
    sql(QStringLiteral("CREATE TABLE copy.settings (key TEXT PRIMARY KEY, value TEXT)"));
    const QVariantMap settings = Settings::instance().copied();
    for (auto it = settings.cbegin(); it != settings.cend(); ++it)
        sql(QStringLiteral("INSERT INTO copy.settings VALUES (?, ?)"),
            {it.key(), QString::fromUtf8(QJsonDocument(QJsonObject{{QStringLiteral("v"), QJsonValue::fromVariant(it.value())}}).toJson(QJsonDocument::Compact))});
    if (!problem.isEmpty()) db.rollback();
    else if (!db.commit()) problem = db.lastError().text();
    sql(QStringLiteral("PRAGMA copy.user_version = %1").arg(Store::version()));
    sql(QStringLiteral("PRAGMA copy.application_id = %1").arg(kCopyId));
    QSqlQuery detach(db);
    if (!detach.exec(QStringLiteral("DETACH copy")) && problem.isEmpty()) problem = detach.lastError().text();
    if (problem.isEmpty() && !Platform::replaceFile(part, path)) problem = tr("The file could not be written.");
    if (!problem.isEmpty()) QFile::remove(part);
    return problem;
}

QString StoredData::takeCopy(const QString &path) {
    if (!QFileInfo::exists(path)) return tr("The file is gone.");
    QSqlDatabase db = m_library.database();
    QSqlQuery query(db);
    QSqlQuery attach = Store::prepared(db, QStringLiteral("ATTACH ? AS copy"), {path});
    if (!attach.exec()) return attach.lastError().text();
    QString problem;
    if (number(query, QStringLiteral("PRAGMA copy.application_id")) != kCopyId) problem = tr("This is no copy made by AoWave.");
    else if (!Store::reads(number(query, QStringLiteral("PRAGMA copy.user_version")))) problem = tr("Another version of AoWave made this copy.");
    QVariantMap settings;
    if (problem.isEmpty()) {
        query.exec(QStringLiteral("SELECT key, value FROM copy.settings"));
        while (query.next())
            settings.insert(query.value(0).toString(), QJsonDocument::fromJson(query.value(1).toString().toUtf8()).object().value(QStringLiteral("v")).toVariant());
        problem = query.lastError().text();
    }
    query.finish();
    if (problem.isEmpty() && !db.transaction()) problem = db.lastError().text();
    for (const QString &table : kCopied)
        if (problem.isEmpty() && !query.exec(QStringLiteral("DELETE FROM main.%1").arg(table))) problem = query.lastError().text();
    if (problem.isEmpty()) problem = Store::copyTables(db, QStringLiteral("copy"), kCopied);
    if (!problem.isEmpty()) db.rollback();
    else if (!db.commit()) problem = db.lastError().text();
    query.finish();
    query.exec(QStringLiteral("DETACH copy"));
    if (!problem.isEmpty()) return problem;
    Settings::instance().takeCopied(settings);
    m_library.rereadAll();
    emit taken();
    emit countsChanged();
    return {};
}

void StoredData::saveCopy(const QUrl &file) {
    const QString path = file.toLocalFile();
    if (path.isEmpty()) return;
    if (const QString problem = writeCopy(path); !problem.isEmpty())
        return MainWindow::instance().reportWarning(tr("Could not save the copy.\n%1").arg(problem), tr("Your data"));
    MainWindow::instance().reportDone(tr("Saved %1.").arg(QFileInfo(path).fileName()));
}

int StoredData::undoable(bool replaces, const QString &failed, const std::function<QString()> &change) {
    const QString before = Settings::tempDir() + QStringLiteral("/before-copy-%1.aowave").arg(m_last + 1);
    emit copying(replaces);
    QString problem = writeCopy(before);
    if (problem.isEmpty()) problem = change();
    if (problem.isEmpty()) return keep({{QStringLiteral("copy"), before}, {QStringLiteral("replaces"), replaces}});
    emit copied(false);
    QFile::remove(before);
    MainWindow::instance().reportWarning(failed.arg(problem), tr("Your data"));
    return 0;
}

int StoredData::readCopy(const QUrl &file) {
    return undoable(true, tr("Could not read the copy.\n%1"), [&] { return takeCopy(file.toLocalFile()); });
}

void StoredData::saveBackup(const QUrl &file) {
    const QString path = file.toLocalFile();
    if (path.isEmpty()) return;
    const Mangayomi::Backup saved = Mangayomi::writeBackup(m_library, path);
    if (!saved.problem.isEmpty())
        return MainWindow::instance().reportWarning(tr("Could not save the backup.\n%1").arg(saved.problem), tr("Your data"));
    MainWindow::instance().reportDone(tr("Saved %1. Choose Merge when you open it in Mangayomi.").arg(QFileInfo(path).fileName()));
}

QVariantMap StoredData::readBackup(const QUrl &file) {
    Mangayomi::Backup read;
    const int number = undoable(false, tr("Could not open the backup.\n%1"), [&] {
        read = Mangayomi::readBackup(m_library, file.toLocalFile());
        return read.problem;
    });
    if (number == 0) return {};
    m_library.rereadAll();
    for (const auto &[link, provider, list, known] : std::as_const(read.moved)) m_library.fetchEpisodeCount(link, provider, list, known);
    emit countsChanged();
    QString message = read.shows == 1 ? tr("Read 1 show from the backup.") : tr("Read %1 shows from the backup.").arg(read.shows);
    if (read.others > 0)
        message += QLatin1Char(' ') + (read.others == 1 ? tr("1 more is from a site AoWave does not have.")
                                                        : tr("%1 more are from sites AoWave does not have.").arg(read.others));
    return {{QStringLiteral("message"), message}, {QStringLiteral("dropped"), number}};
}
