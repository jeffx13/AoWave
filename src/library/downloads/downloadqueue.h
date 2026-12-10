#pragma once

#include <QAbstractListModel>
#include <QFutureWatcher>
#include <QSqlDatabase>
#include <QDir>
#include <QProcess>
#include <QMutex>
#include <QThreadPool>
#include <QTimer>
#include <QSharedPointer>
#include <atomic>
#include <functional>
#include <optional>

#include "app/async.h"
#include "library/downloads/downloadtask.h"
#include <qqmlintegration.h>

struct ShowData;
class PlaylistItem;
class Provider;
class Client;
class DownloadQueue;

class DownloadList : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY hiddenChanged)
    Q_PROPERTY(int hiddenCount READ hiddenCount NOTIFY hiddenChanged)
public:
    enum Role { KeyRole = Qt::UserRole, GroupRole, FolderRole, TitleRole, CoverRole, PathRole, StatusRole, ProgressRole,
                ProgressTextRole, StatsRole, DetailRole, TaskRowRole, CountRole, ActiveRole, FailedRole, SizeRole,
                AtRole, OpenRole, HiddenRole, ShowLinkRole, TotalRole, TotalSizeRole, TasksRole, PausedRole, SourceRole,
                WatchedRole, LastRole, SeasonRole, RunningRole, RetryingRole };

    explicit DownloadList(DownloadQueue *queue);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool show);
    int hiddenCount() const { return m_hiddenCount; }
    int finishedToday() const { return m_finishedToday; }

    Q_INVOKABLE void setOpen(const QString &folder, bool open);
    Q_INVOKABLE qint64 hide(const QString &folder);
    Q_INVOKABLE void unhide(const QString &folder, qint64 mark = 0);
    Q_INVOKABLE void rebuild();

signals:
    void hiddenChanged();

private:
    struct Row {
        // cover is the show's, or an episode's own picture where it has one
        QString key, folder, title, cover, path, progressText, stats, detail, showLink, source;
        // last of its folder's rows
        bool group = false, open = false, hidden = false, watched = false, last = false;
        // active: running or waiting its turn
        int status = -1, progress = 0, taskRow = -1, count = 0, active = 0, running = 0, paused = 0, failed = 0, season = 0;
        int tasks = 0;
        int retrying = 0;
        int total = 0;
        double number = -1;
        qint64 size = 0, at = 0, totalSize = 0;
        bool operator==(const Row &) const = default;
    };
    static Row rowFor(int taskRow, const DownloadTask &task);
    void aggregate(Row &group) const;
    void refreshTask(int row);
    void dropTasks(int first, int last);
    void apply(const QList<Row> &next);
    void store(const QString &folder, const char *column, const QVariant &value);

    DownloadQueue *m_queue;
    QList<Row> m_rows;
    QTimer m_rebuildSoon;
    bool m_showHidden = false;
    int m_hiddenCount = 0;
    int m_finishedToday = 0;
};

class DownloadQueue : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int maxDownloads READ maxDownloads WRITE setMaxDownloads NOTIFY maxDownloadsChanged)
    Q_PROPERTY(QString speed READ speed NOTIFY overviewChanged)
    Q_PROPERTY(QString timeLeft READ timeLeft NOTIFY overviewChanged)
    Q_PROPERTY(double today READ today NOTIFY overviewChanged)
    Q_PROPERTY(int finishedToday READ finishedToday NOTIFY overviewChanged)
    Q_PROPERTY(double freeSpace READ freeSpace NOTIFY overviewChanged)
    Q_PROPERTY(int downloading READ downloading NOTIFY overviewChanged)
    Q_PROPERTY(int taskCount READ taskCount NOTIFY overviewChanged)
    Q_PROPERTY(int active READ active NOTIFY overviewChanged)
    Q_PROPERTY(int paused READ paused NOTIFY overviewChanged)
    Q_PROPERTY(int failed READ failed NOTIFY overviewChanged)
    Q_PROPERTY(int failedForGood READ failedForGood NOTIFY overviewChanged)
    Q_PROPERTY(DownloadList *list READ list CONSTANT)
public:
    explicit DownloadQueue(QObject *parent = nullptr);
    ~DownloadQueue() override;
    void finish();
    // tests shorten the waits between automatic retries by this factor
    static inline int retrySpeedUp = 1;
    static inline int giveWayMs = 1000;
    static inline int pruneSoonMs = 1500;
    // a disk with less free counts as full
    static inline qint64 leastRoom = 32 * 1024 * 1024;

    // whether the player needs the connection to itself, asked while downloads run
    std::function<bool()> playerFirst;
    std::function<QString(const QString &showLink)> siteOf;

    // maxHeight -1 is the Maximum quality setting, 0 the best there is
    Q_INVOKABLE bool downloadLink(const QString &name, const QString &link, int maxHeight = -1);
    // both return how many were added
    int downloadShow(const ShowData &show, int startIndex, int endIndex, int maxHeight = -1);
    int downloadShow(const ShowData &show, const QList<int> &rows, int maxHeight = -1);
    static QString nameForLink(const QUrl &url);
    static QString cleanFolderName(const QString &name);
    static QString showFolder(const QString &showTitle);
    static QString episodeFileName(const PlaylistItem &episode);
    enum EpisodeState { NotDownloaded, Queued, Downloaded };
    // listings, when given, keeps each folder's listing for the next call
    EpisodeState episodeState(const QString &showTitle, const QString &showLink, const PlaylistItem &episode,
                              QHash<QString, QSet<QString>> *listings = nullptr) const;

    // the file downloaded for the episode, else one of its name in the show's folder
    QString fileOf(const QString &showTitle, const QString &showLink, const PlaylistItem &episode,
                   QHash<QString, QSet<QString>> *listings = nullptr) const;
    void forgetKept(const QString &showLink) { m_keptByShow.remove(showLink); }
    // moves a show's downloads to its new site; total is the count known before
    void followShow(const QString &oldLink, const ShowData &show, int total);
    bool owns(const QString &path) const;
    struct Kept {
        bool valid = false;
        QString showLink, provider, showTitle, cover, episodeLink;
        int episodeIndex = -1;
        float episodeNumber = -1;
        int season = 0;
        bool extra = false;
    };
    Kept keptFor(const QString &path) const;
    // a show's files that are there, by path
    QMap<QString, Kept> keptOf(const QString &showLink) const;
    void cancelTask(int index);
    // {key, row, title, status, progress in percent, rate in bytes a second}
    Q_INVOKABLE QVariantList underWay() const;
    Q_INVOKABLE void pauseTask(int index);
    Q_INVOKABLE void resumeTask(int index);
    Q_INVOKABLE void startNow(int index);
    // a folder's tasks, every task without one
    Q_INVOKABLE void pauseAll(const QString &folder = {});
    Q_INVOKABLE void resumeAll(const QString &folder = {});
    Q_INVOKABLE void retryFailed();
    // -1 holds every task, or the folder's
    Q_INVOKABLE QVariantList holdCancel(int index, const QString &folder = {});
    Q_INVOKABLE void settleCancel(const QVariantList &held);
    Q_INVOKABLE void undoCancel(const QVariantList &held);
    Q_INVOKABLE void deleteDownloads(const QString &folder, const QString &path = QString());
    Q_INVOKABLE static void showInFolder(const QString &path);
    Q_INVOKABLE static void openFolder(const QString &folder);
    Q_INVOKABLE void pruneMissing();
    // -1 file gone, -2 not looked at yet
    qint64 knownSize(const QString &path) const { return m_sizes.value(path, -2); }
    DownloadList *list() { return &m_list; }

    void saveQueue() const;
    void forgetSaved(const QString &basePath) const;
    void restoreQueue();
    static QSqlDatabase &database();

    int maxDownloads() const;
    // of all that run together; empty while nothing does
    QString speed() const;
    QString timeLeft() const;
    // share of today's waiting, running and finished downloads done, 0 to 1; below 0 if none
    double today() const;
    int finishedToday() const { return m_list.finishedToday(); }
    double freeSpace() const { return m_freeSpace; }
    // how much room the folder's disk has left, asked apart, as a sleeping disk takes seconds
    Q_INVOKABLE void measureSpace();
    int downloading() const;
    int active() const;
    // something downloads, or will by itself
    bool busy() const;
    int paused() const;
    int failed() const;
    // failed with no retry of its own to come, for the sidebar's alert
    int failedForGood() const;
    void setMaxDownloads(int newMaxDownloads);

    int taskCount() const;
    int count() const { return m_tasks.count(); }
    DownloadTask *taskAt(int i) const {
        return (i >= 0 && i < m_tasks.size()) ? m_tasks.at(i).data() : nullptr;
    }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;

signals:
    void maxDownloadsChanged();
    void overviewChanged();
    void finishedChanged();
    void pruned(int removed);
    void downloadFinished(const QString &path, const QString &title);
    void trashed(const QStringList &paths);
    // the keys tell a repeat of the same request apart from more episodes
    void queued(int added, int skipped, const QStringList &newKeys, const QStringList &oldKeys);
    // what became of a pasted link, as it was given
    void linkAnswered(const QString &link, bool added);

private:
    bool hasTask(const QString &showLink, const QString &episodeLink, const QString &base) const;
    void startTasks(bool oneMore = false);
    void runTask(QSharedPointer<DownloadTask> task);
    void leaveSlot(std::function<void()> settle);
    void resume(const QSharedPointer<DownloadTask> &task);
    void failTask(const QSharedPointer<DownloadTask> &task, const QString &why, bool retry);
    void showPaused(const QSharedPointer<DownloadTask> &task);
    void stopForRoom(const QSharedPointer<DownloadTask> &task, qint64 missing);
    // settles one whose whole video could not be placed
    void keepUnplaced(const QSharedPointer<DownloadTask> &task, const DownloadTask::Unplaced &unplaced, bool retry);
    bool takeBack(const QString &base, int maxHeight, const std::function<bool(const DownloadTask &)> &is);
    void removeTask(const QSharedPointer<DownloadTask> &task, bool force = false);
    void recordFinished(const DownloadTask &task);
    void insertFinished(const DownloadTask &task);
    mutable QHash<QString, QHash<QString, QString>> m_keptByShow;
    QString keptPath(const QString &showLink, const QString &episodeLink) const;
    QSet<QString> filesIn(const QString &folder) const;
    struct Listing { QSet<QString> names; qint64 atMs = 0; };
    mutable QHash<QString, Listing> m_listings;
    struct Gone {
        QString path, variant;
    };
    struct Pruned {
        QList<Gone> gone;
        QHash<QString, qint64> sizes;
    };
    void applyPruned(const Pruned &result);
    QFutureWatcher<Pruned> m_pruneWatcher;
    struct Deleted { QString dir; QStringList asked, moved, gone; };
    RunSet m_deletions;
    QList<Deleted> m_deleted;                // by the workers and not yet told
    QMultiHash<QString, QString> m_trashing; // a folder and its files on their way out, lower case
    bool isTrashing(const QString &path) const;
    bool alreadyDownloaded(const QString &basePath) const;
    void forgetDeleted();
    QHash<QString, qint64> m_sizes;
    qint64 m_freeSpace = -1;
    mutable QTimer m_pruneSoon;
    bool m_pruneAgain = false;
    mutable qint64 m_prunedAtMs = 0;
    void emitRowChanged(int row);
    int  rowOf(const QSharedPointer<DownloadTask> &task) const;
    QList<QSharedPointer<DownloadTask>> tasksIn(const QString &folder) const;
    int  rowOfBase(const QString &base) const;

    static constexpr int kMaxDownloadsLimit = 8;
    int m_maxDownloads;
    std::atomic<int> m_currentConcurrentDownloads{0};
    mutable QMutex m_mutex;
    QSet<QString> m_ongoingPaths;
    QList<QSharedPointer<DownloadTask>> m_taskQueue;
    QList<QSharedPointer<DownloadTask>> m_tasks;
    QSet<QString> m_dropFolders;
    QTimer m_giveWay;
    std::atomic<bool> m_held{false};
    bool m_full = false;  // the full disk was already reported since a download last started
    CancelToken m_resolveCancel;
    QThreadPool m_threadPool;
    QThreadPool m_resolvePool;
    DownloadList m_list{this};
};
