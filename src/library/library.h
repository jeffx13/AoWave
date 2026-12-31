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
    enum Role { Link = Qt::UserRole, Title, Cover, Episode, Total, ProviderName, EpisodeTitle, PlayedAt, SearchText,
                Titled, Season, Aired, EpisodeProgress, Duration, WatchState, Day, Kind, LibraryType, Still };
    struct Row {
        QString link, title, cover, provider;
        double episode = 0;
        int total = 0;
        QString episodeTitle;
        qint64 playedAt = 0;
        bool titled = false;
        qint64 aired = 0;
        double episodeProgress = 0;
        double duration = 0;          // its length in seconds; 0 when not yet seen
        // notStarted, resume, next, caughtUp (an airing show with all of it watched) or finished
        QString watchState;
        QString kind;                 // show, video or local
        int libraryType = -1;         // its library list, -1 when not in the library
        QString still;                // the episode's own picture, where the site has one
        int season = 0;               // of the episode, 0 where the site counts none
        bool operator==(const Row &) const = default;
    };

    using QAbstractListModel::QAbstractListModel;
    void setRows(QList<Row> rows);
    void removeLink(const QString &link);
    void clear();
    Q_INVOKABLE QString linkAt(int row) const;
    Q_INVOKABLE QVariantMap rowAt(int row) const;
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void countChanged();

private:
    QList<Row> m_rows;
};

inline QVariantMap rowMap(const QAbstractItemModel &model, int row) {
    QVariantMap values;
    const QHash<int, QByteArray> names = model.roleNames();
    for (auto it = names.cbegin(); it != names.cend(); ++it)
        values.insert(QString::fromLatin1(it.value()), model.data(model.index(row, 0), it.key()));
    return values;
}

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
    Q_INVOKABLE QVariantMap rowAt(int row) const { return rowMap(*this, row); }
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
    // where each row stands within its day, for a list with a day's rows side by side
    Q_INVOKABLE QList<int> places() const {
        QList<int> out;
        QString last;
        for (int row = 0; row < rowCount(); ++row) {
            const QString day = data(index(row, 0), HistoryModel::Day).toString();
            out << (row > 0 && day == last ? out.last() + 1 : 0);
            last = day;
        }
        return out;
    }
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

struct EpisodeCount {
    QString link;
    int total = -1;     // the main ones, -1 where the site was not asked; 0 is an answer
    int extras = -1;    // - -1 without the list, and newest is then empty
    // the last main one, or its label where it has one
    int newestSeason = 0;
    float newestNumber = -1;
    QString label, extraLabel;

    EpisodeCount(const QString &link, int total, const PlaylistItem *list = nullptr);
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
    int placeSeason = 0;
    double progress = 0.0;
    int totalEpisodes = 0;
    int placeCount = -1;  // main episodes up to the place; -1 until the list is seen
    int showType = 0;
    qint64 lastPlayed = 0;   // 0 when never played, which sorts last
    bool valid = false;

    ShowData show(Provider *from) const { return {title, link, cover, from, {}, showType}; }

    ShowData::WatchState watchState() const {
        ShowData::WatchState watch;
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
    // History's rows of up to four shows with something left to watch, for Browse's top
    Q_PROPERTY(QVariantList ongoing READ ongoing NOTIFY ongoingChanged)
    Q_PROPERTY(int displayedCount READ rowCount NOTIFY displayedCountChanged)
    // episodes left to watch of the shows listed, as far as their sites count them
    Q_PROPERTY(int displayedUnwatched READ displayedUnwatched NOTIFY displayedUnwatchedChanged)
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
    void finish();

    void maintain();

    Q_INVOKABLE int  count(int libraryType = -1) const;
    Q_INVOKABLE int  libraryTypeOf(const QString &link) const;
    bool linkExists(const QString &link) const;

    LibraryEntry entryAt(int index) const;
    Q_INVOKABLE LibraryEntry entryForLink(const QString &link) const;

    // keepProgress false when the place moves to another episode than the one it was on
    bool migrate(const QString &oldLink, const QString &newLink, const QString &title,
                 const QString &cover, const QString &provider, int showType,
                 int lastWatchedIndex, int totalEpisodes, bool keepProgress = true, const PlaylistItem *list = nullptr);

    HistoryModel *historyModel() { return &m_history; }
    HistoryFilter *historyView() { return &m_historyView; }
    QVariantList ongoing() const;
    Q_INVOKABLE QVariantList clearHistory();
    Q_INVOKABLE QVariantList removeFromHistory(const QStringList &links);
    // delete rows rather than hide them; ids are links or paths, before is seconds, neither is all
    QVariantMap dropHistory(const QStringList &ids = {}, qint64 before = 0);
    QVariantMap dropWatchTime(const QStringList &links = {}, const QString &beforeDay = {});
    // a show's place, marks, History and statistics; its list and tracker links stay
    QVariantMap dropShow(const QString &asked);
    void putBack(const QVariantMap &dropped);
    // after the store was written from outside
    void rereadAll();
    QString titleOf(const QString &link) const;
    // without a mark only what names the episode is written; the link it goes by, empty when it failed
    QString saveEpisode(const QString &show, int row, std::optional<double> mark, double seconds = 0, const PlaylistItem *item = nullptr,
                        const QString &known = {});
    // fills in what the store lacks of a show something is kept about
    void nameShow(const QString &link, const QString &title, const QString &provider = {}, const QString &cover = {}, int type = 0);
    int historyLimit() const;
    // drops the shows past the new limit and returns their rows for Undo
    Q_INVOKABLE QVariantList setHistoryLimit(int limit);

    struct SyncState {
        double basePos = 0;
        double pushedPos = 0;
        bool   valid = false;
    };
    // one of a show's entries on a tracker, and what its site said of it last
    struct TrackerRow {
        QString remoteId, title, status;
        // its first episode, by the show's own count through all seasons
        int begins = 1;
        int progress = 0, total = 0;
        double score = 0;
        // the tracker the link came from, empty for one found by name or picked by hand
        QString via;
        QString malId;
        // what was linked by itself beside it was taken back, so nothing is again
        bool alone = false;
        // 0 while the site was not asked yet
        qint64 readAt = 0;
        // its last episode, 0 while nobody knows how many it has
        int ends() const { return total > 0 ? begins + total - 1 : 0; }
        bool operator==(const TrackerRow &) const = default;
    };
    // of a finished download, 0 where its site tells no seasons apart
    int downloadedSeason(const QString &showLink, const QString &episodeLink) const;
    // in the order they begin; empty too for a show unlinked by hand
    QList<TrackerRow> trackerRows(const QString &showLink, const QString &service) const;
    bool trackerUnlinked(const QString &showLink, const QString &service) const;
    void setTrackerRows(const QString &showLink, const QString &service, const QList<TrackerRow> &rows, bool unlinked = false);
    Q_INVOKABLE int linkedShows(const QString &service) const;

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
    // the library's entry, else History's, with the loaded list's cover for a show not played yet
    Q_INVOKABLE LibraryEntry savedEntry(const QString &asked) const {
        const QString link = rowLink(asked);
        LibraryEntry entry = entryForLink(link);
        if (!entry.valid) entry = historyEntry(link);
        if (entry.cover.isEmpty()) entry.cover = m_historyMeta.value(link).cover;
        return entry;
    }

    // ShowData::ShowType, also of a show only the player knows
    int showType(const QString &link) const {
        const int type = savedEntry(link).showType;
        return type ? type : m_historyMeta.value(rowLink(link)).type;
    }

    void relink(const QString &asked, const QString &link);

    QList<QPair<QString, double>> localFolderProgress(const QString &folder) const;
    void restoreEpisodeProgress(const QSharedPointer<PlaylistItem> &playlist);
    // from 0 to 1, or -1 where it was never watched
    double episodeProgress(const QString &showLink, const QString &episodeLink, int index) const;
    // as PlaylistItem::mark gives it, below zero for one that does not count
    double storedMark(const QString &showLink, const QString &episodeLink, int index) const;
    // for a show with no open list; onward lets the place follow; false if the link is unknown
    bool markOne(const QString &link, int row, bool extra, bool watched, bool onward);
    // only lists the show links to check; empty checks all
    Q_INVOKABLE void refreshAllUnwatched(const QStringList &only = {});
    void fetchEpisodeCount(const QString &link, const QString &providerName, int libraryType);
    bool busy() const { return m_busy; }
    void updateLocalProgress(const QString &path, const QString &folder, double mark, double duration = 0);
    // skips the playing file unless it has reached the mark again
    Q_INVOKABLE QVariantList watchedFilesUnder(const QString &folder, const QString &playing = {}) const;
    // days counts back from today, 0 is all time
    Q_INVOKABLE QVariantMap watchStats(int days) const;
    // empty until all is watched; seen holds when each row was watched
    Q_INVOKABLE QVariantMap finishedShow(const QString &link) const;
    void addWatchTime(const QString &link, double seconds, double content, double skipped);
    // quiet leaves out the warning about files still in use
    Q_INVOKABLE int trashFiles(const QStringList &paths, bool quiet = false);
    void forgetLocalProgress(const QStringList &paths);

    Q_INVOKABLE bool add(const ShowData &show, int libraryType);
    QVariantList remove(const QString &link);
    // one write and one signal for all of them
    Q_INVOKABLE QVariantList remove(const QStringList &links);
    Q_INVOKABLE int indexOf(const QString &link) const;
    Q_INVOKABLE void restoreRows(const QString &table, const QVariantList &rows);
    // for a range mark's Undo to put back exactly
    Q_INVOKABLE QVariantMap placeOf(const QString &link) const;
    Q_INVOKABLE void restorePlace(const QString &link, const QVariantMap &place);
    // within the show's own list, whichever is open, so an Undo still finds it
    Q_INVOKABLE void move(const QString &link, int to);
    QVariantList changeLibraryType(const QString &link, int newLibraryType);
    Q_INVOKABLE QVariantList changeLibraryType(const QStringList &links, int newLibraryType);
    Q_INVOKABLE void cycleDisplayLibraryType(int step = 1) {
        static const QList<int> order{Watching, Planned, Paused, Completed, Dropped};
        setDisplayLibraryType(order.at(((order.indexOf(m_displayLibraryType) + step) % 5 + 5) % 5));
    }

    Q_INVOKABLE void updateProgress(const QString &link, int lastWatchedIndex, double progress, double duration = 0);
    // extra is told here for a download whose show's list is not loaded
    void updatePlayedProgress(const QString &link, int index, double progress, double duration = 0, bool extra = false);
    // below zero for one unmarked before the place (PlaylistItem::mark)
    Q_INVOKABLE void markEpisodes(const QString &link, const QVariantList &indices, double progress);
    // undoes what passedOver told, so each is unwatched again where it was left
    Q_INVOKABLE void unmarkPassedOver(const QString &link, const QVariantList &rows);
    void updateShowCover(const QString &link, const QString &cover);
    void updateShowType(const QString &link, int type);
    void updateShowTitle(const QString &link, const QString &title);
    void raiseEpisodeCount(const QString &link, int total, const PlaylistItem *list = nullptr);

    Q_INVOKABLE void fetchUnwatchedEpisodes(int libraryType, bool force = false);
    // news tells of what came on, which a show's first count is not
    void applyEpisodeCounts(const QList<EpisodeCount> &counts, bool news = true);
    void applyAiringTimes(const QList<QPair<QString, qint64>> &times);
    Q_INVOKABLE QVariantList airingSchedule() const;

    int displayLibraryType() const { return m_displayLibraryType; }
    bool searchAllLists() const { return m_allLists; }
    void setSearchAllLists(bool on);
    Q_INVOKABLE QVariantList findShows(const QString &text, int limit = 5) const;

    Q_INVOKABLE QVariantList notifications() const;
    // the shows whose new episodes the bell tells of and that were not played since
    Q_INVOKABLE QStringList freshShows() const;
    Q_INVOKABLE void markNotificationsSeen();
    // the rows it cleared, for restoreNotifications
    Q_INVOKABLE QVariantList clearNotifications(qint64 upToId = -1);
    Q_INVOKABLE void restoreNotifications(const QVariantList &rows);
    Q_INVOKABLE void removeNotification(qint64 id);
    // keeps a toast that never got on screen; returns the new id, -1 when that failed
    Q_INVOKABLE qint64 addMessage(const QString &header, const QString &message) {
        return addNotification(QStringLiteral("message"), header, message, {});
    }
    qint64 addNotification(const QString &kind, const QString &title, const QString &message,
                           const QString &link, const QString &provider = {});
    void notifyTrackerFailure(const QString &tracker, const QString &showLink, int episode, const QString &error);
    // the downloads of a show share one line until it is read; show is empty for a pasted link's
    void notifyDownloaded(const QString &path, const QString &title, const QString &show);
    void rereadLists(const QStringList &shows);
    int unseenNotifications() const;
    void setDisplayLibraryType(int newLibraryType);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    int displayedUnwatched() const;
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
    void listReread(const QString &show);
    // a show's list is about to take its saved marks, so a sync can place what waited for it
    void progressRestoring(const QSharedPointer<PlaylistItem> &playlist);
    void downloadsRelinked(const QString &showLink);
    void fetchedAllEpCounts();
    void newEpisodesFound(const QVariantList &shows);
    // the ones before an episode jumped to, once it is watched and they count as well
    void passedOver(const QString &link, const QVariantList &rows);
    void libraryTypeChanged();
    void libraryChanged();
    void displayedCountChanged();
    void displayedUnwatchedChanged();
    void searchAllListsChanged();
    void notificationsChanged();
    void syncOutboxChanged();
    void busyChanged();
    void refreshFinished(int failed);
    void historyLimitChanged();
    void ongoingChanged();
    void watchTimeChanged();

private:
    void syncLastPlayed();
    QVariantList rowsWhere(const QString &table, const QString &which, const QVariantList &binds = {}) const;
    bool dropRows(QVariantMap &dropped, const char *table, const QString &where, const QVariantList &binds = {});
    bool finishDrop(QVariantMap &dropped, bool ok);
    void reread(const QVariantMap &rows);
    struct Arrived { qint64 id = -1; int files = 0; };
    QHash<QString, Arrived> m_arrived;  // the bell's lines on downloads since the start, by folder
    QString rowLink(const QString &link) const;
    QVariantList removeRow(const QString &link);
    QVariantList inOneGo(const QStringList &links, const std::function<QVariantList(const QString &)> &change);
    static QVariantList records(QSqlQuery &query);
    void countWatch(const QString &link, double seconds, double content, double skipped, int finished, int completed);
    void initDatabase();
    bool m_maintained = false;
    void persistEpisodeCounts(const QList<EpisodeCount> &counts);
    void recountPlace(const QString &link, const QSharedPointer<PlaylistItem> &list);
    void setPassedOver(const QString &link, PlaylistItem &list, const QVariantList &rows, bool watched);

    void refreshDisplayCache();
    static LibraryEntry entryFromQuery(const QSqlQuery &query);
    QList<LibraryEntry> m_displayCache;

    static constexpr qint64 kFetchDebounceMs = 60'000;

    QSqlDatabase m_db;
    int m_displayLibraryType = Watching;
    bool m_allLists = false, m_gathering = false;
    QFutureWatcher<void> m_fetchWatcher;
    int m_fetchingType = -1;
    struct WaitingFetch { int type; bool forced; };
    QList<WaitingFetch> m_waitingFetches;
    bool m_busy = false;
    bool m_userRefresh = false;
    bool m_pendingUserRefresh = false;
    int m_fetchesStarted = 0;
    QStringList m_refreshOnly;
    void setBusy(bool busy);
    void tellMissed(const QStringList &links, const QStringList &titles);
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
    QSharedPointer<PlaylistItem> episodeAt(const QString &showLink, int row) const;
    QString episodeLinkAt(const QString &show, int row) const;
    std::optional<double> markOf(const QString &showLink, const QString &episodeLink, int index) const;
    LibraryEntry entryWhere(const QString &link, const char *which) const;
    LibraryEntry knownEntry(const QString &link) const;
    int libraryTypeIn(const QString &link) const;
    bool describe(const QString &link, const char *column, const QVariant &value);
    void refreshEntry(const QString &link);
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
