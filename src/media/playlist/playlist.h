#pragma once
#include "media/playlist/ytdlp.h"
#include "media/player/danmakufind.h"
#include <QAbstractItemModel>
#include <QElapsedTimer>
#include <QFileSystemWatcher>
#include <QFuture>
#include <QFutureWatcher>
#include <QHash>
#include <QImage>
#include <QSet>
#include <QSharedPointer>
#include <QTimer>
#include <QWeakPointer>
#include "providers/showdata.h"
#include "media/playlist/servers.h"
#include "library/progresssync.h"
#include "app/async.h"
#include <qqmlintegration.h>

class Provider;

class Playlist : public QAbstractItemModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(ServerListModel *serverList READ serverList CONSTANT)
    Q_PROPERTY(bool isLoading READ isLoading NOTIFY isLoadingChanged)
    Q_PROPERTY(bool isPlayRequested READ isPlayRequested NOTIFY isLoadingChanged)
    Q_PROPERTY(QVariantMap asked READ asked NOTIFY askedChanged)
    Q_PROPERTY(bool failedHasServers READ failedHasServers NOTIFY isLoadingChanged)
    Q_PROPERTY(QString playingList READ playingList NOTIFY currentItemChanged)
public:
    explicit Playlist(QObject *parent = nullptr);
    ~Playlist();
    void finish() { m_progressSync.finish(); }
    static inline int prefetchDelayMs = 4000;
    static inline int healthyMs = 60'000;
    static Source pastedSource(const QString &link);

    QSharedPointer<PlaylistItem> find(const QString &link) const;
    void refreshList(const QString &link) {
        if (const auto list = find(link); list && !list->isEmpty()) refreshPath(list->at(0).data());
    }

    // also true while one of its episodes loads
    Q_INVOKABLE bool isPlaying(const QString &link) const;
    void rekey(const QString &oldLink, const QSharedPointer<PlaylistItem> &newPlaylist);

    int append(const QSharedPointer<PlaylistItem> &playlist, const QSharedPointer<PlaylistItem> &parent = nullptr);
    int insert(int index, const QSharedPointer<PlaylistItem> &playlist, const QSharedPointer<PlaylistItem> &parent = nullptr);
    int replace(int index, const QSharedPointer<PlaylistItem> &playlist, const QSharedPointer<PlaylistItem> &parent = nullptr);
    Q_INVOKABLE void remove(const QModelIndex &index);
    Q_INVOKABLE QString playablePatterns() const;
    // lastRemoval() keeps removed rows until restored or forgotten
    Q_INVOKABLE int clear();
    Q_INVOKABLE bool take(const QModelIndex &index);
    Q_INVOKABLE int lastRemoval() const { return m_removalKey; }
    Q_INVOKABLE void restoreRemoved(int key);
    Q_INVOKABLE void forgetRemoved(int key) { m_removed.remove(key); }

    bool playShowNow(const QSharedPointer<PlaylistItem> &playlist, int episodeIndex = -1);
    bool playAt(int index);
    // stepsChanged follows the current, loading and stopped items and rows, which stepping reads
    Q_PROPERTY(bool canPrevious READ canPrevious NOTIFY stepsChanged)
    Q_PROPERTY(bool canNext READ canNext NOTIFY stepsChanged)
    Q_PROPERTY(bool canResumeStopped READ canResumeStopped NOTIFY stepsChanged)
    Q_INVOKABLE bool canStep(int offset) const;
    bool canPrevious() const { return canStep(-1); }
    bool canNext() const { return canStep(1); }
    Q_SIGNAL void stepsChanged();
    Q_INVOKABLE QString crossingName(int offset) const;
    Q_INVOKABLE bool resumeStopped();
    bool canResumeStopped() const { return !m_currentItem.toStrongRef() && stepOrigin(); }
    Q_INVOKABLE void moveRoot(int from, int to);
    Q_INVOKABLE void stepItem(int offset = 1);
    Q_INVOKABLE void stepPlaylist(int offset = 1);
    Q_INVOKABLE void loadIndex(const QModelIndex &index);
    Q_INVOKABLE void reload();
    Q_INVOKABLE void retry() { if (const auto again = std::exchange(m_retry, {})) again(); }
    Q_INVOKABLE QVariantList stills(const QString &link) const;
    QVariantMap asked() const;
    void awaitShow(const ShowData &show);
    bool isAwaiting(const QString &link) const { return !link.isEmpty() && m_awaited.value(QStringLiteral("link")).toString() == link; }
    void relinkAwaited(const QString &asked, const QString &link) { if (isAwaiting(asked)) m_awaited.insert(QStringLiteral("link"), link); }
    void dropAwaited() { if (!m_awaited.isEmpty()) cancel(); }
    bool failedHasServers() const {
        const auto failed = m_failed.toStrongRef();
        return failed && m_serversFor == failed->link && m_serverListModel.count() > 0;
    }
    void giveUp(const QString &message, const QString &header, std::function<void()> again);
    Q_INVOKABLE void pickServer(int index);
    void keepPick(const QString &name);
    Q_INVOKABLE QVariantMap nowPlaying() const;
    // off at every start, and what plays stays private to its end
    Q_PROPERTY(bool privateViewing READ privateViewing WRITE setPrivateViewing NOTIFY privateViewingChanged)
    bool privateViewing() const { return m_private; }
    void setPrivateViewing(bool on);
    Q_SIGNAL void privateViewingChanged();
    bool isPlayPrivate() const { return m_playPrivate; }
    Q_INVOKABLE void saveProgress(bool quiet = false);
    Q_INVOKABLE void keepFrame(bool now = false);
    // an invalid index means the one that plays
    QSharedPointer<PlaylistItem> episodeAt(const QModelIndex &index) const;
    void markFile(const QString &folder, const QString &file, double mark);
    // 0 once its folder has left the list
    double fileMark(const QString &folder, const QString &file) const;
    struct Counted { QString itemLink, link, episodeLink; int row = -1; float number = -1; bool extra = false; };
    Counted countedAs(const QSharedPointer<PlaylistItem> &item) const;
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void hush();
    Q_INVOKABLE void stop();
    Q_INVOKABLE bool openUrl(QUrl url, bool play);
    Q_INVOKABLE void openDropped(QList<QUrl> urls, bool play);

    void appendShow(const ShowData &show, QSharedPointer<PlaylistItem> cached, const ShowData::WatchState &watch,
                    bool play, bool namedEpisode = false);
    QSharedPointer<PlaylistItem> mergeEpisodes(QSharedPointer<PlaylistItem> list, const QSharedPointer<PlaylistItem> &fresh);

    enum { IndexRole = Qt::UserRole, IsCurrentIndexRole, IsDeletableRole, LinkRole, IsWatchedRole,
           IsLocalRole, ProgressRole, IsLoadingRole,
           LineRole, StillRole, PicturedRole, AiredRole, SeasonRole };
    bool canRemove(const PlaylistItem *item) const;
    Q_INVOKABLE QModelIndex currentChild(const QModelIndex &idx) const;
    Q_INVOKABLE QString currentShowName() const;
    Q_INVOKABLE QString currentItemName() const;
    Q_INVOKABLE QString currentItemLink() const;
    Q_INVOKABLE QString currentFile() const;
    QString watchedFile() const;
    bool uses(const QString &file) const;
    Q_SIGNAL void watchedFileLeft(const QString &path);
    Q_INVOKABLE QString nextItemName() const;
    Q_INVOKABLE QString nextItemLink() const;
    Q_INVOKABLE QVariantMap rowAt(const QModelIndex &index) const;
    // the list the side list shows: what plays, loads or was stopped, else the first; -1 without one
    Q_INVOKABLE int homeRow() const;
    Q_INVOKABLE QVariantMap listAt(int row) const;
    Q_PROPERTY(QVariantList coming READ coming NOTIFY comingChanged)
    QVariantList coming() const;
    Q_INVOKABLE QString currentShowLink() const;
    Q_INVOKABLE QVariantMap subtitleHints() const;
    static DanmakuFind::Wanted danmakuVideoOf(PlaylistItem &item);
    Q_INVOKABLE bool isFilteredOut(const QModelIndex &index, const QString &filter) const;
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;
    QModelIndex index(int row, int column, const QModelIndex &parent) const override;
    QModelIndex parent(const QModelIndex &childIndex) const override;
    int columnCount(const QModelIndex &) const override { return 1; }

    bool isLoading() const { return !m_checking.isEmpty() || !m_awaited.isEmpty() || isOpening(); }
    // a pasted link still being checked does not count yet
    Q_INVOKABLE bool isOpening() const {
        return m_resolving || m_pendingItem || !m_pendingServer.name.isEmpty() || !m_appendAsked.isEmpty();
    }
    // asked for outright, so it waits on the player's page; a step or a reload does not
    bool isPlayRequested() const {
        return !m_checking.isEmpty() || m_playRequested || !m_awaited.isEmpty() || !m_appendAsked.isEmpty();
    }

    using LocalResumeLookup = std::function<QList<QPair<QString, double>>(const QString &)>;
    void setLocalResumeLookup(LocalResumeLookup lookup) { m_localResume = std::move(lookup); }

    void setEpisodeResumeLookup(std::function<void(const QSharedPointer<PlaylistItem> &)> lookup) { m_episodeResume = std::move(lookup); }

    void setSyncHooks(ProgressSync::Hooks hooks) { m_progressSync.setHooks(std::move(hooks)); }

    using DownloadLookup = std::function<QString(const PlaylistItem &show, const PlaylistItem &episode)>;
    void setDownloadLookup(DownloadLookup lookup) { m_downloadLookup = std::move(lookup); }
    struct KeptEpisode {
        bool valid = false;
        QString showLink, provider, showTitle, cover, episodeLink;
        int episodeIndex = -1;
        float number = -1;
        bool extra = false;
        double progress = -1;  // of the episode wherever it was watched, -1 where it was not
    };
    using KeptLookup = std::function<KeptEpisode(const QString &path)>;
    void setKeptLookup(KeptLookup lookup) { m_keptLookup = std::move(lookup); }
    void setRelink(ShowData::Relink relink) { m_relink = std::move(relink); }
    Q_INVOKABLE void queueDownloaded(const QString &path);
    QString playingList() const;
    Q_SIGNAL void remoteResumeResolved(QString episodeLink, double seconds);
    Q_SIGNAL void metadataLoaded(QString link, QString title, QString cover, QString provider, int total, int type,
                                 int ended);
    Q_SIGNAL void currentItemChanged(const QModelIndex &index);
    Q_SIGNAL void queued(const QString &name, bool already);
    Q_SIGNAL void queueing(const QString &name);
    Q_SIGNAL void comingChanged();
    Q_SIGNAL void isLoadingChanged();
    Q_SIGNAL void askedChanged();
    // duration is the episode's length in seconds, 0 when the player does not know it
    Q_SIGNAL void progressUpdated(QString link, int progressIndex, double progress, double duration, bool extra) const;
    // seconds since the last report, as real time, episode time and auto-skipped
    Q_SIGNAL void watchCounted(QString link, double seconds, double content, double skipped) const;
    Q_SIGNAL void episodeStarted(QString link, int index, QString episodeTitle) const;
    Q_SIGNAL void episodeCompleted(QString showLink, int episodeNumber, QString episodeLink) const;
    Q_SIGNAL void showFinished(const QString &link);
    Q_SIGNAL void frameLeft(const QString &link, const QImage &picture);
    // at is in seconds
    Q_SIGNAL void photoTaken(const QString &file, const QString &link, const QString &episode, double at);
    Q_SIGNAL void localProgressUpdated(QString path, QString folder, double progress, double duration) const;
    Q_SIGNAL void localProgressStale(QStringList paths) const;

private:
    QSharedPointer<PlaylistItem> m_root = QSharedPointer<PlaylistItem>::create("root", nullptr, "/");
    QWeakPointer<PlaylistItem> m_currentItem;
    QHash<QString, QWeakPointer<PlaylistItem>> m_byLink;
    ServerListModel m_serverListModel;
    QFileSystemWatcher m_folderWatcher;
    CancelToken m_cancel;

    QFutureWatcher<Source> m_watcher;
    // until onPlayFinished has the result, which trails the worker's end
    bool m_resolving = false;
    // true only while m_resolving
    bool m_playRequested = false;
    CancelToken m_linkCheck;
    CancelToken m_queueCheck;
    QString m_checking;
    QSharedPointer<PlaylistItem> m_pendingItem;
    // parked by name, since a background re-sort moves the rows
    struct PendingServer { QString name; double at = -1; double fraction = -1; bool fresh = false; };
    PendingServer m_pendingServer;
    QString m_pickedServer;
    QHash<QString, QList<QUrl>> m_subtitlesFor;
    void takeSubtitles(const QList<QUrl> &urls);
    LocalResumeLookup m_localResume;
    std::function<void(const QSharedPointer<PlaylistItem> &)> m_episodeResume;
    QSharedPointer<PlaylistItem> m_loadingItem;
    void setLoadingItem(const QSharedPointer<PlaylistItem> &item);
    void keepLoadingItem();
    void refreshPath(const PlaylistItem *item);
    struct Recovery {
        QString link;
        QString reason;
        double at = -1;
        double fraction = -1;
        int hostMoves = 0;
        bool reextracted = false;
        QSet<QString> triedServers;
        // when the stream last loaded, 0 until it does, -1 once the round gave up
        qint64 loadedMs = 0;
    };
    Recovery m_recovery;
    bool m_recovering = false;
    quint64 m_openedGeneration = 0;
    // the open that belongs to m_loadingItem, 0 until it is handed to the player
    quint64 m_loadingGeneration = 0;
    QSharedPointer<PlaylistItem> m_replacePending;
    static constexpr int kMaxHostMoves = 3;
    void recoverStream(const QString &reason, double at, bool fromPlayer = true);
    void reopen(const QSharedPointer<PlaylistItem> &item, Source info);
    void forgetSource(const QString &server);
    void resolveServer(int index, double at, double fraction, bool fresh);
    Source m_openedInfo;
    QString m_holedTold;
    QString m_remoteAheadLink;
    double m_remoteAheadAt = -1;
    // where the next open of that episode starts, in seconds or else as a fraction
    struct Resume { QString link; double at = -1, fraction = -1; };
    Resume m_resume;
    double m_openedProgress = 0;
    QWeakPointer<PlaylistItem> m_stoppedItem;
    QWeakPointer<PlaylistItem> m_playingList;
    QSharedPointer<PlaylistItem> stepOrigin() const;
    static QSharedPointer<PlaylistItem> beside(const PlaylistItem &item, int offset);
    void openResolved(Source &info);
    void tellPlayer(PlaylistItem &item);
    qint64 m_lastProgressSaveMs = 0;
    static constexpr qint64 kProgressSaveIntervalMs = 15'000;
    qint64 m_lastPauseSyncMs = 0;
    static constexpr qint64 kPauseSyncIntervalMs = 5'000;

    static constexpr int kQuickPlaySeason = -1;
    QSharedPointer<PlaylistItem> m_quickPlayPending;
    void dropOtherQuickPlayRows(const QString &keepLink);

    CancelToken       m_playAppend, m_queueAppend;
    RunSet            m_appends;
    // shows queue in the order they were asked for, and one to be played waits for none of them
    struct PendingAppend {
        ShowData show;
        ShowData::WatchState watch;
        bool namedEpisode = false;
    };
    QList<PendingAppend> m_pendingAppends;
    // until the load's continuation has run
    bool              m_queueLoading = false;
    // the show it loads, empty once a Clear let go of it
    QVariantMap       m_queueAsked;
    QVariantMap       m_appendAsked, m_awaited;
    int               m_serversTried = 0;
    QWeakPointer<PlaylistItem> m_failed;
    bool              m_held = false;
    void takeBackServers();
    bool              m_openPaused = false;
    void settleHush();
    void goToPlayer();
    void dropAsked();
    void dropLoading();
    std::function<void()> m_retry;

    ProgressSync      m_progressSync;

    CancelToken       m_bgCacheCancel;
    QFuture<void>     m_bgCacheFuture;
    QFutureWatcher<void> m_bgCacheWatcher;
    bool              m_bgCachePending = false;
    void cacheRemainingServers();

    // real time while the video plays and episode time by its speed, so a seek never counts
    struct WatchRun { QString link; double seconds = 0, content = 0, skipped = 0; };
    WatchRun m_watch;
    QElapsedTimer m_watchClock;
    double m_watchSpeed = 1;
    QTimer m_watchFlush;
    void tickWatch();
    void tellFinished();
    QWeakPointer<PlaylistItem> m_finishedTold;
    void flushWatch();
    void leaveCurrent(const QSharedPointer<PlaylistItem> &next);

    bool m_currentCompleted     = false;
    bool m_private              = false;
    bool m_playPrivate          = false;
    QPointer<QObject> m_heard;
    void ensureMpvProgressConnection();
    void onPlaybackProgress();

    struct Prefetch {
        bool valid = false;
        qint64 resolvedAtMs = 0;
        QString itemLink;
        QList<VideoServer> servers;
        Provider *provider = nullptr;
        QString chosen;
        ServerListModel::SourceCache sources;
        const Source *chosenSource() const {
            const auto it = sources.constFind(chosen);
            return valid && it != sources.constEnd() && it->fresh() ? &it->info : nullptr;
        }
    };
    Prefetch          m_prefetch;
    Prefetch          m_previous;
    QString           m_serversFor;
    CancelToken       m_prefetchCancel;
    QFuture<void>     m_prefetchFuture;
    QTimer            m_prefetchTimer;
    bool              m_prefetchRefreshed = false;
    void prefetchNextEpisode();
    void startNextEpisodePrefetch();
    QSharedPointer<PlaylistItem> nextItem() const;
    QSharedPointer<PlaylistItem> upNext() const;
    bool tryUsePrefetch(const QSharedPointer<PlaylistItem> &item);
    void applyServers(const QString &episodeLink, const QList<VideoServer> &servers, Provider *provider,
                      const QString &chosen, ServerListModel::SourceCache cache);

    void onPlayFinished();
    bool tryPlay(const QSharedPointer<PlaylistItem> &item);
    bool loadItem(const QSharedPointer<PlaylistItem> &item);
    // cancel and playlist are arguments, as members would race the GUI thread
    Source resolvePlayback(const QSharedPointer<PlaylistItem> &item, const QSharedPointer<PlaylistItem> &playlist,
                             const CancelToken &cancel);
    QSharedPointer<PlaylistItem> resolveToPlayableItem(QSharedPointer<PlaylistItem> item);
    Source loadSource(const QSharedPointer<PlaylistItem> &item, const QSharedPointer<PlaylistItem> &playlist,
                          const CancelToken &cancel);
    Source loadOnlineSource(const QSharedPointer<PlaylistItem> &item, const QSharedPointer<PlaylistItem> &playlist,
                                const CancelToken &cancel);
    Source loadLocalSource(const QSharedPointer<PlaylistItem> &item);
    static Source localSource(const QString &path);
    DownloadLookup m_downloadLookup;
    KeptLookup m_keptLookup;
    ShowData::Relink m_relink;
    QString m_streamInstead;
    struct Downloaded { QString itemLink, file; };
    Downloaded m_downloadFor, m_downloaded;
    Counted countedAs(const Counted &own, const KeptEpisode &kept) const;
    QString fileOf(const PlaylistItem &item, const PlaylistItem &list) const;
    void reportLocalProgress(const PlaylistItem &item, const PlaylistItem &list, double progress, double duration = 0) const;
    bool isDownloaded(const PlaylistItem &item) const;
    bool playDownloaded(const QSharedPointer<PlaylistItem> &item, const QString &file);
    // where progress goes; a kept download plays from a folder but counts for its show
    Counted m_countedAs;
    void reportProgress(const QSharedPointer<PlaylistItem> &item, const Counted &counted, double progress, double duration);
    void finalizePlayback(const QSharedPointer<PlaylistItem> &item);
    static double resumePoint(const PlaylistItem &item);
    void setCurrentItem(const QSharedPointer<PlaylistItem> &currentItem);

    QModelIndex indexFor(PlaylistItem *item) const {
        return (!item || item == m_root.data()) ? QModelIndex() : createIndex(item->row(), 0, item);
    }

    bool openLocalPath(const QUrl &url, bool play);
    bool openRemoteUrl(const QString &urlString, const QUrl &url, bool play);
    void addPastedUrl(const QString &urlString, const QUrl &url, bool play);

    Q_SLOT void onLocalDirectoryChanged(const QString &path);
    QSet<QString> m_changedFolders;
    QTimer m_rescanTimer;
    void rescanChangedFolders();
    void rescanFolder(const QString &path, const QString &file = {});

    void registerPlaylist(const QSharedPointer<PlaylistItem> &playlist);
    void deregisterPlaylist(const QSharedPointer<PlaylistItem> &playlist);
    void applyLocalResume(const QSharedPointer<PlaylistItem> &playlist);

    using PlaylistVisitor = std::function<void(const QSharedPointer<PlaylistItem> &)>;
    void visitListNodes(const QSharedPointer<PlaylistItem> &root, const PlaylistVisitor &visitor);
    struct Removed {
        QSharedPointer<PlaylistItem> item, parent;
        int row = -1;
        QList<QPair<QSharedPointer<PlaylistItem>, QWeakPointer<PlaylistItem>>> queued;
    };
    Removed removal(const QSharedPointer<PlaylistItem> &item, int row);
    QHash<int, QList<Removed>> m_removed;
    int m_removalKey = 0;
    ServerListModel *serverList() { return &m_serverListModel; }
};
