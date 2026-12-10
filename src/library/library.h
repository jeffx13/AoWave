#pragma once
#include "app/async.h"
#include "app/hans.h"
#include "providers/showdata.h"
#include <QAbstractListModel>
#include <QSortFilterProxyModel>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QSqlError>
#include <QtConcurrent/QtConcurrentRun>
#include <QFutureWatcher>
#include <QVariantList>
#include <QHash>
#include <QSet>
#include <qqmlintegration.h>
#include <QRegularExpression>
#include <QPointer>
#include <QCollator>

class HistoryModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
public:
    enum Role { Link = Qt::UserRole, Title, Cover, Episode, Total, Progress, ProviderName, EpisodeTitle, PlayedAt, SearchText,
                Titled, Aired, EpisodeProgress, Duration, WatchState, Day, NextNumber, Kind, LibraryType };
    struct Row {
        QString link, title, cover, provider;
        double episode = 0;
        int total = 0;
        double progress = 0;
        QString episodeTitle;
        qint64 playedAt = 0;
        bool titled = false;
        qint64 aired = 0;
        double episodeProgress = 0;   // of the episode at the place
        double duration = 0;          // its length in seconds; 0 when not yet seen
        // notStarted, resume, next, caughtUp (an airing show with all of it watched) or finished
        QString watchState;
        double nextNumber = -1;       // the next main episode's number; -1 when unknown or titled
        QString kind;                 // show, video or local
        int libraryType = -1;         // its library list, -1 when not in the library
        bool operator==(const Row &) const = default;
    };

    using QAbstractListModel::QAbstractListModel;
    void setRows(QList<Row> rows);
    void removeLink(const QString &link);
    void clear();
    Q_INVOKABLE QString linkAt(int row) const;
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void countChanged();

private:
    QList<Row> m_rows;
};

class HistoryFilter : public QSortFilterProxyModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)
    Q_PROPERTY(bool hideFinished READ hideFinished WRITE setHideFinished NOTIFY hideFinishedChanged)
    // "" for every row, else show, video or local
    Q_PROPERTY(QString kind READ kind WRITE setKind NOTIFY kindChanged)
public:
    explicit HistoryFilter(QObject *parent = nullptr) : QSortFilterProxyModel(parent) {
        setFilterRole(HistoryModel::SearchText);
        setFilterCaseSensitivity(Qt::CaseInsensitive);
    }
    Q_INVOKABLE QString linkAt(int row) const { return data(index(row, 0), HistoryModel::Link).toString(); }
    // every role of a row, by its QML name
    Q_INVOKABLE QVariantMap rowAt(int row) const {
        QVariantMap values;
        const QHash<int, QByteArray> names = roleNames();
        for (auto it = names.cbegin(); it != names.cend(); ++it)
            values.insert(QString::fromLatin1(it.value()), data(index(row, 0), it.key()));
        return values;
    }
    QString filterText() const { return m_filterText; }
    void setFilterText(const QString &text) {
        if (text == m_filterText) return;
        m_filterText = text;
        // SearchText is folded too, so either script finds a row
        setFilterFixedString(Hans::fold(text.trimmed()));
        emit filterTextChanged();
    }
    bool hideFinished() const { return m_hideFinished; }
    void setHideFinished(bool hide) {
        if (hide == m_hideFinished) return;
        beginFilterChange();
        m_hideFinished = hide;
        endFilterChange(QSortFilterProxyModel::Direction::Rows);
        emit hideFinishedChanged();
    }
    QString kind() const { return m_kind; }
    void setKind(const QString &kind) {
        if (kind == m_kind) return;
        beginFilterChange();
        m_kind = kind;
        endFilterChange(QSortFilterProxyModel::Direction::Rows);
        emit kindChanged();
    }
    // the links listed now, for Clear on one kind
    Q_INVOKABLE QStringList links() const {
        QStringList out;
        for (int row = 0; row < rowCount(); ++row) out << linkAt(row);
        return out;
    }
signals:
    void filterTextChanged();
    void hideFinishedChanged();
    void kindChanged();
protected:
    bool filterAcceptsRow(int row, const QModelIndex &parent) const override {
        const QModelIndex at = sourceModel()->index(row, 0, parent);
        return !(m_hideFinished && at.data(HistoryModel::WatchState).toString() == QLatin1String("finished"))
               && (m_kind.isEmpty() || at.data(HistoryModel::Kind).toString() == m_kind)
               && QSortFilterProxyModel::filterAcceptsRow(row, parent);
    }
private:
    QString m_filterText;
    QString m_kind;
    bool m_hideFinished = false;
};

struct LibraryEntry {
    Q_GADGET
    QML_ANONYMOUS
    Q_PROPERTY(QString title MEMBER title CONSTANT)
    Q_PROPERTY(QString link MEMBER link CONSTANT)
    Q_PROPERTY(QString cover MEMBER cover CONSTANT)
    Q_PROPERTY(QString provider MEMBER provider CONSTANT)
    Q_PROPERTY(int libraryType MEMBER libraryType CONSTANT)
    Q_PROPERTY(int lastWatchedIndex MEMBER lastWatchedIndex CONSTANT)
    Q_PROPERTY(double placeNumber MEMBER placeNumber CONSTANT)
    Q_PROPERTY(double progress MEMBER progress CONSTANT)
    Q_PROPERTY(int totalEpisodes MEMBER totalEpisodes CONSTANT)
    Q_PROPERTY(bool valid MEMBER valid CONSTANT)
public:
    QString title;
    QString link;
    QString cover;
    QString provider;
    int libraryType = -1;
    int lastWatchedIndex = -1;
    QString lastWatchedLink;
    double placeNumber = -1;  // the saved place's episode number, -1 when no episode was saved there
    double progress = 0.0;
    int totalEpisodes = 0;
    int placeCount = -1;  // main episodes up to the place; -1 until the list is seen
    int showType = 0;
    qint64 lastPlayed = 0;   // 0 when never played, which sorts last
    bool valid = false;

    ShowData::WatchState watchState() const {
        ShowData::WatchState watch;
        watch.libraryType      = libraryType;
        watch.lastWatchedIndex = lastWatchedIndex;
        watch.lastWatchedLink  = lastWatchedLink;
        watch.progress         = progress;
        return watch;
    }
};

class Library : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int libraryType READ displayLibraryType WRITE setDisplayLibraryType NOTIFY libraryTypeChanged)
    Q_PROPERTY(HistoryModel *historyModel READ historyModel CONSTANT)
    Q_PROPERTY(HistoryFilter *historyView READ historyView CONSTANT)
    Q_PROPERTY(int displayedCount READ rowCount NOTIFY displayedCountChanged)
    Q_PROPERTY(bool searchAllLists READ searchAllLists WRITE setSearchAllLists NOTIFY searchAllListsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int unseenNotifications READ unseenNotifications NOTIFY notificationsChanged)
    Q_PROPERTY(QVariantMap syncOutboxCounts READ syncOutboxCounts NOTIFY syncOutboxChanged)
    Q_PROPERTY(int historyLimit READ historyLimit NOTIFY historyLimitChanged)
public:
    enum LibraryType { Watching, Planned, Paused, Dropped, Completed };
    enum Role { Title = Qt::UserRole, Cover, UnwatchedEpisodes, ShowType, ProviderName, Type, TotalEpisodes, Link, LastPlayed };

    explicit Library(QObject *parent = nullptr);
    ~Library();

    void maintain();

    Q_INVOKABLE int  count(int libraryType = -1) const;
    Q_INVOKABLE int  libraryTypeOf(const QString &link) const;
    bool linkExists(const QString &link) const;

    Q_INVOKABLE LibraryEntry entryAt(int index) const;
    Q_INVOKABLE LibraryEntry entryForLink(const QString &link) const;

    // keepProgress false when the place moves to another episode than the one it was on
    bool migrate(const QString &oldLink, const QString &newLink, const QString &title,
                 const QString &cover, const QString &provider, int showType,
                 int lastWatchedIndex, int totalEpisodes, bool keepProgress = true);

    HistoryModel *historyModel() { return &m_history; }
    HistoryFilter *historyView() { return &m_historyView; }
    Q_INVOKABLE QVariantList clearHistory();
    Q_INVOKABLE QVariantList removeFromHistory(const QStringList &links);
    int historyLimit() const;
    // drops the shows past the new limit and returns their rows for Undo
    Q_INVOKABLE QVariantList setHistoryLimit(int limit);

    struct SyncState {
        double basePos = 0;
        qint64 baseServerAt = 0;
        double pushedPos = 0;
        bool   valid = false;
    };
    Q_INVOKABLE QVariantMap trackerLink(const QString &showLink, const QString &service) const;
    Q_INVOKABLE bool trackerUnlinked(const QString &showLink, const QString &service) const;
    static QString unlinkedKey(const QString &showLink, const QString &service);
    // via names the tracker a link was taken from; a link to another entry with none was picked by hand
    Q_INVOKABLE void setTrackerLink(const QString &showLink, const QString &service,
                                    const QString &remoteId, const QString &status,
                                    double score, int progress, const QString &via = {});
    bool takesIdMal(const QString &showLink, const QString &malId) const;
    Q_INVOKABLE void clearTrackerLink(const QString &showLink, const QString &service);

    SyncState syncState(const QString &episodeLink, const QString &service) const;
    void setSyncState(const QString &episodeLink, const QString &service, const SyncState &state);

    struct OutboxEntry {
        QString episodeLink;
        double  seconds = 0;
        double  duration = 0;
        qint64  queuedAt = 0;
    };
    void queueSyncOutbox(const QString &episodeLink, const QString &service, double seconds, double duration);
    QList<OutboxEntry> syncOutbox(const QString &service) const;
    void removeFromSyncOutbox(const QString &service, const OutboxEntry &entry);
    Q_INVOKABLE void clearSyncOutbox(const QString &service);
    QVariantMap syncOutboxCounts() const;

    void recordHistory(const QString &link, int playedIndex, const QString &playedTitle = {});

    // ended as ShowData::ended() gives it
    void cacheHistoryMeta(const QString &link, const QString &title, const QString &cover,
                          const QString &provider, int total, int type = 0, int ended = -1);

    LibraryEntry historyEntry(const QString &link) const;
    // the library's entry, else History's, which keeps the place of a show played straight from Explore
    LibraryEntry savedEntry(const QString &link) const {
        const LibraryEntry entry = entryForLink(link);
        return entry.valid ? entry : historyEntry(link);
    }

    QList<QPair<QString, double>> localFolderProgress(const QString &folder) const;
    void restoreEpisodeProgress(const QSharedPointer<PlaylistItem> &playlist);
    qint64 episodePlayedAt(const QString &showLink, int index) const;
    Q_INVOKABLE void refreshAllUnwatched();
    void fetchEpisodeCount(const QString &link, const QString &providerName, int libraryType);
    bool busy() const { return m_busy; }
    void updateLocalProgress(const QString &path, const QString &folder, double progress);
    Q_INVOKABLE QVariantList watchedFilesUnder(const QString &folder) const;
    // the last days (0 for all time): totals, the day series, breakdowns and streaks
    Q_INVOKABLE QVariantMap watchStats(int days) const;
    Q_INVOKABLE QVariantList clearWatchTime();
    void addWatchTime(const QString &link, double seconds, double content, double skipped);
    Q_INVOKABLE int trashFiles(const QStringList &paths);
    void forgetLocalProgress(const QStringList &paths);

    Q_INVOKABLE bool add(const ShowData &show, int libraryType);
    Q_INVOKABLE QVariantList remove(const QString &link);
    Q_INVOKABLE int indexOf(const QString &link) const;
    Q_INVOKABLE void restoreRows(const QString &table, const QVariantList &rows);
    // the place as shows and History hold it, for a range mark's Undo to put back exactly
    Q_INVOKABLE QVariantMap placeOf(const QString &link) const;
    Q_INVOKABLE void restorePlace(const QString &link, const QVariantMap &place);
    Q_INVOKABLE void move(int from, int to);
    Q_INVOKABLE QVariantList changeLibraryType(const QString &link, int newLibraryType);
    Q_INVOKABLE void cycleDisplayLibraryType(int step = 1) {
        setDisplayLibraryType(((m_displayLibraryType + step) % (Completed + 1) + Completed + 1) % (Completed + 1));
    }

    Q_INVOKABLE void updateProgress(const QString &link, int lastWatchedIndex, double progress, double duration = 0);
    // extra says so for a download played with its show's list not loaded
    void updatePlayedProgress(const QString &link, int index, double progress, double duration = 0, bool extra = false);
    Q_INVOKABLE void markEpisodes(const QString &link, const QVariantList &indices, double progress);
    void updateShowCover(const QString &link, const QString &cover);
    void updateShowType(const QString &link, int type);
    void updateShowTitle(const QString &link, const QString &title);
    void raiseEpisodeCount(const QString &link, int total);

    Q_INVOKABLE void fetchUnwatchedEpisodes(int libraryType, bool force = false);
    void applyEpisodeCounts(const QList<QPair<QString, int>> &counts, const QHash<QString, QString> &labels = {});
    void applyAiringTimes(const QList<QPair<QString, qint64>> &times);
    Q_INVOKABLE QVariantList airingSchedule() const;

    int displayLibraryType() const { return m_displayLibraryType; }
    bool searchAllLists() const { return m_allLists; }
    void setSearchAllLists(bool on);
    Q_INVOKABLE QVariantList findShows(const QString &text, int limit = 5) const;

    Q_INVOKABLE QVariantList notifications() const;
    Q_INVOKABLE void markNotificationsSeen();
    Q_INVOKABLE void clearNotifications(qint64 upToId = -1);
    Q_INVOKABLE void removeNotification(qint64 id);
    // a toast that never got its turn on screen
    // the new entry's id, -1 when it could not be kept
    Q_INVOKABLE qint64 addMessage(const QString &header, const QString &message) {
        return addNotification(QStringLiteral("message"), header, message, {});
    }
    qint64 addNotification(const QString &kind, const QString &title, const QString &message,
                           const QString &link, const QString &provider = {});
    void notifyTrackerFailure(const QString &tracker, const QString &showLink, int episode, const QString &error);
    int unseenNotifications() const;
    void setDisplayLibraryType(int newLibraryType);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    // for MangayomiSync, which writes on this connection and then reloads what is shown
    QSqlDatabase database() const { return m_db; }
    void reloadFromStore();
    void reloadHistory();
    QSharedPointer<PlaylistItem> openList(const QString &show) const { return m_lists.value(show).toStrongRef(); }

signals:
    // marks and History, which libraryChanged leaves out
    void marksChanged();
    // a show's list is about to take its saved marks, so a sync can place what waited for it
    void progressRestoring(const QSharedPointer<PlaylistItem> &playlist);
    void fetchedAllEpCounts();
    void newEpisodesFound(const QVariantList &shows);
    void libraryTypeChanged();
    void libraryChanged();
    void displayedCountChanged();
    void searchAllListsChanged();
    void notificationsChanged();
    void syncOutboxChanged();
    void busyChanged();
    void refreshFinished(int failed);
    void historyLimitChanged();
    void watchTimeChanged();

private:
    void syncLastPlayed();
    QVariantList rowsOf(const QString &table, const QString &link = {}) const;
    static QVariantList records(QSqlQuery &query);
    void countWatch(const QString &link, double seconds, double content, double skipped, int finished, int completed);
    void initDatabase();
    bool m_maintained = false;
    void persistEpisodeCounts(const QList<QPair<QString, int>> &counts);

    void refreshDisplayCache();
    static LibraryEntry entryFromQuery(const QSqlQuery &query);
    QList<LibraryEntry> m_displayCache;

    static constexpr int kNoPendingFetch = -2;
    static constexpr qint64 kFetchDebounceMs = 60'000;

    QSqlDatabase m_db;
    int m_displayLibraryType = Watching;
    bool m_allLists = false;
    QFutureWatcher<void> m_fetchWatcher;
    int  m_pendingFetchLibraryType = kNoPendingFetch;
    bool m_pendingFetchForced = false;
    bool m_busy = false;
    bool m_userRefresh = false;
    bool m_pendingUserRefresh = false;
    int m_fetchesStarted = 0;
    void setBusy(bool busy);
    QHash<int, qint64> m_lastFetchMs;

    struct HistoryMeta { QString title, cover, provider; int total = 0; int type = 0; int ended = -1; };
    QHash<QString, HistoryMeta> m_historyMeta;
    // the show link and row last counted as finished, until an episode starts again
    QString m_finishCounted;
    // the show links and rows played below the watched mark since an episode last started
    QSet<QString> m_playedBelow;
    // the lists restored last, which name the episode a row-keyed write is about
    QHash<QString, QWeakPointer<PlaylistItem>> m_lists;
    // a removed show's place saved while its Undo waits, as updateProgress binds it
    QHash<QString, QVariantList> m_placeWhileGone;
    QSharedPointer<PlaylistItem> episodeAt(const QString &showLink, int row) const;
    QVariantList episodeKeysAt(const QString &showLink, int row) const;
    void countPlace(const QString &show, const PlaylistItem &playlist);
    HistoryModel m_history;
    HistoryFilter m_historyView;
    bool m_historyReloadQueued = false;
    double m_watchedFraction = 0.8;
    CancelToken m_cancel;
    CancelToken m_shutdown;
};

class LibraryProxyModel : public QSortFilterProxyModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Owned by Application; QML uses it for SortMode.")
    Q_PROPERTY(QString titleFilter              READ titleFilter              WRITE setTitleFilter              NOTIFY titleFilterChanged)
    Q_PROPERTY(int     typeFilter               READ typeFilter               WRITE setTypeFilter               NOTIFY typeFilterChanged)
    Q_PROPERTY(bool    hasUnwatchedEpisodesOnly READ hasUnwatchedEpisodesOnly WRITE setHasUnwatchedEpisodesOnly NOTIFY hasUnwatchedEpisodesOnlyChanged)
    Q_PROPERTY(bool    caseSensitive            READ caseSensitive            WRITE setCaseSensitive            NOTIFY caseSensitiveChanged)
    Q_PROPERTY(bool    useRegex                 READ useRegex                 WRITE setUseRegex                 NOTIFY useRegexChanged)
    Q_PROPERTY(int     sortMode                 READ sortMode                 WRITE setSortMode                 NOTIFY sortModeChanged)

public:
    enum SortMode { Manual, TitleAscending, MostUnwatched, RecentlyWatched };
    Q_ENUM(SortMode)

    explicit LibraryProxyModel(QObject *parent = nullptr);

    void setSourceModel(QAbstractItemModel *source) override;

    QString titleFilter() const { return m_titleFilter; }
    void setTitleFilter(const QString &filter);

    bool useRegex() const { return m_useRegex; }
    void setUseRegex(bool enabled);
    Q_INVOKABLE bool isValidPattern(const QString &pattern) const { return QRegularExpression(pattern).isValid(); }

    bool caseSensitive() const { return m_caseSensitive; }
    void setCaseSensitive(bool sensitive);

    int typeFilter() const { return m_typeFilter; }
    void setTypeFilter(int type);

    bool hasUnwatchedEpisodesOnly() const { return m_hasUnwatchedEpisodesOnly; }
    void setHasUnwatchedEpisodesOnly(bool enabled);

    int  sortMode() const { return m_sortMode; }
    void setSortMode(int mode);

    Q_INVOKABLE int mapToAbsoluteIndex(int proxyIndex) const {
        return mapToSource(index(proxyIndex, 0)).row();
    }

    Q_INVOKABLE QString linkAt(int row) const { return data(index(row, 0), Library::Link).toString(); }
    Q_INVOKABLE QStringList linksBetween(const QString &from, const QString &to) const;
    Q_INVOKABLE QStringList inViewOrder(const QStringList &links) const;

    void refreshFilter() {
        beginFilterChange();
        endFilterChange();
    }

signals:
    void titleFilterChanged();
    void typeFilterChanged();
    void useRegexChanged();
    void caseSensitiveChanged();
    void hasUnwatchedEpisodesOnlyChanged();
    void sortModeChanged();

protected:
    bool filterAcceptsRow(int sourceRow, const QModelIndex &sourceParent) const override;
    bool lessThan(const QModelIndex &left, const QModelIndex &right) const override;

private:
    void rebuildRegex();
    void restoreTabState();

    QString m_titleFilter;
    QRegularExpression m_titleRegex;
    bool m_useRegex                 = false;
    bool m_caseSensitive            = false;
    bool m_hasUnwatchedEpisodesOnly = false;
    bool m_restoring                = false;
    QPointer<Library> m_library;
    int  m_typeFilter               = 0;
    int  m_sortMode                 = Manual;
    QCollator m_collator;
};
