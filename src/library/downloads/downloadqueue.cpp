#include "library/downloads/downloadqueue.h"
#include <QSqlError>
#include <QDir>
#include <QFileInfo>
#include <QProcess>
#include <QDateTime>
#include <QTimeZone>
#include <QElapsedTimer>
#include <QSqlDatabase>
#include <QSqlQuery>
#include "library/store.h"
#include <QRegularExpression>
#include "providers/showdata.h"
#include "providers/provider.h"
#include "providers/providerlist.h"
#include "app/mainwindow.h"
#include "app/logger.h"
#include "app/settings.h"
#include "system/platform.h"
#include "net/client.h"
#include "net/hlsproxy.h"
#include "app/async.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QCollator>
#include <QDesktopServices>
#include <QStorageInfo>
#include <QLocale>
#include <QUrl>
#include <climits>

// Windows paths ignore case, so two tasks differing only in it would share their parts
static QString ongoingKey(const QString &basePath) { return basePath.toLower(); }

// every part a task can leave, as a retry may have switched servers
static void dropParts(DownloadTask &task) {
    task.removeHalves();
    QDir(task.tmpDir()).removeRecursively();
    QDir(task.outDir()).removeRecursively();
    task.discardSubtitles();
}

// slow on dead shares, so never call it on the GUI thread
static bool folderAnswers(const QString &path) {
    QString folder = QDir::cleanPath(QFileInfo(path).path());
    for (;;) {
        const QDir dir(folder);
        if (dir.exists()) return !dir.isRoot();
        const QString parent = QDir::cleanPath(folder + QStringLiteral("/.."));
        if (dir.isRoot() || parent == folder) return false;
        folder = parent;
    }
}

static QString otherContainer(const QString &path) {
    if (path.endsWith(QLatin1String(".mp4"), Qt::CaseInsensitive)) return path.chopped(4) + QStringLiteral(".mkv");
    if (path.endsWith(QLatin1String(".mkv"), Qt::CaseInsensitive)) return path.chopped(4) + QStringLiteral(".mp4");
    return {};
}

// Windows caps a path component at 255 characters, and suffixes like .part.mkv are added
constexpr qsizetype kNameCap = 200;

QString DownloadQueue::cleanFolderName(const QString &name) {
    static const QList<QPair<QChar, QChar>> replacements = {
        {':', u'꞉'}, {'"', '\''}, {'?', u'？'}, {'*', u'∗'},
        {'|', u'｜'}, {'<', u'≺'}, {'>', u'≻'}, {'/', u'∕'}, {'\\', u'⧵'}
    };
    static const QRegularExpression control(QStringLiteral("[\\x00-\\x1F]"));
    static const QRegularExpression device(QStringLiteral("^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\\..*)?$"),
                                           QRegularExpression::CaseInsensitiveOption);
    QString result = name;
    for (const auto &[from, to] : replacements)
        result.replace(from, to);
    result.remove(control);
    if (result.size() > kNameCap) result.truncate(result.at(kNameCap - 1).isHighSurrogate() ? kNameCap - 1 : kNameCap);
    while (!result.isEmpty() && (result.endsWith(' ') || result.endsWith('.')))
        result.chop(1);
    result = result.trimmed();
    if (const auto match = device.match(result); match.hasMatch()) result.insert(match.capturedLength(1), QLatin1Char('_'));
    return result.isEmpty() ? QStringLiteral("download") : result;
}

QString DownloadQueue::showFolder(const QString &showTitle) {
    return Settings::instance().downloadDir() + "/" + cleanFolderName(showTitle);
}

QString DownloadQueue::episodeFileName(const PlaylistItem &episode) {
    const auto nameOf = [](const PlaylistItem &row) {
        const QString name = row.displayName.trimmed().replace("\n", ". ");
        if (!row.titled || row.airedAt <= 0) return name;
        return QDateTime::fromSecsSinceEpoch(row.airedAt, QTimeZone::UTC).toString(QStringLiteral("yyyy-MM-dd "))
               + name;
    };
    QString name = nameOf(episode);
    int repeats = 0;
    if (const auto list = episode.parent())
        for (const auto &row : list->children()) {
            if (row.data() == &episode) break;
            if (row->displayName == episode.displayName && nameOf(*row) == name) ++repeats;
        }
    if (repeats > 0) {
        const QString number = QStringLiteral(" (%1)").arg(repeats + 1);
        // cut before the number, or the length cap would take it and two episodes would share a file
        if (qsizetype keep = kNameCap - number.size(); name.size() > keep) {
            if (name.at(keep - 1).isHighSurrogate()) --keep;
            name.truncate(keep);
        }
        name += number;
    }
    return cleanFolderName(name);
}

DownloadQueue::EpisodeState DownloadQueue::episodeState(const QString &showTitle, const QString &showLink,
                                                      const PlaylistItem &episode,
                                                      QHash<QString, QSet<QString>> *listings) const {
    if (hasTask(showLink, episode.link, QDir::cleanPath(showFolder(showTitle) + "/" + episodeFileName(episode)))) return Queued;
    return fileOf(showTitle, showLink, episode, listings).isEmpty() ? NotDownloaded : Downloaded;
}

bool DownloadQueue::isTrashing(const QString &path) const {
    return m_trashing.contains(QFileInfo(path).path().toLower(), path.toLower());
}

bool DownloadQueue::alreadyDownloaded(const QString &basePath) const {
    return std::ranges::any_of(QStringList{QStringLiteral(".mp4"), QStringLiteral(".mkv")}, [&](const QString &container) {
        return !isTrashing(basePath + container) && QFile::exists(basePath + container);
    });
}

// by its file, or by its link where the site has renamed it since
bool DownloadQueue::hasTask(const QString &showLink, const QString &episodeLink, const QString &base) const {
    // a cancelled one holds its files until its Undo is over
    const QString key = ongoingKey(base);
    if (m_ongoingPaths.contains(key) && std::ranges::none_of(m_tasks, [&](const auto &task) {
            return task->leaving && ongoingKey(task->basePath()) == key;
        }))
        return true;
    return !episodeLink.isEmpty() && std::ranges::any_of(m_tasks, [&](const auto &task) {
        const DownloadTask::Origin &from = task->origin;
        return !task->leaving && from.showLink == showLink && (from.newLink.isEmpty() ? from.episodeLink : from.newLink) == episodeLink;
    });
}

QString DownloadQueue::fileOf(const QString &showTitle, const QString &showLink, const PlaylistItem &episode,
                              QHash<QString, QSet<QString>> *listings) const {
    const auto list = [&](const QString &folder) {
        if (!listings) return filesIn(folder);
        auto it = listings->constFind(folder);
        if (it == listings->constEnd()) it = listings->insert(folder, filesIn(folder));
        return *it;
    };
    const QFileInfo file(QDir::cleanPath(showFolder(showTitle) + "/" + episodeFileName(episode)));
    const QSet<QString> here = list(file.path());
    if (const QString kept = keptPath(showLink, episode.link); !kept.isEmpty() && !isTrashing(kept)) {
        const QFileInfo keptFile(kept);
        const bool same = QDir::cleanPath(keptFile.path()).compare(file.path(), Qt::CaseInsensitive) == 0;
        if ((same ? here : list(keptFile.path())).contains(keptFile.fileName().toLower())) return kept;
        if (QDateTime::currentMSecsSinceEpoch() - m_prunedAtMs > 10000) m_pruneSoon.start();
    }
    for (const QString &container : {QStringLiteral(".mp4"), QStringLiteral(".mkv")})
        if (here.contains(file.fileName().toLower() + container) && !isTrashing(file.filePath() + container)) return file.filePath() + container;
    return {};
}

// a dead share is listed once per 30 s, a local folder on each ask
QSet<QString> DownloadQueue::filesIn(const QString &folder) const {
    const QString key = QDir::cleanPath(folder).toLower();
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (const auto it = m_listings.constFind(key); it != m_listings.constEnd() && now - it->atMs < 30000)
        return it->names;
    QElapsedTimer timer;
    timer.start();
    QSet<QString> names;
    for (const QString &name : QDir(folder).entryList(QDir::Files)) names.insert(name.toLower());
    if (timer.elapsed() >= 50) m_listings.insert(key, {names, now});
    return names;
}

QString DownloadQueue::keptPath(const QString &showLink, const QString &episodeLink) const {
    if (showLink.isEmpty() || episodeLink.isEmpty()) return {};
    auto it = m_keptByShow.find(showLink);
    if (it == m_keptByShow.end()) {
        QHash<QString, QString> files;
        QSqlQuery query(database());
        query.prepare(QStringLiteral("SELECT episode_link, path FROM finished_downloads WHERE show_link = ? "
                                     "ORDER BY finished_at"));
        query.addBindValue(showLink);
        if (query.exec())
            while (query.next()) files.insert(query.value(0).toString(), query.value(1).toString());
        it = m_keptByShow.insert(showLink, files);
    }
    return it->value(episodeLink);
}

QMap<QString, DownloadQueue::Kept> DownloadQueue::keptOf(const QString &showLink) const {
    QMap<QString, Kept> all;
    QSqlQuery query(database());
    query.prepare(QStringLiteral("SELECT path FROM finished_downloads WHERE show_link = ?"));
    query.addBindValue(showLink);
    if (query.exec())
        while (query.next())
            if (const QString path = query.value(0).toString(); !isTrashing(path) && QFile::exists(path)) all.insert(path, keptFor(path));
    return all;
}

DownloadQueue::Kept DownloadQueue::keptFor(const QString &path) const {
    Kept kept;
    QSqlQuery query(database());
    query.prepare(QStringLiteral("SELECT show_link, provider, show_title, cover, episode_link, episode_index, "
                                 "episode_number, season, extra FROM finished_downloads WHERE path = ? AND show_link != ''"));
    query.addBindValue(QDir::cleanPath(path));
    if (query.exec() && query.next()) {
        kept = {true, query.value(0).toString(), query.value(1).toString(), query.value(2).toString(),
                query.value(3).toString(), query.value(4).toString(), query.value(5).toInt(),
                float(query.value(6).toDouble()), query.value(7).toInt(), query.value(8).toBool()};
    }
    return kept;
}

bool DownloadQueue::owns(const QString &path) const {
    QSqlQuery query(database());
    query.prepare(QStringLiteral("SELECT 1 FROM finished_downloads WHERE path = ?"));
    query.addBindValue(QDir::cleanPath(path));
    return query.exec() && query.next();
}

void DownloadQueue::followShow(const QString &oldLink, const ShowData &show, int total) {
    const auto list = show.playlist();
    if (!list || oldLink.isEmpty() || oldLink == show.link) return;
    const auto rowOf = [&](int season, float number, int index, bool extra, const QString &path) {
        // a dated episode's file leads with its day, and its title follows
        const QString name = QFileInfo(path).fileName();
        const QDate day = QDate::fromString(name.left(10), Qt::ISODate);
        return list->sameEpisode({season, number, index + 1, total, extra, day, day.isValid() ? name.mid(11) : name});
    };
    struct File { QString path; int season, row; float number; };
    QList<File> files;
    QSqlQuery query(database());
    query.prepare(QStringLiteral("SELECT path, season, episode_number, episode_index, extra FROM finished_downloads "
                                 "WHERE show_link = ?"));
    query.addBindValue(oldLink);
    if (query.exec())
        while (query.next()) {
            const QString path = query.value(0).toString();
            const int season = query.value(1).toInt();
            const float number = query.value(2).toFloat();
            files.append({path, season, rowOf(season, number, query.value(3).toInt(), query.value(4).toBool(), path), number});
        }
    QSqlDatabase &db = database();
    const bool atomic = db.transaction();
    QSqlQuery move(db);
    // an episode the new site lacks leaves its file to count by itself, as any file of its folder
    move.prepare(QStringLiteral("UPDATE finished_downloads SET show_link = ?, provider = ?, show_title = ?, cover = ?, "
                                "episode_link = ?, episode_index = ?, season = ?, episode_number = ? WHERE path = ?"));
    const QString site = show.provider ? show.provider->name() : QString();
    for (const File &file : std::as_const(files)) {
        const auto episode = list->at(file.row);
        for (const QVariant &value : QVariantList{show.link, site, show.title, show.coverUrl, episode ? episode->link : QString(""),
                                                  file.row, episode ? episode->season : file.season,
                                                  double(episode ? episode->number : file.number), file.path})
            move.addBindValue(value);
        if (!move.exec()) logWarn() << "Downloads" << "Could not move a download to" << site << move.lastError().text();
    }
    if (atomic && !db.commit()) db.rollback();
    // a waiting one still comes from the old site
    int waiting = 0;
    for (const auto &task : std::as_const(m_tasks)) {
        DownloadTask::Origin &origin = task->origin;
        if (origin.showLink != oldLink) continue;
        origin.episodeIndex = rowOf(origin.episodeSeason, origin.episodeNumber, origin.episodeIndex, origin.extra, task->basePath());
        if (const auto episode = list->at(origin.episodeIndex)) {
            origin.newLink = episode->link;
            origin.episodeSeason = episode->season;
            origin.episodeNumber = episode->number;
        }
        origin.showLink = show.link;
        origin.showName = show.title;
        origin.cover = show.coverUrl;
        origin.moved = true;
        ++waiting;
    }
    if (waiting > 0) saveQueue();
    if (files.isEmpty() && waiting == 0) return;
    logInfo() << "Downloads" << files.size() << "files and" << waiting << "waiting downloads of" << show.title << "count for" << site;
    m_keptByShow.remove(oldLink);
    m_keptByShow.remove(show.link);
    emit finishedChanged();
}

DownloadQueue::DownloadQueue(QObject *parent)
    : QAbstractListModel(parent)
    , m_maxDownloads(qBound(1, Settings::instance().get(Config::MaxDownloads), kMaxDownloadsLimit))
{
    m_threadPool.setMaxThreadCount(m_maxDownloads);
    m_threadPool.setExpiryTimeout(kIdleThreadMs);
    m_resolvePool.setExpiryTimeout(kIdleThreadMs);
    m_giveWay.setInterval(giveWayMs);
    connect(&m_giveWay, &QTimer::timeout, this, [this] {
        // one cancelled may still run, and go on by its Undo
        const bool running = std::ranges::any_of(m_tasks, [](const auto &task) { return task->status() == DownloadTask::Running; });
        m_held = running && playerFirst && playerFirst();
        if (HlsProxy *relay = HlsProxy::instance()) relay->holdDownloads(m_held);
        if (!running) m_giveWay.stop();
    });
    for (auto signal : {&QAbstractItemModel::rowsInserted, &QAbstractItemModel::rowsRemoved})
        connect(this, signal, this, &DownloadQueue::overviewChanged);
    connect(this, &QAbstractItemModel::dataChanged, this, &DownloadQueue::overviewChanged);
    m_pruneSoon.setSingleShot(true);
    m_pruneSoon.setInterval(pruneSoonMs);
    connect(&m_pruneSoon, &QTimer::timeout, this, &DownloadQueue::pruneMissing);
    connect(&m_pruneWatcher, &QFutureWatcher<Pruned>::finished, this, [this] {
        applyPruned(m_pruneWatcher.result());
        if (std::exchange(m_pruneAgain, false)) pruneMissing();
    });
    // queued, so the new translator is in place; a running task's text waits for its next one
    connect(&Settings::instance(), &Settings::uiLanguageChanged, this, [this] {
        QList<int> rows;
        {
            QMutexLocker locker(&m_mutex);
            for (int row = 0; row < m_tasks.size(); ++row) {
                DownloadTask &task = *m_tasks[row];
                const QString text = task.status() == DownloadTask::Queued ? tr("Queued")
                                   : task.status() == DownloadTask::Paused ? tr("Paused")
                                   : task.status() == DownloadTask::Running && task.isPaused() ? tr("Pausing…")
                                                                                                : QString();
                if (text.isEmpty()) continue;
                task.setProgressText(text);
                rows << row;
            }
        }
        for (const int row : std::as_const(rows)) emitRowChanged(row);
    }, Qt::QueuedConnection);
}

DownloadQueue::~DownloadQueue() {
    finish();
}

void DownloadQueue::finish() {
    saveQueue();
    waitFor(m_pruneWatcher, "Downloads prune");
    m_deletions.waitAll("Downloads delete");
    forgetDeleted();
    m_resolveCancel.cancel();
    // cancelled while their worker still ran, so their queued removal never runs now
    QSet<DownloadTask *> cancelled;
    {
        QMutexLocker locker(&m_mutex);
        m_taskQueue.clear();
        for (const auto &task : std::as_const(m_tasks)) {
            if (task->isCancelled()) cancelled.insert(task.data());
            task->setPaused(true);
            task->cancelForQuit();
        }
    }
    // a mux runs on through the quit, so a new launch waits for it rather than start beside it
    SingleInstance::holdLaunches(true);
    m_resolvePool.waitForDone();
    m_threadPool.waitForDone();
    // placed during the quit, so the queued record never ran
    for (const auto &task : std::as_const(m_tasks))
        if (task->placed) insertFinished(*task);
        else if (cancelled.contains(task.data())) dropParts(*task);
    // again, since a final mux runs on through the quit and may place a video or keep it
    m_tasks.removeIf([&](const QSharedPointer<DownloadTask> &task) {
        return task->placed.load() || cancelled.contains(task.data());
    });
    saveQueue();
    SingleInstance::holdLaunches(false);
    database() = QSqlDatabase();
    QSqlDatabase::removeDatabase(QStringLiteral("downloads"));
}

QSqlDatabase &DownloadQueue::database() {
    static QSqlDatabase db;
    if (!db.isValid()) db = Store::open(QStringLiteral("downloads"));
    return db;
}

// deletes one row, as saving the whole table per removal is slow in a bulk cancel
void DownloadQueue::forgetSaved(const QString &basePath) const {
    QSqlDatabase &db = database();
    if (!db.isOpen()) return;
    QSqlQuery query(db);
    query.prepare(QStringLiteral("DELETE FROM downloads WHERE base_path = ?"));
    query.addBindValue(basePath);
    if (!query.exec()) logWarn() << "Downloads" << "could not save the queue:" << query.lastError().text();
}

void DownloadQueue::saveQueue() const {
    QSqlDatabase &db = database();
    if (!db.isOpen()) return;

    QList<QSharedPointer<DownloadTask>> tasks;
    {
        QMutexLocker locker(&m_mutex);
        tasks = m_tasks;
    }

    if (!db.transaction()) {
        logWarn() << "Downloads" << "could not save the queue:" << db.lastError().text();
        return;
    }
    QSqlQuery query(db);
    if (!query.exec(QStringLiteral("DELETE FROM downloads"))) {
        db.rollback();
        logWarn() << "Downloads" << "could not save the queue:" << query.lastError().text();
        return;
    }
    query.prepare(QStringLiteral(
        "INSERT OR REPLACE INTO downloads (base_path, video_name, folder, link, display_name, "
        "provider, episode_link, show_name, episode_number, episode_season, max_height, "
        "show_link, cover, still, episode_index, keep_part, extra, progress) "
        "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)"));
    for (const auto &task : std::as_const(tasks)) {
        const DownloadTask::Origin &origin = task->origin;
        query.addBindValue(task->basePath());
        query.addBindValue(task->videoName);
        query.addBindValue(task->folder);
        query.addBindValue(origin.provider.isEmpty() ? task->link : QString());
        query.addBindValue(task->displayName);
        query.addBindValue(origin.provider);
        query.addBindValue(origin.episodeLink);
        query.addBindValue(origin.showName);
        query.addBindValue(double(origin.episodeNumber));
        query.addBindValue(origin.episodeSeason);
        query.addBindValue(task->maxHeight);
        query.addBindValue(origin.showLink);
        query.addBindValue(origin.cover);
        query.addBindValue(origin.still.isEmpty() ? QString("") : origin.still);
        query.addBindValue(origin.episodeIndex);
        query.addBindValue(task->keepPart ? 1 : 0);
        query.addBindValue(origin.extra ? 1 : 0);
        query.addBindValue(task->progressValue());
        if (!query.exec()) {
            db.rollback();
            logWarn() << "Downloads" << "could not save the queue, the earlier one stays:" << query.lastError().text();
            return;
        }
    }
    if (!db.commit()) {
        db.rollback();
        logWarn() << "Downloads" << "could not save the queue";
    }
}

void DownloadQueue::restoreQueue() {
    QSqlDatabase &db = database();
    if (!db.isOpen()) return;

    QSqlQuery query(db);
    if (!query.exec(QStringLiteral(
            "SELECT video_name, folder, link, display_name, provider, episode_link, show_name, "
            "episode_number, episode_season, max_height, show_link, cover, episode_index, keep_part, extra, still, progress "
            "FROM downloads ORDER BY rowid"))) {
        logWarn() << "Downloads" << "could not read the queue:" << query.lastError().text();
        return;
    }

    QList<QSharedPointer<DownloadTask>> restored;
    while (query.next()) {
        const DownloadTask::Origin origin{query.value(4).toString(), query.value(5).toString(),
                                          query.value(6).toString(), float(query.value(7).toDouble()),
                                          query.value(8).toInt(), query.value(10).toString(),
                                          query.value(11).toString(), query.value(12).toInt(),
                                          query.value(14).toBool(), false, {}, query.value(15).toString()};
        auto task = DownloadTask::restore(query.value(0).toString(), query.value(1).toString(),
                                          query.value(2).toString(), query.value(3).toString(), origin,
                                          query.value(13).toBool());
        if (!task) continue;
        if (alreadyDownloaded(task->basePath())) {
            // the app ended between placing the video and noting it
            if (!owns(task->path())) insertFinished(*task);
            continue;
        }
        task->maxHeight = query.value(9).toInt();
        task->setProgressValue(query.value(16).toInt());
        restored.append(task);
    }
    if (restored.isEmpty()) return;

    beginInsertRows(QModelIndex(), m_tasks.size(), m_tasks.size() + restored.size() - 1);
    {
        QMutexLocker locker(&m_mutex);
        for (const auto &task : restored) {
            m_ongoingPaths.insert(ongoingKey(task->basePath()));
            m_tasks.push_back(task);
        }
    }
    endInsertRows();
    logInfo() << "Downloads" << "restored" << QString::number(restored.size()) << "paused task(s)";
}

int DownloadQueue::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_tasks.count();
}

// only a row count, since views read DownloadList
QVariant DownloadQueue::data(const QModelIndex &, int) const { return {}; }


template <typename Is>
static int countOf(const QList<QSharedPointer<DownloadTask>> &tasks, Is is) {
    return int(std::ranges::count_if(tasks, [&](const auto &task) { return !task->leaving && is(*task); }));
}

QVariantList DownloadQueue::underWay() const {
    QVariantList list;
    for (int row = 0; row < m_tasks.size(); ++row) {
        const DownloadTask &task = *m_tasks.at(row);
        if (task.leaving) continue;
        list << QVariantMap{{"key", task.basePath()}, {"row", row}, {"title", task.displayName}, {"status", int(task.status())},
                            {"progress", task.progressValue()}, {"rate", task.status() == DownloadTask::Running ? task.bytesPerSecond() : 0}};
    }
    return list;
}

int DownloadQueue::taskCount() const {
    return countOf(m_tasks, [](const DownloadTask &) { return true; });
}

int DownloadQueue::active() const {
    return countOf(m_tasks, [](const DownloadTask &task) {
        return task.status() == DownloadTask::Queued || task.status() == DownloadTask::Running;
    });
}

bool DownloadQueue::busy() const {
    return active() > 0 || std::any_of(m_tasks.cbegin(), m_tasks.cend(), [](const auto &task) { return task->retryPending; });
}

int DownloadQueue::paused() const {
    return countOf(m_tasks, [](const DownloadTask &task) { return task.status() == DownloadTask::Paused; });
}

int DownloadQueue::failed() const {
    return countOf(m_tasks, [](const DownloadTask &task) { return task.status() == DownloadTask::Failed; });
}

int DownloadQueue::failedForGood() const {
    return countOf(m_tasks, [](const DownloadTask &task) { return task.status() == DownloadTask::Failed && !task.retryPending; });
}

int DownloadQueue::downloading() const {
    return countOf(m_tasks, [](const DownloadTask &task) { return task.status() == DownloadTask::Running; });
}

QString DownloadQueue::speed() const {
    double bytes = 0;
    for (const auto &task : m_tasks)
        if (task->status() == DownloadTask::Running) bytes += task->bytesPerSecond();
    return bytes > 0 ? QLocale().formattedDataSize(qint64(bytes), 1, QLocale::DataSizeTraditionalFormat) + QStringLiteral("/s") : QString();
}

QString DownloadQueue::timeLeft() const {
    double remaining = 0, rate = 0;
    for (const auto &task : m_tasks) {
        const int status = task->status();
        if (task->leaving || (status != DownloadTask::Queued && status != DownloadTask::Running)) continue;
        remaining += 100 - task->progressValue();
        if (status == DownloadTask::Running) rate += task->rate();
    }
    return rate > 0 ? tr("%1 left").arg(DownloadTask::formatEta(int(remaining / rate))) : QString();
}

double DownloadQueue::today() const {
    double done = m_list.finishedToday();
    const double all = done + taskCount();
    for (const auto &task : m_tasks)
        if (!task->leaving) done += task->progressValue() / 100.0;
    return all > 0 ? done / all : -1;
}

void DownloadQueue::measureSpace() {
    QtConcurrent::run([folder = Settings::instance().downloadDir()] { return QStorageInfo(folder).bytesAvailable(); })
        .then(this, [this](qint64 bytes) { if (std::exchange(m_freeSpace, bytes) != bytes) emit overviewChanged(); });
}

void DownloadQueue::emitRowChanged(int row) {
    if (row < 0) return;
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, row]() {
            if (row < m_tasks.size()) { auto i = index(row); emit dataChanged(i, i); }
        }, Qt::QueuedConnection);
    } else if (row < m_tasks.size()) {
        auto i = index(row);
        emit dataChanged(i, i);
    }
}

int DownloadQueue::rowOf(const QSharedPointer<DownloadTask> &task) const {
    QMutexLocker locker(&m_mutex);
    return m_tasks.indexOf(task);
}

QString DownloadQueue::nameForLink(const QUrl &url) {
    static const QStringList generic = {"index", "master", "playlist", "prog_index", "chunklist", "manifest", "video", "stream"};
    const QString base = QFileInfo(url.path()).completeBaseName();
    if (!base.isEmpty() && !generic.contains(base, Qt::CaseInsensitive)) return base;
    return url.host() + QLatin1Char(' ') + QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HHmm"));
}

bool DownloadQueue::downloadLink(const QString &name, const QString &pasted, int maxHeight) {
    const QString link = pasted.trimmed();
    if (!DownloadTask::checkDependencies()) {
        MainWindow::instance().reportError(
            tr("N_m3u8DL-RE.exe and ffmpeg.exe must sit next to %1.exe.").arg(QStringLiteral(APP_NAME)), tr("Download"));
        return false;
    }

    QString showLink;
    int episodeIndex = -1;
    if (Provider *provider = ProviderList::forUrl(QUrl::fromUserInput(link), showLink, episodeIndex)) {
        const QString displayName = name.trimmed();
        const CancelToken cancel = m_resolveCancel;
        m_resolvePool.start([this, provider, showLink, episodeIndex, displayName, cancel, maxHeight, link, pasted]() {
            const auto failed = [this, pasted] {
                QMetaObject::invokeMethod(this, [this, pasted]() { emit linkAnswered(pasted, false); }, Qt::QueuedConnection);
            };
            ShowData show(displayName, showLink, {}, provider);
            try {
                Client client(cancel);
                provider->loadShow(&client, show);
                if (show.title.trimmed().isEmpty()) show.title = nameForLink(QUrl::fromUserInput(link));
            } catch (const std::exception &error) {
                if (!cancel.isCancelled())
                    MainWindow::instance().reportError(QString::fromUtf8(error.what()), tr("Download"));
                failed();
                return;
            }
            if (cancel.isCancelled()) return failed();

            const auto playlist = show.playlist();
            if (!playlist || playlist->isEmpty()) {
                MainWindow::instance().reportError(tr("Nothing to download at that address."), tr("Download"));
                return failed();
            }
            const int named = episodeIndex >= 0 ? episodeIndex : playlist->currentIndex();
            const int first = named >= 0 ? named : 0;
            const int last  = named >= 0 ? named : playlist->count() - 1;
            if (!playlist->isValidIndex(first)) {
                MainWindow::instance().reportError(tr("That episode does not exist."), tr("Download"));
                return failed();
            }
            QMetaObject::invokeMethod(this, [this, show = std::move(show), first, last, maxHeight, pasted]() {
                emit linkAnswered(pasted, downloadShow(show, first, last, maxHeight) > 0);
            }, Qt::QueuedConnection);
        });
        return true;
    }

    // anything but a web address would reach the tool as one of its options or protocols
    if (const QString scheme = QUrl(link).scheme(); scheme != QLatin1String("http") && scheme != QLatin1String("https")) {
        logWarn() << "Downloads" << "refused a pasted link that is not http(s):" << scheme;
        MainWindow::instance().reportWarning(tr("Invalid web address."), tr("Download"));
        return false;
    }
    const QString dir = Settings::instance().downloadDir();
    const QString generated = name.trimmed().isEmpty() ? cleanFolderName(nameForLink(QUrl::fromUserInput(link))) : QString();
    // the container is added when the file is known
    static const QRegularExpression container(QStringLiteral("\\.(mp4|mkv)$"), QRegularExpression::CaseInsensitiveOption);
    QString cleanedName = generated.isEmpty() ? cleanFolderName(name.trimmed().remove(container)) : generated;
    const auto taken = [&](const QString &file) {
        const QString base = QDir::cleanPath(dir + "/" + file);
        return alreadyDownloaded(base) || m_ongoingPaths.contains(ongoingKey(base));
    };
    const int height = maxHeight < 0 ? Settings::instance().maxHeight() : maxHeight;
    const DownloadTask wanted(cleanedName, dir, link, cleanedName);
    if (takeBack(wanted.basePath(), height, [&](const DownloadTask &task) {
            // a made-up name can change by the minute
            return task.origin.showLink.isEmpty() && task.link == link && (!generated.isEmpty() || task.basePath() == wanted.basePath());
        })) {
        emit queued(1, 0, {link}, {});
        emit linkAnswered(pasted, true);
        return true;
    }
    // an episode's link is rewritten by its worker, a pasted one's never
    const bool queuedAlready = std::any_of(m_tasks.cbegin(), m_tasks.cend(), [&](const QSharedPointer<DownloadTask> &task) {
        return !task->leaving && task->origin.showLink.isEmpty() && task->link == link;
    });
    if (queuedAlready) {
        logWarn() << "Downloads" << "Already downloading" << link;
        emit queued(0, 1, {}, {link});
        return false;
    }
    for (int n = 2; !generated.isEmpty() && taken(cleanedName); ++n)
        cleanedName = QStringLiteral("%1 (%2)").arg(generated).arg(n);
    auto task = QSharedPointer<DownloadTask>::create(cleanedName, dir, link, cleanedName);
    task->maxHeight = height;
    if (alreadyDownloaded(task->basePath()) || m_ongoingPaths.contains(ongoingKey(task->basePath()))) {
        logWarn() << "Downloads" << "Already exists or downloading" << task->path();
        emit queued(0, 1, {}, {link});
        return false;
    }
    beginInsertRows(QModelIndex(), m_tasks.size(), m_tasks.size());
    {
        QMutexLocker locker(&m_mutex);
        m_ongoingPaths.insert(ongoingKey(task->basePath()));
        m_tasks.push_back(task);
        m_taskQueue.append(task);
    }
    endInsertRows();
    saveQueue();
    startTasks();
    emit queued(1, 0, {link}, {});
    emit linkAnswered(pasted, true);
    return true;
}

int DownloadQueue::downloadShow(const ShowData &show, int startIndex, int endIndex, int maxHeight) {
    const auto playlist = show.playlist();
    if (!playlist || !playlist->isValidIndex(startIndex)) return 0;
    if (endIndex < startIndex) std::swap(startIndex, endIndex);
    QList<int> rows;
    for (int i = startIndex; i <= qMin(endIndex, playlist->count() - 1); ++i) rows << i;
    return downloadShow(show, rows, maxHeight);
}

int DownloadQueue::downloadShow(const ShowData &show, const QList<int> &rows, int maxHeight) {
    if (!DownloadTask::checkDependencies()) {
        MainWindow::instance().reportError(
            tr("N_m3u8DL-RE.exe and ffmpeg.exe must sit next to %1.exe.").arg(QStringLiteral(APP_NAME)), tr("Download"));
        return 0;
    }

    auto playlist = show.playlist();
    if (!playlist || rows.isEmpty()) return 0;

    const QString workDir = showFolder(show.title);
    logInfo() << "Downloads" << show.title << rows.size() << "from" << rows.first() << "to" << rows.last();

    QStringList added, skipped;
    for (int i : rows) {
        if (!playlist->isValidIndex(i)) continue;
        auto task = QSharedPointer<DownloadTask>::create(playlist->at(i), show.provider, workDir);
        task->maxHeight = maxHeight < 0 ? Settings::instance().maxHeight() : maxHeight;
        task->origin.showLink = show.link;
        task->origin.showName = show.title;
        task->origin.cover = show.coverUrl;
        task->origin.still = playlist->at(i)->thumbnail;
        if (takeBack(task->basePath(), task->maxHeight, [&](const DownloadTask &other) {
                const DownloadTask::Origin &from = other.origin;
                return from.showLink == show.link
                       && (from.newLink.isEmpty() ? from.episodeLink : from.newLink) == task->origin.episodeLink;
            })) {
            added << task->basePath();
            continue;
        }
        if (hasTask(show.link, task->origin.episodeLink, task->basePath()) || !fileOf(show.title, show.link, *playlist->at(i)).isEmpty()) {
            logInfo() << "Downloads" << "Already exists or downloading" << task->path();
            skipped << task->basePath();
            continue;
        }
        beginInsertRows(QModelIndex(), m_tasks.size(), m_tasks.size());
        {
            QMutexLocker locker(&m_mutex);
            m_ongoingPaths.insert(ongoingKey(task->basePath()));
            m_tasks.push_back(task);
            m_taskQueue.append(task);
        }
        endInsertRows();
        added << task->basePath();
    }
    saveQueue();
    startTasks();
    emit queued(int(added.size()), int(skipped.size()), added, skipped);
    return int(added.size());
}

static bool movePart(const DownloadTask &task) {
    QString why;
    if (Platform::replaceFile(task.partPath(), task.path(), &why)) return true;
    logWarn() << "Downloads" << "Could not move" << task.partPath() << "to" << task.path() << why;
    return false;
}

static QString notSaved(const DownloadTask &task) {
    return DownloadQueue::tr("Could not save %1. Close what is using it.")
        .arg(QFileInfo(task.path()).fileName());
}


// the worker gives its slot back, then the task is settled on the GUI thread
void DownloadQueue::leaveSlot(std::function<void()> settle) {
    { QMutexLocker locker(&m_mutex); m_currentConcurrentDownloads--; }
    QMetaObject::invokeMethod(this, [this, settle = std::move(settle)]() {
        settle();
        startTasks();
    }, Qt::QueuedConnection);
}

void DownloadQueue::runTask(QSharedPointer<DownloadTask> task) {
    if (!DownloadTask::checkDependencies()) {
        leaveSlot([this, task]() {
            if (task->isCancelled()) {
                removeTask(task, true);
            } else {
                task->setStatus(DownloadTask::Failed);
                task->setProgressText(tr("N_m3u8DL-RE.exe and ffmpeg.exe must sit next to %1.exe.")
                                          .arg(QStringLiteral(APP_NAME)));
                emitRowChanged(rowOf(task));
            }
        });
        return;
    }

    // its video is whole and only placing it failed, so placing it is all a retry does
    if (task->keepPart) {
        task->restoreSubtitles();
        DownloadTask::Unplaced unplaced;
        const bool placed = task->place(&unplaced);
        task->placed = placed;
        leaveSlot([this, task, placed, unplaced]() {
            if (placed) {
                recordFinished(*task);
                removeTask(task, true);
            } else if (task->isCancelled()) {
                removeTask(task, true);
            } else {
                task->keepPart = unplaced.whole();
                keepUnplaced(task, unplaced, true);
            }
        });
        return;
    }

    // a resumed episode resolves again, as its link may have expired
    if (task->link.isEmpty() || task->canResolve()) {
        if (task->extractLink().isEmpty() || task->isCancelled()) {
            leaveSlot([this, task]() {
                if (task->isCancelled()) {
                    removeTask(task, true);
                } else if (task->isPaused()) {
                    showPaused(task);
                } else {
                    QString why = task->extractError.trimmed();
                    while (why.endsWith(QLatin1Char('.'))) why.chop(1);
                    failTask(task, why.isEmpty() ? tr("Could not find a source.") : tr("Could not find a source: %1.").arg(why), true);
                }
            });
            return;
        }
    }
    bool ready = true;
    if (!task->isPaused()) {
        task->refreshLink();
        ready = task->makePlaylists();
    }
    if (!ready || task->isPaused() || task->isCancelled()) {
        leaveSlot([this, task, ready]() {
            if (task->isCancelled()) {
                removeTask(task, true);
            } else if (!ready && !task->isPaused()) {
                failTask(task, task->extractError, true);
            } else {
                const bool undone = !task->isPaused();
                showPaused(task);
                if (undone) resume(task);
            }
        });
        return;
    }

    task->prepareSubtitles();
    emitRowChanged(rowOf(task));
    task->prepareParts();
    if (const qint64 missing = DownloadTask::shortOfRoom(task->folder, qMax(leastRoom, task->roomNeeded())); missing > 0) {
        leaveSlot([this, task, missing]() {
            if (task->isCancelled()) removeTask(task, true);
            else stopForRoom(task, missing);
        });
        return;
    }

    auto *process = new QProcess(nullptr);
    process->setProgram(DownloadTask::toolPath());
    process->setArguments(task->toolArguments());
    process->setProcessChannelMode(QProcess::MergedChannels);
    process->start();
    // the tool merges with an ffmpeg of its own, which killing the tool alone leaves running
    std::shared_ptr<void> job = Platform::processJob(process->processId());

    QByteArray output;
    bool frozen = false;
    int reached = 0;
    QString text = tr("Starting…");
    const auto show = [&] {
        task->setProgressText(frozen ? tr("Waiting while the video loads…") : text);
        emitRowChanged(rowOf(task));
    };

    while (!task->isCancelled() && !task->isPaused()) {
        if (m_held != frozen && Platform::freezeProcess(process->processId(), !frozen)) {
            frozen = !frozen;
            task->setSpeed({});
            show();
        }
        const bool read = process->waitForReadyRead(1000);
        if (process->bytesAvailable() > 0) {
            output += process->readAll();
            if (output.size() > (4 << 20)) output.remove(0, output.size() - (2 << 20));
            // a read can start and end inside the tool's bars, so they are read back from its last few draws
            const DownloadTask::Progress progress = DownloadTask::parseProgress(output.right(8 << 10), task->piecesAtOnce());
            if (progress.percent >= 0) {
                task->setProgressValue(progress.percent);
                reached = progress.percent;
                if (!frozen && !progress.speed.isEmpty()) task->setSpeed(progress.speed);
                text = progress.done.isEmpty() ? tr("Downloading…")
                     : progress.total.isEmpty() ? progress.done : tr("%1 of %2").arg(progress.done, progress.total);
                show();
            }
        }
        if (!read && process->state() != QProcess::Running)
            break;
    }

    bool cancelled    = task->isCancelled();
    const bool paused = task->isPaused();
    if (cancelled || paused) process->kill();
    process->waitForFinished(-1);
    job.reset();
    task->setSpeed({});
    output += process->readAll();

    const bool startFailed = process->error() == QProcess::FailedToStart;
    const int exitCode = process->exitCode();
    const bool ran = !cancelled && !paused && !startFailed;
    // N_m3u8DL-RE exits 0 when parts failed, and leaves no video
    const DownloadTask::ToolReport report = ran ? DownloadTask::readToolOutput(output, HlsProxy::hostOf(task->link))
                                                : DownloadTask::ToolReport{};
    bool succeeded = ran && exitCode == 0 && !report.failed;
    QString reason = report.reason;

    bool noVideo = false;
    DownloadTask::Unplaced unplaced;
    if (succeeded) {
        if (task->place(&unplaced)) {
            QDir(task->tmpDir()).removeRecursively();
        } else {
            succeeded = false;
            task->keepPart = unplaced.whole();
            // a cancel during the final mux
            cancelled = task->isCancelled();
            noVideo = !unplaced.whole() && task->toolFiles().video.isEmpty();
            if (!unplaced.why.isEmpty()) reason = unplaced.why;
            else if (reason.isEmpty()) reason = tr("The download tool finished without a video.");
        }
    }
    task->placed = succeeded;
    if (succeeded) task->discardSubtitles();
    if (ran && !succeeded && !cancelled && !unplaced.held && !unplaced.missing)
        unplaced.missing = DownloadTask::shortOfRoom(task->folder, leastRoom);
    const bool full = unplaced.missing > 0;
    // every variant taller than the cap leaves the drop with nothing, or only the audio
    const bool uncap = ran && !succeeded && !cancelled && !full && task->maxHeight > 0 && !task->uncapped
                       && (noVideo || output.contains("No stream found to download"));
    if (uncap) task->uncapped = true;

    QString detail = report.detail;
    if (uncap) {
        logInfo() << "Downloads" << task->displayName << "has no video within" << task->maxHeight << "lines, so a taller one";
    } else if (ran && !succeeded && !cancelled && !unplaced.held) {
        if (reason.isEmpty() && exitCode != 0) reason = tr("The download tool stopped (exit code %1).").arg(exitCode);
        if (detail.isEmpty()) {
            QStringList lines = QString::fromUtf8(output).split(QRegularExpression(QStringLiteral("[\r\n]+")), Qt::SkipEmptyParts);
            // a tool crash ends in a stack trace that means nothing to the user
            lines.removeIf([](const QString &line) { return line.startsWith(QLatin1String("   at ")) || line.startsWith(QLatin1String("--- End of stack")); });
            detail = lines.mid(qMax<qsizetype>(0, lines.size() - 12)).join(QLatin1Char('\n'));
        }
        logWarn() << "Downloads" << task->displayName << "failed:" << reason;
        if (!detail.isEmpty()) logInfo() << "Downloads" << "the tool said:" << QString(detail).replace(QLatin1Char('\n'), QStringLiteral(" | "));
    } else if (startFailed) {
        reason = tr("Could not start the download tool.");
        logWarn() << "Downloads" << task->displayName << "could not start" << process->program() << process->errorString();
    }

    {
        QMutexLocker locker(&m_mutex);
        m_currentConcurrentDownloads--;
        delete process;
    }

    QMetaObject::invokeMethod(this, [this, task, succeeded, cancelled, paused, ran, uncap, full, unplaced, reason, detail, reached]() {
        if (reached > task->furthest) {
            task->furthest = reached;
            task->autoRetries = 0;
        }
        // a cancel or its Undo can land after the flags above were read
        if (cancelled || (!succeeded && task->isCancelled())) {
            removeTask(task, true);
        } else if (paused) {
            const bool undone = !task->isPaused();
            showPaused(task);
            if (undone) resume(task);
        } else if (unplaced.held) {
            keepUnplaced(task, unplaced, true);
        } else if (succeeded) {
            recordFinished(*task);
            removeTask(task, true);
        } else if (uncap) {
            task->setStatus(DownloadTask::Failed);
            resume(task);
        } else if (full) {
            keepUnplaced(task, unplaced, ran);
        } else {
            task->setDetail(detail);
            failTask(task, reason.isEmpty() ? tr("The download stopped.") : reason, ran);
            // a whole video waiting for its move outlives a crash only in the saved queue
            if (task->keepPart) saveQueue();
        }
        startTasks();
    }, Qt::QueuedConnection);
}

void DownloadQueue::showPaused(const QSharedPointer<DownloadTask> &task) {
    task->setPaused(false);
    task->setStatus(DownloadTask::Paused);
    task->setProgressText(tr("Paused"));
    emitRowChanged(rowOf(task));
}

// every other one would run into the full disk as well, so all of them wait
void DownloadQueue::stopForRoom(const QSharedPointer<DownloadTask> &task, qint64 missing) {
    pauseAll();
    showPaused(task);
    const QString size = QLocale().formattedDataSize(qMax<qint64>(missing, 1 << 20), 1, QLocale::DataSizeTraditionalFormat);
    task->setProgressText(tr("Not enough disk space: %1 more is needed.").arg(size));
    emitRowChanged(rowOf(task));
    if (std::exchange(m_full, true)) return;
    MainWindow::instance().reportWarning(tr("Not enough disk space: %1 more is needed. All downloads are paused.").arg(size),
                                         tr("Downloads"));
}

void DownloadQueue::keepUnplaced(const QSharedPointer<DownloadTask> &task, const DownloadTask::Unplaced &unplaced, bool retry) {
    if (unplaced.held) {
        // its Undo may have come while the worker was still ending
        const bool undone = !task->isPaused();
        showPaused(task);
        saveQueue();
        if (undone) resume(task);
        return;
    }
    if (unplaced.missing > 0) stopForRoom(task, unplaced.missing);
    else if (task->isPaused()) showPaused(task);
    else failTask(task, unplaced.why.isEmpty() ? tr("The download tool finished without a video.") : unplaced.why, retry);
    // a whole video waiting outlives a crash only in the saved queue
    if (task->keepPart) saveQueue();
}

// a pause or Retry in the meantime takes over from the timer
void DownloadQueue::failTask(const QSharedPointer<DownloadTask> &task, const QString &why, bool retry) {
    task->setStatus(DownloadTask::Failed);
    if (retry && task->autoRetries < DownloadTask::kAutoRetries) {
        const int attempt = ++task->autoRetries;
        const int seconds = 10 * attempt;
        task->retryPending = true;
        task->setProgressText(tr("%1 Trying again in %2 s.").arg(why).arg(seconds));
        QTimer::singleShot(seconds * 1000 / retrySpeedUp, this, [this, task, attempt]() {
            if (task->retryPending && task->status() == DownloadTask::Failed && task->autoRetries == attempt)
                resume(task);
        });
    } else {
        task->setProgressText(why);
    }
    emitRowChanged(rowOf(task));
}

void DownloadQueue::recordFinished(const DownloadTask &task) {
    insertFinished(task);
    const QString path = QDir::cleanPath(task.path());
    m_sizes.insert(path, QFileInfo(path).size());
    m_keptByShow.remove(task.origin.showLink);
    m_listings.remove(QDir::cleanPath(task.folder).toLower());
    emit finishedChanged();
    emit downloadFinished(path, task.displayName);
}

void DownloadQueue::insertFinished(const DownloadTask &task) {
    const QString path = QDir::cleanPath(task.path());
    const DownloadTask::Origin &origin = task.origin;
    // a queue restored since the move knows it only by the show's site
    const QString site = siteOf && !origin.showLink.isEmpty() ? siteOf(origin.showLink) : QString();
    const bool moved = origin.moved || (!site.isEmpty() && site != origin.provider);
    QSqlQuery query(database());
    query.prepare(QStringLiteral(
        "INSERT OR REPLACE INTO finished_downloads (path, title, finished_at, show_link, provider, show_title, "
        "cover, still, episode_link, episode_index, episode_number, season, extra) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)"));
    query.addBindValue(path);
    query.addBindValue(task.displayName);
    query.addBindValue(QDateTime::currentSecsSinceEpoch());
    query.addBindValue(origin.showLink);
    query.addBindValue(moved && !site.isEmpty() ? site : origin.provider);
    query.addBindValue(origin.showName);
    query.addBindValue(origin.cover);
    query.addBindValue(origin.still.isEmpty() ? QString("") : origin.still);
    query.addBindValue(!moved ? origin.episodeLink : origin.newLink.isEmpty() ? QString("") : origin.newLink);
    query.addBindValue(origin.episodeIndex);
    query.addBindValue(double(origin.episodeNumber));
    query.addBindValue(origin.episodeSeason);
    query.addBindValue(origin.extra ? 1 : 0);
    if (!query.exec()) logWarn() << "Downloads" << "Could not record a finished download:" << query.lastError().text();
}

void DownloadQueue::pruneMissing() {
    if (m_pruneWatcher.isRunning()) {
        m_pruneAgain = true;
        return;
    }
    QStringList paths;
    QSqlQuery query(database());
    if (query.exec(QStringLiteral("SELECT path FROM finished_downloads")))
        while (query.next()) paths.append(query.value(0).toString());
    if (paths.isEmpty()) {
        emit pruned(0);
        return;
    }
    m_pruneWatcher.setFuture(QtConcurrent::run([paths] {
        Pruned pruned;
        for (const QString &path : paths) {
            if (const QFileInfo file(path); file.exists()) {
                pruned.sizes.insert(path, file.size());
                continue;
            }
            pruned.sizes.insert(path, -1);
            if (const QString other = otherContainer(path); !other.isEmpty() && QFileInfo::exists(other)) {
                pruned.gone.append({path, other});
                pruned.sizes.insert(other, QFileInfo(other).size());
            } else if (folderAnswers(path)) {
                pruned.gone.append({path, {}});
            }
        }
        return pruned;
    }));
}

void DownloadQueue::applyPruned(const Pruned &result) {
    m_prunedAtMs = QDateTime::currentMSecsSinceEpoch();
    m_sizes = result.sizes;
    const QList<Gone> &gone = result.gone;
    int removed = 0;
    if (!gone.isEmpty()) {
        QSqlDatabase &db = database();
        db.transaction();
        QSqlQuery drop(db), repoint(db);
        drop.prepare(QStringLiteral("DELETE FROM finished_downloads WHERE path = ?"));
        repoint.prepare(QStringLiteral("UPDATE OR REPLACE finished_downloads SET path = ? WHERE path = ?"));
        for (const Gone &entry : gone) {
            QSqlQuery &statement = entry.variant.isEmpty() ? drop : repoint;
            if (!entry.variant.isEmpty()) statement.addBindValue(entry.variant);
            statement.addBindValue(entry.path);
            if (statement.exec() && entry.variant.isEmpty()) ++removed;
        }
        if (!db.commit()) db.rollback();
        logInfo() << "Downloads" << QStringLiteral("forgot %1 finished downloads whose files are gone, kept %2 moved to the other container")
                                        .arg(removed).arg(gone.size() - removed);
        m_keptByShow.clear();
        m_listings.clear();
        emit finishedChanged();
    }
    emit pruned(removed);
}

void DownloadQueue::deleteDownloads(const QString &folder, const QString &path) {
    const QString dir = QDir::cleanPath(path.isEmpty() ? folder : QFileInfo(path).absolutePath());
    const auto isDir = [&dir](const QString &other) { return QDir::cleanPath(other).compare(dir, Qt::CaseInsensitive) == 0; };
    const bool root = isDir(Settings::instance().downloadDir());
    QStringList paths;
    if (!path.isEmpty()) {
        paths << path;
    } else {
        QList<QSharedPointer<DownloadTask>> going;
        {
            QMutexLocker locker(&m_mutex);
            for (const auto &task : std::as_const(m_tasks))
                if (isDir(task->folder)) going << task;
        }
        for (const auto &task : std::as_const(going)) {
            if (task->status() == DownloadTask::Running && !root) m_dropFolders.insert(dir);
            removeTask(task);
        }
        QSqlQuery query(database());
        if (query.exec(QStringLiteral("SELECT path FROM finished_downloads")))
            while (query.next())
                if (const QString file = query.value(0).toString(); isDir(QFileInfo(file).absolutePath()))
                    paths << file;
    }

    paths.removeIf([this](const QString &file) { return isTrashing(file); });
    for (const QString &file : std::as_const(paths)) m_trashing.insert(QFileInfo(file).path().toLower(), file.toLower());

    // each file takes a moment, and a dead share far longer
    m_deletions.add(QtConcurrent::run([this, paths, dir, root] {
        Deleted done{dir, paths, {}, {}};
        for (const QString &file : paths) {
            if (QFile::moveToTrash(file)) done.moved << file;
            if (!QFileInfo::exists(file)) done.gone << file;
        }
        if (!root) QDir().rmdir(dir);
        QMutexLocker locker(&m_mutex);
        m_deleted << done;
        QMetaObject::invokeMethod(this, [this] { forgetDeleted(); startTasks(); }, Qt::QueuedConnection);
    }));
}

void DownloadQueue::forgetDeleted() {
    QList<Deleted> all;
    {
        QMutexLocker locker(&m_mutex);
        all.swap(m_deleted);
    }
    for (const Deleted &done : std::as_const(all)) {
        QSqlDatabase &db = database();
        const bool atomic = db.transaction();
        QSqlQuery drop(db);
        drop.prepare(QStringLiteral("DELETE FROM finished_downloads WHERE path = ?"));
        for (const QString &file : done.gone) {
            drop.addBindValue(file);
            drop.exec();
            m_sizes.remove(file);
        }
        if (atomic && !db.commit()) db.rollback();
        for (const QString &file : done.asked) m_trashing.remove(QFileInfo(file).path().toLower(), file.toLower());
        if (done.gone.size() < done.asked.size())
            MainWindow::instance().reportWarning(tr("Could not move %1 of %2 files to the Recycle Bin. Close what is using "
                                                    "them and try again.").arg(done.asked.size() - done.gone.size()).arg(done.asked.size()),
                                                 tr("Downloads"));
        logInfo() << "Downloads" << "moved" << done.moved.size() << "files to the Recycle Bin from" << done.dir;
        m_keptByShow.clear();
        m_listings.clear();
        emit trashed(done.moved);
        emit finishedChanged();
    }
}

void DownloadQueue::showInFolder(const QString &path) {
    if (Platform::quiet()) return;
    // Explorer wants /select,path as one quoted argument
    QProcess explorer;
    explorer.setProgram(QStringLiteral("explorer.exe"));
    explorer.setNativeArguments(QStringLiteral("/select,\"%1\"").arg(QDir::toNativeSeparators(path)));
    explorer.startDetached();
}

void DownloadQueue::openFolder(const QString &folder) {
    // # in a name is a fragment in a typed URL
    QDesktopServices::openUrl(QUrl::fromLocalFile(folder));
}

void DownloadQueue::removeTask(const QSharedPointer<DownloadTask> &task, bool force) {
    int idx;
    bool workerOwnsIt;
    {
        QMutexLocker locker(&m_mutex);
        idx = m_tasks.indexOf(task);
        if (idx == -1) return;
        m_taskQueue.removeOne(task);
        workerOwnsIt = !force && task->status() == DownloadTask::Running;
        if (workerOwnsIt) {
            logInfo() << "Downloads" << "Cancelling" << task->displayName;
            task->cancel();
            task->setProgressText(tr("Cancelling…"));
        }
    }
    if (workerOwnsIt) { emitRowChanged(idx); return; }

    dropParts(*task);
    m_listings.remove(QDir::cleanPath(task->folder).toLower());
    if (const QString folder = QDir::cleanPath(task->folder); m_dropFolders.contains(folder)) {
        QMutexLocker locker(&m_mutex);
        if (std::none_of(m_tasks.cbegin(), m_tasks.cend(), [&](const QSharedPointer<DownloadTask> &other) {
                return other != task && QDir::cleanPath(other->folder) == folder;
            })) {
            QDir().rmdir(folder);
            m_dropFolders.remove(folder);
        }
    }

    beginRemoveRows(QModelIndex(), idx, idx);
    {
        QMutexLocker locker(&m_mutex);
        m_ongoingPaths.remove(ongoingKey(task->basePath()));
        m_tasks.removeAt(idx);
    }
    endRemoveRows();
    forgetSaved(task->basePath());
}

void DownloadQueue::cancelTask(int index) {
    QSharedPointer<DownloadTask> task;
    { QMutexLocker locker(&m_mutex); if (index >= 0 && index < m_tasks.size()) task = m_tasks[index]; }
    if (task) removeTask(task);
}

// by base path, since the extension turns .mkv once subtitles are found
int DownloadQueue::rowOfBase(const QString &base) const {
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < m_tasks.size(); ++i)
        if (m_tasks[i]->basePath() == base) return i;
    return -1;
}

QList<QSharedPointer<DownloadTask>> DownloadQueue::tasksIn(const QString &folder) const {
    QMutexLocker locker(&m_mutex);
    QList<QSharedPointer<DownloadTask>> in;
    for (const auto &task : m_tasks)
        if (!task->leaving && (folder.isEmpty() || QDir::cleanPath(task->folder).compare(QDir::cleanPath(folder), Qt::CaseInsensitive) == 0))
            in << task;
    return in;
}

QVariantList DownloadQueue::holdCancel(int index, const QString &folder) {
    QList<QSharedPointer<DownloadTask>> tasks;
    if (index < 0) {
        tasks = tasksIn(folder);
    } else {
        QMutexLocker locker(&m_mutex);
        if (index < m_tasks.size()) tasks = {m_tasks[index]};
    }
    QVariantList held;
    for (const auto &task : std::as_const(tasks)) {
        const bool active = task->status() == DownloadTask::Queued || task->status() == DownloadTask::Running
                            || task->retryPending;
        held.append(QVariantMap{{"base", task->basePath()}, {"active", active}});
        if (active) pauseTask(rowOf(task));
        task->leaving = true;
    }
    m_list.rebuild();
    emit overviewChanged();
    return held;
}

// re-asking a cancelled one before its Undo ends resumes it; another in its place ends it
bool DownloadQueue::takeBack(const QString &base, int maxHeight, const std::function<bool(const DownloadTask &)> &is) {
    const auto found = std::ranges::find_if(m_tasks, [&](const auto &task) {
        return task->leaving && (is(*task) || ongoingKey(task->basePath()) == ongoingKey(base));
    });
    if (found == m_tasks.cend()) return false;
    const auto task = *found;
    if (task->isCancelled() || task->maxHeight != maxHeight || !is(*task)) {
        removeTask(task);
        return false;
    }
    task->leaving = false;
    task->autoRetries = 0;
    resume(task);
    m_list.rebuild();
    emit overviewChanged();
    return true;
}

void DownloadQueue::settleCancel(const QVariantList &held) {
    for (const QVariant &entry : held) {
        const int row = rowOfBase(entry.toMap().value("base").toString());
        if (const auto *task = taskAt(row); task && task->leaving) cancelTask(row);
    }
}

void DownloadQueue::undoCancel(const QVariantList &held) {
    for (const QVariant &entry : held) {
        const int row = rowOfBase(entry.toMap().value("base").toString());
        auto *task = taskAt(row);
        if (!task || task->isCancelled() || !task->leaving.exchange(false)) continue;
        if (entry.toMap().value("active").toBool()) resumeTask(row);
    }
    m_list.rebuild();
    emit overviewChanged();
}

void DownloadQueue::pauseTask(int index) {
    QSharedPointer<DownloadTask> task;
    bool wasQueued = false;
    {
        QMutexLocker locker(&m_mutex);
        if (index < 0 || index >= m_tasks.size()) return;
        task = m_tasks[index];
        if (task->status() == DownloadTask::Queued) {
            m_taskQueue.removeOne(task);
            wasQueued = true;
        }
    }
    if (wasQueued || task->retryPending) {
        task->retryPending = false;
        task->setStatus(DownloadTask::Paused);
        task->setProgressText(tr("Paused"));
        emitRowChanged(index);
    } else if (task->status() == DownloadTask::Running && !task->isPaused()) {
        task->setPaused(true);
        task->textBeforePause = task->progressText();
        task->setProgressText(tr("Pausing…"));
        emitRowChanged(index);
    }
}

void DownloadQueue::resumeTask(int index) {
    QSharedPointer<DownloadTask> task;
    {
        QMutexLocker locker(&m_mutex);
        if (index < 0 || index >= m_tasks.size()) return;
        task = m_tasks[index];
    }
    task->autoRetries = 0;
    resume(task);
}

void DownloadQueue::resume(const QSharedPointer<DownloadTask> &task) {
    // one still pausing (a resolve takes a while) just keeps going
    if (task->status() == DownloadTask::Running) {
        if (task->isPaused()) {
            task->setPaused(false);
            if (task->progressText() == tr("Pausing…")) task->setProgressText(task->textBeforePause);
            emitRowChanged(rowOf(task));
        }
        return;
    }
    {
        QMutexLocker locker(&m_mutex);
        if (!m_tasks.contains(task)) return;
        if (task->status() != DownloadTask::Paused && task->status() != DownloadTask::Failed) return;
        task->retryPending = false;
        task->setPaused(false);
    }
    // the video is whole and only its move failed, so moving it is all a retry does
    if (task->keepPart && QFile::exists(task->partPath())) {
        if (movePart(*task)) {
            recordFinished(*task);
            removeTask(task, true);
        } else {
            failTask(task, notSaved(*task), true);
        }
        return;
    }
    // one kept whole in the tool's folder is placed by runTask
    const bool keptInOut = task->keepPart && !task->toolFiles().video.isEmpty();
    {
        QMutexLocker locker(&m_mutex);
        task->keepPart = keptInOut;
        task->setStatus(DownloadTask::Queued);
        if (!m_taskQueue.contains(task)) m_taskQueue.append(task);
    }
    task->setProgressText(tr("Queued"));
    emitRowChanged(rowOf(task));
    startTasks();
}

void DownloadQueue::pauseAll(const QString &folder) {
    for (const auto &task : tasksIn(folder)) pauseTask(rowOf(task));
}

void DownloadQueue::resumeAll(const QString &folder) {
    // by task, not row, since a retry that only moves a whole video drops its row
    for (const auto &task : tasksIn(folder)) {
        task->autoRetries = 0;
        resume(task);
    }
}

void DownloadQueue::retryFailed() {
    QList<QSharedPointer<DownloadTask>> tasks;
    { QMutexLocker locker(&m_mutex); tasks = m_tasks; }
    for (const auto &task : std::as_const(tasks)) {
        if (task->leaving || task->status() != DownloadTask::Failed) continue;
        task->autoRetries = 0;
        resume(task);
    }
}

void DownloadQueue::startNow(int index) {
    {
        QMutexLocker locker(&m_mutex);
        const auto task = m_tasks.value(index);
        if (!task || !m_taskQueue.removeOne(task)) return;
        m_taskQueue.prepend(task);
    }
    startTasks(true);
}

void DownloadQueue::startTasks(bool oneMore) {
    QList<int> startedRows;
    {
        QMutexLocker locker(&m_mutex);
        const int most = qMax(m_maxDownloads, m_currentConcurrentDownloads + int(oneMore));
        const int together = qMin(most, m_currentConcurrentDownloads + int(m_taskQueue.size()));
        m_threadPool.setMaxThreadCount(most);
        while (m_currentConcurrentDownloads < most) {
            // one whose folder is being emptied would lose its new file
            const auto next = std::ranges::find_if(m_taskQueue, [this](const auto &task) {
                return !m_trashing.contains(QDir::cleanPath(task->folder).toLower());
            });
            if (next == m_taskQueue.end()) break;
            const auto task = *next;
            m_taskQueue.erase(next);
            m_currentConcurrentDownloads++;
            task->together = together;
            task->maxSpeed = Settings::instance().get(Config::MaxSpeed);
            if (Settings::instance().get(Config::DownloadDanmaku)) task->danmaku = DanmakuOptions::current();
            else task->danmaku.reset();
            task->addedSubtitles = task->origin.episodeLink.isEmpty() ? QString()
                : Settings::instance().choice(task->origin.showLink, Choice::episodeSubtitles(task->origin.episodeLink)).toString();
            task->setStatus(DownloadTask::Running);
            task->resetStats();
            task->setProgressText(tr("Starting…"));
            int row = m_tasks.indexOf(task);
            if (row >= 0) startedRows.append(row);
            m_threadPool.start([this, task]() { runTask(task); });
        }
    }
    if (!startedRows.isEmpty()) m_full = false;
    if (!startedRows.isEmpty() && !m_giveWay.isActive()) m_giveWay.start();
    for (int row : startedRows) emitRowChanged(row);
}

int DownloadQueue::maxDownloads() const { return m_maxDownloads; }

void DownloadQueue::setMaxDownloads(int n) {
    n = qBound(1, n, kMaxDownloadsLimit);
    if (m_maxDownloads == n) return;
    m_maxDownloads = n;
    Settings::instance().set(Config::MaxDownloads, n);
    emit maxDownloadsChanged();
    startTasks();
}

DownloadList::DownloadList(DownloadQueue *queue) : m_queue(queue) {
    m_rebuildSoon.setSingleShot(true);
    connect(&m_rebuildSoon, &QTimer::timeout, this, &DownloadList::rebuild);
    connect(queue, &QAbstractItemModel::rowsInserted, &m_rebuildSoon, qOverload<>(&QTimer::start));
    connect(queue, &QAbstractItemModel::rowsRemoved, this,
            [this](const QModelIndex &, int first, int last) { dropTasks(first, last); });
    connect(queue, &DownloadQueue::finishedChanged, this, &DownloadList::rebuild);
    connect(queue, &DownloadQueue::pruned, this, &DownloadList::rebuild);
    connect(queue, &QAbstractItemModel::dataChanged, this, [this](const QModelIndex &from, const QModelIndex &to) {
        for (int row = from.row(); row <= to.row(); ++row) refreshTask(row);
    });
    m_rebuildSoon.start();
}

int DownloadList::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant DownloadList::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const Row &row = m_rows.at(index.row());
    switch (role) {
    case KeyRole:          return row.key;
    case GroupRole:        return row.group;
    case FolderRole:       return row.folder;
    case TitleRole:        return row.title;
    case CoverRole:        return row.cover;
    case PathRole:         return row.path;
    case StatusRole:       return row.status;
    case ProgressRole:     return row.progress;
    case ProgressTextRole: return row.progressText;
    case StatsRole:        return row.stats;
    case SourceRole:       return row.source;
    case DetailRole:       return row.detail;
    case TaskRowRole:      return row.taskRow;
    case CountRole:        return row.count;
    case ActiveRole:       return row.active;
    case RunningRole:      return row.running;
    case FailedRole:       return row.failed;
    case SizeRole:         return row.size;
    case AtRole:           return row.at;
    case OpenRole:         return row.open;
    case HiddenRole:       return row.hidden;
    case ShowLinkRole:     return row.showLink;
    case TotalRole:        return row.total;
    case TotalSizeRole:    return row.totalSize;
    case TasksRole:        return row.tasks;
    case RetryingRole:     return row.retrying;
    case PausedRole:       return row.paused;
    case WatchedRole:      return row.watched;
    case LastRole:         return row.last;
    case SeasonRole:       return row.season;
    default:               return {};
    }
}

QHash<int, QByteArray> DownloadList::roleNames() const {
    return {
        {KeyRole, "key"}, {GroupRole, "isGroup"}, {FolderRole, "folder"}, {TitleRole, "title"}, {CoverRole, "cover"},
        {PathRole, "path"}, {StatusRole, "status"}, {ProgressRole, "progress"}, {ProgressTextRole, "progressText"},
        {StatsRole, "stats"}, {DetailRole, "detail"}, {SourceRole, "source"}, {TaskRowRole, "taskRow"}, {CountRole, "count"},
        {ActiveRole, "active"}, {RunningRole, "running"}, {FailedRole, "failed"}, {SizeRole, "size"}, {AtRole, "at"}, {OpenRole, "open"},
        {HiddenRole, "hidden"}, {ShowLinkRole, "showLink"}, {TotalRole, "total"}, {TotalSizeRole, "totalSize"},
        {TasksRole, "tasks"}, {RetryingRole, "retrying"}, {PausedRole, "paused"}, {WatchedRole, "watched"}, {LastRole, "last"}, {SeasonRole, "season"},
    };
}

DownloadList::Row DownloadList::rowFor(int taskRow, const DownloadTask &task) {
    Row row;
    row.key = QStringLiteral("t:") + task.basePath();
    row.folder = QDir::cleanPath(task.folder);
    row.title = task.videoName;
    row.path = task.basePath();
    row.status = task.status();
    row.progress = task.progressValue();
    row.progressText = task.progressText();
    row.stats = task.stats();
    row.detail = task.detail();
    row.source = task.sourceText();
    row.taskRow = taskRow;
    row.retrying = task.retryPending;
    row.number = task.origin.episodeNumber;
    row.season = task.origin.episodeSeason;
    row.showLink = task.origin.showLink;
    row.cover = task.origin.still.isEmpty() ? task.origin.cover : task.origin.still;
    return row;
}

void DownloadList::aggregate(Row &group) const {
    int progress = 0;
    double remaining = 0, rate = 0;
    group.tasks = group.active = group.running = group.paused = group.failed = group.retrying = 0;
    for (int i = 0; i < m_queue->count(); ++i) {
        const DownloadTask *task = m_queue->taskAt(i);
        if (task->leaving || QDir::cleanPath(task->folder) != group.folder) continue;
        ++group.tasks;
        const int status = task->status();
        if (status == DownloadTask::Failed) ++group.failed;
        if (status == DownloadTask::Paused) ++group.paused;
        group.retrying += task->retryPending;
        if (status != DownloadTask::Queued && status != DownloadTask::Running) continue;
        ++group.active;
        group.running += status == DownloadTask::Running;
        progress += task->progressValue();
        remaining += 100 - task->progressValue();
        if (status == DownloadTask::Running) rate += task->rate();
    }
    group.progress = group.active > 0 ? progress / group.active : 0;
    group.stats = rate > 0 ? tr("%1 left").arg(DownloadTask::formatEta(int(remaining / rate))) : QString();
}

void DownloadList::refreshTask(int row) {
    const DownloadTask *task = m_queue->taskAt(row);
    if (!task) return;
    const QString key = QStringLiteral("t:") + task->basePath(), folder = QDir::cleanPath(task->folder);
    for (int i = 0; i < m_rows.size(); ++i) {
        const bool group = m_rows[i].group && m_rows[i].folder == folder;
        if (!group && m_rows[i].key != key) continue;
        Row next = m_rows[i];
        if (group) aggregate(next);
        else next = rowFor(row, *task);
        next.last = m_rows[i].last;
        next.title = m_rows[i].title;
        if (next == m_rows[i]) continue;
        m_rows[i] = next;
        emit dataChanged(index(i), index(i));
    }
}

void DownloadList::rebuild() {
    m_rebuildSoon.stop();
    struct Group {
        Row head;
        QList<Row> rows;
        int firstTask = INT_MAX;
        qint64 hiddenAt = 0;
        std::optional<bool> open;
    };
    QHash<QString, Group> groups;
    QSqlQuery query(DownloadQueue::database());
    if (query.exec(QStringLiteral("SELECT folder, open, hidden_at FROM download_groups")))
        while (query.next()) {
            Group &group = groups[query.value(0).toString()];
            if (!query.value(1).isNull()) group.open = query.value(1).toBool();
            group.hiddenAt = query.value(2).toLongLong();
        }
    for (int i = 0; i < m_queue->count(); ++i) {
        const DownloadTask &task = *m_queue->taskAt(i);
        if (task.leaving) continue;
        Group &group = groups[QDir::cleanPath(task.folder)];
        group.firstTask = qMin(group.firstTask, i);
        if (group.head.title.isEmpty()) group.head.title = task.origin.showName;
        if (group.head.cover.isEmpty()) group.head.cover = task.origin.cover;
        group.rows.append(rowFor(i, task));
    }
    int hidden = 0, finishedToday = 0;
    bool unsized = false;
    const qint64 today = QDate::currentDate().startOfDay().toSecsSinceEpoch();
    const double seen = Settings::instance().watchedFraction() * 100;
    // an episode's own mark decides, and a file without one counts by its own play
    if (query.exec(QStringLiteral("SELECT path, title, finished_at, show_title, cover, episode_number, season, show_link, still, "
                                  "IFNULL((SELECT MAX(e.progress) FROM episode_progress AS e WHERE e.show_link = d.show_link "
                                  "AND CASE WHEN IFNULL(d.episode_link, '') <> '' THEN e.episode_link = d.episode_link "
                                  "ELSE e.episode_index = d.episode_index END), "
                                  "(SELECT l.progress FROM local_progress AS l WHERE l.path = d.path COLLATE NOCASE)) "
                                  "FROM finished_downloads AS d ORDER BY finished_at DESC")))
        while (query.next()) {
            const QString path = query.value(0).toString();
            const qint64 size = m_queue->knownSize(path);
            if (size == -1) continue;
            unsized |= size < 0;
            const QString folder = QDir::cleanPath(path.section(QLatin1Char('/'), 0, -2));
            Group &group = groups[folder];
            Row row;
            row.at = query.value(2).toLongLong();
            row.watched = query.value(9).toDouble() >= seen;
            finishedToday += row.at >= today;
            row.hidden = row.at <= group.hiddenAt;
            row.size = qMax<qint64>(0, size);
            ++group.head.total;
            group.head.totalSize += row.size;
            if (row.hidden) {
                ++hidden;
                group.head.hidden = true;
                if (!m_showHidden) continue;
            }
            const QString show = query.value(3).toString();
            row.title = query.value(1).toString();
            if (const QString prefix = show + QStringLiteral(" : "); !show.isEmpty() && row.title.startsWith(prefix))
                row.title = row.title.mid(prefix.size());
            row.key = QStringLiteral("f:") + path;
            row.folder = folder;
            row.path = path;
            row.number = query.value(5).toDouble();
            row.season = query.value(6).toInt();
            row.showLink = query.value(7).toString();
            if (group.head.title.isEmpty()) group.head.title = show;
            const QString cover = query.value(4).toString(), still = query.value(8).toString();
            row.cover = still.isEmpty() ? cover : still;
            if (group.head.cover.isEmpty()) group.head.cover = cover;
            group.head.at = qMax(group.head.at, row.at);
            group.head.size += row.size;
            group.rows.append(row);
        }

    QCollator collator;
    collator.setNumericMode(true);
    // dated variety files sort by day, a day's extras after its issues, undated rows first
    const auto dayOf = [](const Row &row) {
        static const QRegularExpression dated(QStringLiteral("^\\d{4}-\\d{2}-\\d{2} "));
        const QString name = QFileInfo(row.path).fileName();
        return dated.match(name).hasMatch() ? name.left(10) : QString();
    };
    const auto episodeBefore = [&collator, &dayOf](const Row &a, const Row &b) {
        if (a.season != b.season) return a.season < b.season;
        if (const QString dayA = dayOf(a), dayB = dayOf(b); dayA != dayB) return dayA < dayB;
        if ((a.number >= 0) != (b.number >= 0)) return a.number >= 0;
        if (a.number != b.number) return a.number < b.number;
        return collator.compare(a.title, b.title) < 0;
    };
    QList<Group *> order;
    for (auto it = groups.begin(); it != groups.end(); ++it) {
        Group &group = it.value();
        if (group.rows.isEmpty()) continue;
        Row &head = group.head;
        head.key = QStringLiteral("g:") + it.key();
        head.group = true;
        head.folder = it.key();
        if (head.title.isEmpty()) head.title = QFileInfo(it.key()).fileName();
        if (head.title.isEmpty()) head.title = QDir::toNativeSeparators(it.key());
        head.count = int(group.rows.size());
        head.open = group.open.value_or(group.firstTask != INT_MAX
                                        || head.at > QDateTime::currentSecsSinceEpoch() - 60 * 60);
        aggregate(head);
        head.total += head.tasks;
        // "S01E08. Name" reads "E08 Name" in a one-season folder, whose head says the season
        const int season = group.rows.first().season;
        const bool alike = std::all_of(group.rows.cbegin(), group.rows.cend(), [&](const Row &row) { return row.season == season; });
        head.season = alike ? season : 0;
        for (Row &row : group.rows) {
            static const QRegularExpression tag(QStringLiteral(R"(^(S\d+)?(E\d+(?:\.\d+)?)\.\s+)"));
            if (const auto match = tag.match(row.title); match.hasMatch())
                row.title = (alike ? QString() : match.captured(1)) + match.captured(2) + QLatin1Char(' ') + row.title.mid(match.capturedLength());
        }
        std::stable_sort(group.rows.begin(), group.rows.end(), episodeBefore);
        order << &group;
    }
    std::sort(order.begin(), order.end(), [&collator](const Group *a, const Group *b) {
        if (a->firstTask != b->firstTask) return a->firstTask < b->firstTask;
        if (a->head.at != b->head.at) return a->head.at > b->head.at;
        if (const int order = collator.compare(a->head.title, b->head.title)) return order < 0;
        return a->head.folder < b->head.folder;
    });
    QList<Row> next;
    for (const Group *group : std::as_const(order)) {
        next << group->head;
        if (group->head.open) next << group->rows;
        next.last().last = true;
    }
    apply(next);
    const bool unstuck = hidden == 0 && m_showHidden;
    if (unstuck) m_showHidden = false;
    if (std::exchange(m_finishedToday, finishedToday) != finishedToday) emit m_queue->overviewChanged();
    if (hidden != m_hiddenCount || unstuck) {
        m_hiddenCount = hidden;
        emit hiddenChanged();
    }
    if (unsized) m_queue->pruneMissing();
}

void DownloadList::dropTasks(int first, int last) {
    for (qsizetype i = m_rows.size() - 1; i >= 0; --i) {
        Row &row = m_rows[i];
        if (row.taskRow < first) continue;
        if (row.taskRow <= last) {
            beginRemoveRows(QModelIndex(), int(i), int(i));
            m_rows.removeAt(i);
            endRemoveRows();
        } else {
            row.taskRow -= last - first + 1;
            emit dataChanged(index(int(i)), index(int(i)), {TaskRowRole});
        }
    }
    m_rebuildSoon.start();
}

void DownloadList::apply(const QList<Row> &next) {
    QSet<QString> wanted;
    for (const Row &row : next) wanted.insert(row.key);
    for (qsizetype end = m_rows.size() - 1; end >= 0;) {
        if (wanted.contains(m_rows[end].key)) { --end; continue; }
        qsizetype start = end;
        while (start > 0 && !wanted.contains(m_rows[start - 1].key)) --start;
        beginRemoveRows(QModelIndex(), int(start), int(end));
        m_rows.remove(start, end - start + 1);
        endRemoveRows();
        end = start - 1;
    }
    const auto find = [this](const QString &key, qsizetype from) {
        for (qsizetype i = from; i < m_rows.size(); ++i)
            if (m_rows[i].key == key) return i;
        return qsizetype(-1);
    };
    for (qsizetype i = 0; i < next.size();) {
        if (i < m_rows.size() && m_rows[i].key == next[i].key) {
            if (!(m_rows[i] == next[i])) {
                m_rows[i] = next[i];
                emit dataChanged(index(int(i)), index(int(i)));
            }
            ++i;
            continue;
        }
        if (const qsizetype from = find(next[i].key, i + 1); from >= 0) {
            beginMoveRows(QModelIndex(), int(from), int(from), QModelIndex(), int(i));
            m_rows.move(from, i);
            endMoveRows();
            continue;
        }
        qsizetype end = i;
        while (end + 1 < next.size() && find(next[end + 1].key, i) < 0) ++end;
        beginInsertRows(QModelIndex(), int(i), int(end));
        for (qsizetype k = i; k <= end; ++k) m_rows.insert(k, next[k]);
        endInsertRows();
        i = end + 1;
    }
}

void DownloadList::store(const QString &folder, const char *column, const QVariant &value) {
    QSqlQuery query(DownloadQueue::database());
    query.prepare(QStringLiteral("INSERT INTO download_groups (folder, %1) VALUES (?, ?) "
                                 "ON CONFLICT(folder) DO UPDATE SET %1 = excluded.%1").arg(QLatin1String(column)));
    query.addBindValue(QDir::cleanPath(folder));
    query.addBindValue(value);
    if (!query.exec()) logWarn() << "Downloads" << "could not keep the list's state:" << query.lastError().text();
}

void DownloadList::setShowHidden(bool show) {
    if (m_showHidden == show) return;
    m_showHidden = show;
    emit hiddenChanged();
    rebuild();
}

void DownloadList::setOpen(const QString &folder, bool open) {
    store(folder, "open", open);
    rebuild();
}

qint64 DownloadList::hide(const QString &folder) {
    qint64 mark = 0;
    QSqlQuery query(DownloadQueue::database());
    query.prepare(QStringLiteral("SELECT hidden_at FROM download_groups WHERE folder = ?"));
    query.addBindValue(QDir::cleanPath(folder));
    if (query.exec() && query.next()) mark = query.value(0).toLongLong();
    store(folder, "hidden_at", QDateTime::currentSecsSinceEpoch());
    rebuild();
    return mark;
}

void DownloadList::unhide(const QString &folder, qint64 mark) {
    store(folder, "hidden_at", mark);
    rebuild();
}
