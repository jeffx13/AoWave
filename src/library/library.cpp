#include "library/library.h"
#include "library/store.h"
#include "providers/providerlist.h"
#include "providers/provider.h"
#include "net/client.h"
#include "app/mainwindow.h"
#include "app/async.h"
#include "app/logger.h"
#include "app/settings.h"
#include "app/exception.h"
#include <QSqlRecord>
#include <QDir>
#include <QFileInfo>
#include <QCoreApplication>
#include <QVariant>
#include <QDateTime>
#include <QMutex>
#include <QSet>
#include <QThreadPool>
#include <algorithm>
#include <QRegularExpression>
#include <cmath>
#include <optional>

static const QString kConnectionName = QStringLiteral("library");

static const QString kTabKey = QStringLiteral("library/tab");
static QString tabKey(const char *what, int tab) { return QStringLiteral("library/%1%2").arg(QLatin1String(what)).arg(tab); }

static QString shownCover(const QString &provider, const QString &cover) {
    const Provider *source = ProviderList::byName(provider);
    return source ? source->listCover(cover) : cover;
}

void HistoryModel::setRows(QList<Row> rows) {
    bool sameShape = rows.size() == m_rows.size();
    for (qsizetype i = 0; sameShape && i < rows.size(); ++i)
        sameShape = rows[i].link == m_rows[i].link;
    if (!sameShape) {
        beginResetModel();
        m_rows = std::move(rows);
        endResetModel();
        emit countChanged();
        return;
    }
    for (qsizetype i = 0; i < rows.size(); ++i) {
        if (rows[i] == m_rows[i]) continue;
        m_rows[i] = rows[i];
        emit dataChanged(index(int(i)), index(int(i)));
    }
}

void HistoryModel::removeLink(const QString &link) {
    for (qsizetype i = 0; i < m_rows.size(); ++i) {
        if (m_rows[i].link != link) continue;
        beginRemoveRows({}, int(i), int(i));
        m_rows.removeAt(i);
        endRemoveRows();
        emit countChanged();
        return;
    }
}

void HistoryModel::clear() {
    if (m_rows.isEmpty()) return;
    beginResetModel();
    m_rows.clear();
    endResetModel();
    emit countChanged();
}

QString HistoryModel::linkAt(int row) const {
    return row >= 0 && row < m_rows.size() ? m_rows[row].link : QString();
}

int HistoryModel::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant HistoryModel::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const Row &row = m_rows[index.row()];
    switch (role) {
    case Link: return row.link;
    case Title: return row.title;
    case Cover: return shownCover(row.provider, row.cover);
    case Episode: return row.episode;
    case Total: return row.total;
    case Progress: return row.progress;
    case ProviderName: return row.provider;
    case EpisodeTitle: return row.episodeTitle;
    case PlayedAt: return row.playedAt;
    case SearchText: return Hans::fold(row.title + QLatin1Char('\n') + row.episodeTitle);
    case Titled: return row.titled;
    case Aired: return row.aired;
    case EpisodeProgress: return row.episodeProgress;
    case Duration: return row.duration;
    case WatchState: return row.watchState;
    case Day: return QDateTime::fromSecsSinceEpoch(row.playedAt).date().toString(Qt::ISODate);
    case NextNumber: return row.nextNumber;
    case Kind: return row.kind;
    case LibraryType: return row.libraryType;
    }
    return {};
}

QHash<int, QByteArray> HistoryModel::roleNames() const {
    return {{Link, "link"}, {Title, "title"}, {Cover, "cover"},
            {Episode, "episode"}, {Total, "total"}, {Progress, "progress"}, {ProviderName, "provider"},
            {EpisodeTitle, "episodeTitle"}, {PlayedAt, "playedAt"}, {Titled, "titled"}, {Aired, "aired"},
            {EpisodeProgress, "episodeProgress"}, {Duration, "duration"}, {WatchState, "watchState"}, {Day, "day"},
            {NextNumber, "nextNumber"}, {Kind, "kind"}, {LibraryType, "libraryType"}};
}

// pasted links and a site's single videos are videos, a folder is local
static QString historyKind(const QString &link, const QString &provider, int showType) {
    if (provider.isEmpty())
        return link == QLatin1String("videos") || link.startsWith(QLatin1String("paste/")) ? QStringLiteral("video")
                                                                                          : QStringLiteral("local");
    return showType == ShowData::Video ? QStringLiteral("video") : QStringLiteral("show");
}

namespace {

double progressFraction(double value) {
    return std::isfinite(value) ? std::clamp(value, 0.0, 1.0) : 0.0;
}

double progressPercentage(double value) { return progressFraction(value) * 100.0; }
double progressFromPercentage(double value) { return progressFraction(value / 100.0); }

// the saved place's episode link and "season:number", which find it again in a list the site changed
QString placeColumns(const char *table) {
    return QStringLiteral(", IFNULL((SELECT episode_link FROM episode_progress WHERE show_link = %1.link "
                          "AND episode_index = %1.last_watched_index), ''), "
                          "IFNULL((SELECT episode_number FROM episode_progress WHERE show_link = %1.link "
                          "AND episode_index = %1.last_watched_index), '') ").arg(QLatin1String(table));
}

// History names the episode as its list does: by number, or a titled one by its label and day
QVariant historyNumber(const PlaylistItem *episode) {
    return !episode || (!episode->titled && episode->number < 0) ? QVariant() : episode->titled ? -1.0 : double(episode->number);
}

double placeNumber(const QVariant &seasonNumber) {
    const QString text = seasonNumber.toString();
    return text.contains(QLatin1Char(':')) ? text.section(QLatin1Char(':'), 1).toDouble() : -1;
}

QString selectEntries(const char *whereClause) {
    return QLatin1String("SELECT link, title, cover, provider, library_type, last_watched_index, "
                         "total_episodes, show_type, progress, "
                         "IFNULL((SELECT last_played_at FROM history WHERE history.link = shows.link), 0)")
           + placeColumns("shows") + QLatin1String(", place_count FROM shows ") + QLatin1String(whereClause);
}

// unwatched counts and History's progress count main episodes, not rows
int placeThrough(int placeCount, int lastWatchedIndex) {
    return placeCount >= 0 ? placeCount : lastWatchedIndex + 1;
}

using Store::prepared;

// a write that does not know the episode keeps the link and number saved with its row
const char kSaveEpisode[] =
    "INSERT INTO episode_progress(show_link,episode_index,progress,episode_link,episode_number) "
    "VALUES(?,?,?,IFNULL(?, ''),IFNULL(?, '')) ON CONFLICT(show_link,episode_index) DO UPDATE SET "
    "progress=excluded.progress, "
    "episode_link=CASE WHEN excluded.episode_link <> '' THEN excluded.episode_link ELSE episode_link END, "
    "episode_number=CASE WHEN excluded.episode_link <> '' THEN excluded.episode_number ELSE episode_number END";

// counting, a migration and an Undo all add to an hour's row rather than replace it
const char kAddWatchTime[] =
    " ON CONFLICT(day, hour, show_link) DO UPDATE SET "
    "title = CASE WHEN excluded.title <> '' THEN excluded.title ELSE title END, "
    "provider = CASE WHEN excluded.provider <> '' THEN excluded.provider ELSE provider END, "
    "show_type = CASE WHEN excluded.show_type <> 0 THEN excluded.show_type ELSE show_type END, "
    "seconds = seconds + excluded.seconds, content_seconds = content_seconds + excluded.content_seconds, "
    "skipped_seconds = skipped_seconds + excluded.skipped_seconds, finished = finished + excluded.finished, "
    "completed = MAX(completed, excluded.completed)";

// pasted links ("videos", "paste/<site>") lack a provider too, yet are no local files
const char kLocalRow[] = "(provider = '' AND show_link NOT LIKE 'http%' AND show_link <> 'videos' "
                         "AND show_link NOT LIKE 'paste/%')";

bool runQuery(QSqlQuery &query, const char *what) {
    if (query.exec()) return true;
    logError() << "Library" << what << query.lastError().text();
    return false;
}

QVariant firstValue(const QSqlDatabase &db, const QString &sql, const QVariantList &binds = {}) {
    QSqlQuery query = prepared(db, sql, binds);
    return (query.exec() && query.next()) ? query.value(0) : QVariant();
}

// -1 when the next episode not watched yet is titled, null when none is left
QVariant nextNumber(const PlaylistItem *list, int row, double watched) {
    const auto item = list ? list->at(list->nextUnwatched(row, watched)) : nullptr;
    return !item ? QVariant() : QVariant(item->titled ? -1.0 : double(item->number));
}

// a streak counts days with this much watched
constexpr double kStreakSeconds = 10 * 60;

}

Library::Library(QObject *parent)
    : QAbstractListModel(parent)
{
    m_displayLibraryType = qBound<int>(Watching, Settings::instance().value(kTabKey, int(Watching)).toInt(), Completed);
    m_historyView.setSourceModel(&m_history);
    for (auto signal : {&QAbstractItemModel::rowsInserted, &QAbstractItemModel::rowsRemoved})
        connect(this, signal, this, &Library::displayedCountChanged);
    connect(this, &QAbstractItemModel::modelReset, this, &Library::displayedCountChanged);
    initDatabase();
    refreshDisplayCache();
    m_watchedFraction = Settings::instance().watchedFraction();
    reloadHistory();
    // History's list chips follow the library; one reload for a burst of changes
    connect(this, &Library::libraryChanged, this, [this] {
        if (std::exchange(m_historyReloadQueued, true)) return;
        QMetaObject::invokeMethod(this, [this] {
            m_historyReloadQueued = false;
            reloadHistory();
        }, Qt::QueuedConnection);
    });
    connect(&Settings::instance(), &Settings::watchedPercentChanged, this, [this]() {
        m_watchedFraction = Settings::instance().watchedFraction();
        if (!m_displayCache.isEmpty())
            emit dataChanged(index(0), index(m_displayCache.size() - 1));
        reloadHistory();
    });
    connect(&m_fetchWatcher, &QFutureWatcher<void>::finished, this, [this]() {
        if (m_pendingFetchLibraryType >= -1) {
            int lt = m_pendingFetchLibraryType;
            bool forced = m_pendingFetchForced;
            m_pendingFetchLibraryType = kNoPendingFetch;
            m_pendingFetchForced = false;
            m_userRefresh = std::exchange(m_pendingUserRefresh, false);
            const int started = m_fetchesStarted;
            fetchUnwatchedEpisodes(lt, forced);
            if (m_fetchesStarted != started) return;
        }
        if (!m_fetchWatcher.isRunning()) {
            setBusy(false);
            m_userRefresh = false;
        }
    });
}

int Library::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_displayCache.size();
}

QVariant Library::data(const QModelIndex &index, int role) const {
    if (index.row() < 0 || index.row() >= m_displayCache.size()) return {};
    const LibraryEntry &e = m_displayCache[index.row()];
    switch (role) {
    case Role::Title: return e.title;
    case Role::Cover: return shownCover(e.provider, e.cover);
    case Role::UnwatchedEpisodes: {
        if (e.totalEpisodes <= 0) return -1;
        int unwatched = e.totalEpisodes - placeThrough(e.placeCount, e.lastWatchedIndex);
        if (e.lastWatchedIndex >= 0 && e.progress < m_watchedFraction)
            unwatched += 1;
        return qMax(0, unwatched);
    }
    case Role::ShowType: return e.showType;
    case Role::ProviderName: return e.provider;
    case Role::Type: return e.libraryType;
    case Role::TotalEpisodes: return e.totalEpisodes;
    case Role::Link: return e.link;
    case Role::LastPlayed: return e.lastPlayed;
    default: return {};
    }
}

QHash<int, QByteArray> Library::roleNames() const {
    return {
        {Role::Title, "title"}, {Role::Cover, "cover"},
        {Role::UnwatchedEpisodes, "unwatchedEpisodes"}, {Role::ShowType, "type"},
        {Role::ProviderName, "provider"}, {Role::Type, "libraryType"},
        {Role::TotalEpisodes, "totalEpisodes"}, {Role::Link, "link"},
    };
}

static QThreadPool &countPool();

Library::~Library() {
    disconnect(&m_fetchWatcher, nullptr, this, nullptr);
    m_cancel.cancel();
    m_shutdown.cancel();
    waitFor(m_fetchWatcher, "Library episode-count fetch");
    countPool().waitForDone();
    m_db.close();
    m_db = QSqlDatabase();
    QSqlDatabase::removeDatabase(kConnectionName);
}

void Library::initDatabase() {
    QString err;
    m_db = Store::open(kConnectionName, &err);
    Log::mark("db-open");
    if (!m_db.isOpen()) {
        QMetaObject::invokeMethod(qApp, [err]() {
            MainWindow::instance().reportError(tr("Could not open the library database:\n%1\nYour library and history "
                                                "will not be saved this session.").arg(err),
                                             tr("Library"));
        }, Qt::QueuedConnection);
    }
}

void Library::maintain() {
    if (std::exchange(m_maintained, true)) return;
    Store::prune(m_db);
    Log::mark("db-prune");
}

LibraryEntry Library::entryFromQuery(const QSqlQuery &query) {
    LibraryEntry entry;
    entry.link             = query.value(0).toString();
    entry.title            = query.value(1).toString();
    entry.cover            = query.value(2).toString();
    entry.provider         = query.value(3).toString();
    entry.libraryType      = query.value(4).toInt();
    entry.lastWatchedIndex = query.value(5).toInt();
    entry.totalEpisodes    = query.value(6).toInt();
    entry.showType         = query.value(7).toInt();
    entry.progress         = progressFromPercentage(query.value(8).toDouble());
    entry.lastPlayed       = query.value(9).toLongLong();
    entry.lastWatchedLink  = query.value(10).toString();
    entry.placeNumber      = placeNumber(query.value(11));
    entry.placeCount       = query.value(12).toInt();
    entry.valid            = true;
    return entry;
}

QVariantList Library::findShows(const QString &text, int limit) const {
    const QString needle = Hans::fold(text.trimmed());
    if (needle.isEmpty()) return {};
    // matched here rather than by LIKE, so either script finds a title
    QSqlQuery query = prepared(m_db, R"(
        SELECT title, link, provider, library_type FROM shows
        UNION ALL
        SELECT title, link, provider, -1 FROM history WHERE hidden = 0 AND link NOT IN (SELECT link FROM shows))", {});
    struct Match { qsizetype at; QString title; QVariantMap row; };
    QList<Match> matches;
    if (!runQuery(query, "Failed to find shows:")) return {};
    while (query.next()) {
        const QString title = query.value(0).toString();
        if (const qsizetype at = Hans::fold(title).indexOf(needle, 0, Qt::CaseInsensitive); at >= 0)
            matches.append({at, title, QVariantMap{{"title", title}, {"link", query.value(1)},
                                                   {"provider", query.value(2)}, {"libraryType", query.value(3)}}});
    }
    std::stable_sort(matches.begin(), matches.end(), [](const Match &a, const Match &b) {
        return a.at != b.at ? a.at < b.at : a.title < b.title;
    });
    QVariantList found;
    for (const Match &match : std::as_const(matches)) {
        if (found.size() >= limit) break;
        found.append(match.row);
    }
    return found;
}

QVariantList Library::notifications() const {
    QSqlQuery query = prepared(m_db, "SELECT id, kind, title, message, link, provider, at, seen "
                                     "FROM notifications ORDER BY id DESC");
    QVariantList list;
    if (!runQuery(query, "Failed to read notifications:")) return list;
    while (query.next())
        list.append(QVariantMap{{"id", query.value(0)}, {"kind", query.value(1)}, {"title", query.value(2)},
                                {"message", query.value(3)}, {"link", query.value(4)}, {"provider", query.value(5)},
                                {"at", query.value(6)}, {"seen", query.value(7).toBool()}});
    return list;
}

qint64 Library::addNotification(const QString &kind, const QString &title, const QString &message,
                                const QString &link, const QString &provider) {
    QSqlQuery insert = prepared(m_db, "INSERT INTO notifications (kind, title, message, link, provider, at) "
                                      "VALUES (?, ?, ?, ?, ?, ?)",
                                {kind, title, message, link, provider, QDateTime::currentSecsSinceEpoch()});
    if (!runQuery(insert, "Failed to add a notification:")) return -1;
    const qint64 id = insert.lastInsertId().toLongLong();
    QSqlQuery prune = prepared(m_db, "DELETE FROM notifications WHERE id NOT IN "
                                     "(SELECT id FROM notifications ORDER BY id DESC LIMIT 100)");
    runQuery(prune, "Failed to prune notifications:");
    emit notificationsChanged();
    return id;
}

void Library::notifyTrackerFailure(const QString &tracker, const QString &showLink, int episode,
                                   const QString &error) {
    const LibraryEntry entry = savedEntry(showLink);
    const QString message = tr("Could not update %1 to episode %2: %3");
    // the newest failure takes the place of the unread ones before it, since offline every episode fails
    QSqlQuery older = prepared(m_db, "DELETE FROM notifications WHERE kind = 'tracker' AND seen = 0 AND link = ? "
                                     "AND message LIKE ?",
                               {showLink, message.arg(tracker, QStringLiteral("%"), QStringLiteral("%"))});
    runQuery(older, "Failed to replace a tracker notification:");
    addNotification(QStringLiteral("tracker"), entry.valid ? entry.title : tracker,
                    message.arg(tracker, QString::number(episode), error), showLink,
                    entry.valid ? entry.provider : QString());
}

int Library::unseenNotifications() const {
    return firstValue(m_db, "SELECT COUNT(*) FROM notifications WHERE seen = 0").toInt();
}

void Library::markNotificationsSeen() {
    if (unseenNotifications() == 0) return;
    QSqlQuery update = prepared(m_db, "UPDATE notifications SET seen = 1 WHERE seen = 0");
    if (runQuery(update, "Failed to mark notifications seen:")) emit notificationsChanged();
}

void Library::clearNotifications(qint64 upToId) {
    QSqlQuery clear = prepared(m_db, "DELETE FROM notifications WHERE ? < 0 OR id <= ?", {upToId, upToId});
    if (runQuery(clear, "Failed to clear notifications:")) emit notificationsChanged();
}

void Library::removeNotification(qint64 id) {
    QSqlQuery remove = prepared(m_db, "DELETE FROM notifications WHERE id = ?", {id});
    if (runQuery(remove, "Failed to remove a notification:")) emit notificationsChanged();
}

void Library::setSearchAllLists(bool on) {
    if (m_allLists == on) return;
    m_allLists = on;
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit displayedCountChanged();
    emit searchAllListsChanged();
}

void Library::refreshDisplayCache() {
    m_displayCache.clear();
    QSqlQuery query = m_allLists ? prepared(m_db, selectEntries("ORDER BY library_type, sort_order"))
                                 : prepared(m_db, selectEntries("WHERE library_type = ? ORDER BY sort_order"),
                                            {m_displayLibraryType});
    if (!runQuery(query, "Failed to load display cache:")) return;
    while (query.next())
        m_displayCache.push_back(entryFromQuery(query));
}

LibraryEntry Library::entryForLink(const QString &link) const {
    QSqlQuery query = prepared(m_db, selectEntries("WHERE link = ?"), {link});
    if (query.exec() && query.next())
        return entryFromQuery(query);
    return {};
}

bool Library::migrate(const QString &oldLink, const QString &newLink, const QString &title,
                             const QString &cover, const QString &provider, int showType,
                             int lastWatchedIndex, int totalEpisodes, bool keepProgress) {
    if (oldLink.isEmpty() || newLink.isEmpty()) return false;
    if (newLink != oldLink && linkExists(newLink)) return false;

    if (!m_db.transaction()) return false;
    QSqlQuery shows = prepared(m_db, "UPDATE shows SET link=?, title=?, cover=?, provider=?, show_type=?, "
                                     "last_watched_index=?, total_episodes=?, place_count=-1, "
                                     "progress=CASE WHEN ? THEN progress ELSE 0 END WHERE link=?",
                               {newLink, title, cover, provider, showType,
                                lastWatchedIndex, totalEpisodes, keepProgress, oldLink});
    if (!shows.exec() || shows.numRowsAffected() == 0) { m_db.rollback(); return false; }

    if (newLink != oldLink) {
        // a row taken out of History never replaces one still in it
        QSqlQuery dropHidden = prepared(m_db, "DELETE FROM history WHERE link = ? AND hidden = 1 AND EXISTS "
                                              "(SELECT 1 FROM history WHERE link = ? AND hidden = 0)", {oldLink, newLink});
        // only when the old row is there to take its place
        QSqlQuery dropStale = prepared(m_db, "DELETE FROM history WHERE link = ? AND EXISTS "
                                             "(SELECT 1 FROM history WHERE link = ?)", {newLink, oldLink});
        if (!dropHidden.exec() || !dropStale.exec()) { m_db.rollback(); return false; }
    }

    QSqlQuery history = prepared(m_db, "UPDATE history SET link=?, title=?, cover=?, provider=?, "
                                       "last_watched_index=?, total_episodes=?, place_count=-1, episode_number=NULL, "
                                       "episode_title='', duration=0, next_number=NULL, episode_aired=0, "
                                       "progress=CASE WHEN ? THEN progress ELSE 0 END WHERE link=?",
                                 {newLink, title, cover, provider,
                                  lastWatchedIndex, totalEpisodes, keepProgress, oldLink});
    if (!history.exec()) { m_db.rollback(); return false; }
    QSqlQuery trackers = prepared(m_db, "UPDATE OR REPLACE tracker_links SET show_link = ? WHERE show_link = ?", {newLink, oldLink});
    if (!trackers.exec()) { m_db.rollback(); return false; }
    QSqlQuery airing = prepared(m_db, "UPDATE OR REPLACE airing SET link = ? WHERE link = ?", {newLink, oldLink});
    if (!airing.exec()) { m_db.rollback(); return false; }
    if (newLink != oldLink) {
        QSqlQuery watched = prepared(m_db, QLatin1String(
            "INSERT INTO watch_time (day, hour, show_link, title, provider, show_type, seconds, content_seconds, "
            "skipped_seconds, finished, completed) SELECT day, hour, ?, title, provider, show_type, seconds, "
            "content_seconds, skipped_seconds, finished, completed FROM watch_time WHERE show_link = ?")
            + QLatin1String(kAddWatchTime), {newLink, oldLink});
        QSqlQuery dropWatched = prepared(m_db, "DELETE FROM watch_time WHERE show_link = ?", {oldLink});
        if (!watched.exec() || !dropWatched.exec()) { m_db.rollback(); return false; }
    }
    if (!m_db.commit()) { m_db.rollback(); return false; }

    // a queued copy plays on under the new link before anything loads it again
    if (newLink != oldLink && m_historyMeta.contains(oldLink))
        m_historyMeta.insert(newLink, {title, cover, provider, totalEpisodes, showType, m_historyMeta.take(oldLink).ended});
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit libraryChanged();
    reloadHistory();
    return true;
}

QVariantMap Library::trackerLink(const QString &showLink, const QString &service) const {
    QSqlQuery query = prepared(m_db, "SELECT remote_id, status, score, progress, via "
                                     "FROM tracker_links WHERE show_link = ? AND service = ?",
                               {showLink, service});
    if (!query.exec() || !query.next()) return {{"valid", false}};
    return {{"valid", true}, {"remoteId", query.value(0).toString()},
            {"status", query.value(1).toString()}, {"score", query.value(2).toDouble()},
            {"progress", query.value(3).toInt()}, {"via", query.value(4).toString()}};
}

// with no link yet, or one taken from AniList that AniList has since moved off; never over an unlink
bool Library::takesIdMal(const QString &showLink, const QString &malId) const {
    static const QString mal = QStringLiteral("MyAnimeList");
    if (malId.isEmpty() || trackerUnlinked(showLink, mal)) return false;
    const QVariantMap link = trackerLink(showLink, mal);
    return !link.value("valid").toBool()
           || (link.value("via").toString() == QLatin1String("AniList") && link.value("remoteId").toString() != malId);
}

void Library::setTrackerLink(const QString &showLink, const QString &service,
                             const QString &remoteId, const QString &status,
                             double score, int progress, const QString &via) {
    // the same entry keeps where its link came from; another one takes via
    QSqlQuery query = prepared(m_db,
        "INSERT INTO tracker_links (show_link, service, remote_id, status, score, progress, updated_at, via) "
        "VALUES (?,?,?,?,?,?,?,IFNULL(?, '')) ON CONFLICT(show_link, service) DO UPDATE SET "
        "via=CASE WHEN tracker_links.remote_id = excluded.remote_id THEN tracker_links.via ELSE excluded.via END, "
        "remote_id=excluded.remote_id, status=excluded.status, score=excluded.score, "
        "progress=excluded.progress, updated_at=excluded.updated_at",
        {showLink, service, remoteId, status, score, progress, QDateTime::currentSecsSinceEpoch(), via});
    if (!query.exec()) logWarn() << "Library" << "tracker link write failed:" << query.lastError().text();
    if (Settings &settings = Settings::instance(); settings.value(unlinkedKey(showLink, service)).isValid())
        settings.remove(unlinkedKey(showLink, service));
}

void Library::clearTrackerLink(const QString &showLink, const QString &service) {
    QSqlQuery query = prepared(m_db, "DELETE FROM tracker_links WHERE show_link = ? AND service = ?",
                               {showLink, service});
    if (!runQuery(query, "Failed to unlink the tracker:")) return;
    Settings::instance().setValue(unlinkedKey(showLink, service), true);
}

QString Library::unlinkedKey(const QString &showLink, const QString &service) {
    return Config::linkKey("unlinked/", showLink) + QLatin1Char('/') + service;
}

bool Library::trackerUnlinked(const QString &showLink, const QString &service) const {
    return Settings::instance().value(unlinkedKey(showLink, service)).toBool();
}

Library::SyncState Library::syncState(const QString &episodeLink, const QString &service) const {
    QSqlQuery query = prepared(m_db, "SELECT base_pos, base_server_at, pushed_pos FROM sync_state "
                                     "WHERE episode_link = ? AND service = ?", {episodeLink, service});
    SyncState state;
    if (query.exec() && query.next()) {
        state.basePos      = query.value(0).toDouble();
        state.baseServerAt = query.value(1).toLongLong();
        state.pushedPos    = query.value(2).toDouble();
        state.valid = true;
    }
    return state;
}

void Library::setSyncState(const QString &episodeLink, const QString &service, const SyncState &state) {
    QSqlQuery query = prepared(m_db,
        "INSERT INTO sync_state (episode_link, service, base_pos, base_server_at, pushed_pos) "
        "VALUES (?,?,?,?,?) ON CONFLICT(episode_link, service) DO UPDATE SET "
        "base_pos=excluded.base_pos, base_server_at=excluded.base_server_at, "
        "pushed_pos=excluded.pushed_pos",
        {episodeLink, service, state.basePos, state.baseServerAt, state.pushedPos});
    if (!query.exec()) logWarn() << "Library" << "sync state write failed:" << query.lastError().text();
}

void Library::queueSyncOutbox(const QString &episodeLink, const QString &service,
                              double seconds, double duration) {
    QSqlQuery query = prepared(m_db,
        "INSERT INTO sync_outbox (episode_link, service, seconds, duration, queued_at) "
        "VALUES (?,?,?,?,?) ON CONFLICT(episode_link, service) DO UPDATE SET "
        "seconds=excluded.seconds, duration=excluded.duration, queued_at=excluded.queued_at",
        {episodeLink, service, seconds, duration, QDateTime::currentSecsSinceEpoch()});
    if (query.exec()) emit syncOutboxChanged();
}

QVariantMap Library::syncOutboxCounts() const {
    QVariantMap counts;
    QSqlQuery query(m_db);
    if (query.exec(QStringLiteral("SELECT service, COUNT(*) FROM sync_outbox GROUP BY service")))
        while (query.next()) counts.insert(query.value(0).toString(), query.value(1).toInt());
    return counts;
}

QList<Library::OutboxEntry> Library::syncOutbox(const QString &service) const {
    QList<OutboxEntry> out;
    QSqlQuery query = prepared(m_db, "SELECT episode_link, seconds, duration, queued_at FROM sync_outbox "
                                     "WHERE service = ? ORDER BY queued_at LIMIT 50", {service});
    if (!runQuery(query, "Failed to read the sync outbox:")) return out;
    while (query.next())
        out.append({query.value(0).toString(), query.value(1).toDouble(),
                    query.value(2).toDouble(), query.value(3).toLongLong()});
    return out;
}

void Library::removeFromSyncOutbox(const QString &service, const OutboxEntry &entry) {
    QSqlQuery query = prepared(m_db, "DELETE FROM sync_outbox WHERE episode_link = ? AND service = ? "
                                     "AND queued_at = ?", {entry.episodeLink, service, entry.queuedAt});
    if (runQuery(query, "Failed to clear a delivered push:")) emit syncOutboxChanged();
}

void Library::clearSyncOutbox(const QString &service) {
    QSqlQuery query = prepared(m_db, "DELETE FROM sync_outbox WHERE service = ?", {service});
    if (runQuery(query, "Failed to clear the sync outbox:")) emit syncOutboxChanged();
}

void Library::reloadHistory() {
    const int limit = historyLimit();
    QSqlQuery query = prepared(m_db, QStringLiteral("SELECT link, title, cover, last_watched_index, "
                                                    "total_episodes, progress, provider, episode_title, last_played_at, "
                                                    "place_count, episode_number, episode_aired, duration, next_number, "
                                                    "IFNULL((SELECT next_at FROM airing WHERE airing.link = history.link), 0), "
                                                    "show_type, IFNULL((SELECT library_type FROM shows WHERE shows.link = history.link), -1) "
                                                    "FROM history WHERE hidden = 0 ORDER BY last_played_at DESC LIMIT %1")
                                         .arg(limit > 0 ? limit : -1));
    if (!runQuery(query, "Failed to read History:")) return;
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    QList<HistoryModel::Row> rows;
    while (query.next()) {
        const int lwi   = query.value(3).toInt();
        const int total = query.value(4).toInt();
        const double raw = progressFromPercentage(query.value(5).toDouble());
        const double watched = raw >= m_watchedFraction ? 1.0 : raw;
        const int through = placeThrough(query.value(9).toInt(), lwi);
        // an unnumbered episode (an extra, a trailer, a migrated show's) shows its place instead
        const QVariant number = query.value(10);
        const bool titled = lwi >= 0 && !number.isNull() && number.toDouble() < 0;
        const bool allWatched = watched >= 1.0 && total > 0 && through >= total;
        HistoryModel::Row row{query.value(0).toString(), query.value(1).toString(), query.value(2).toString(),
                              query.value(6).toString(), lwi < 0 ? -1 : number.isNull() ? lwi + 1 : number.toDouble(), total,
                              (total > 0 && through > 0) ? qBound(0.0, (through - 1 + watched) / total, 1.0) : 0.0,
                              query.value(7).toString(), query.value(8).toLongLong(), titled,
                              titled ? query.value(11).toLongLong() : 0};
        row.episodeProgress = raw;
        row.duration = query.value(12).toDouble();
        row.watchState = lwi < 0 ? QStringLiteral("notStarted")
                       : watched < 1.0 ? QStringLiteral("resume")
                       : !allWatched ? QStringLiteral("next")
                       : query.value(14).toLongLong() > now ? QStringLiteral("caughtUp") : QStringLiteral("finished");
        row.nextNumber = query.value(13).isNull() ? -1 : query.value(13).toDouble();
        row.kind = historyKind(row.link, row.provider, query.value(15).toInt());
        row.libraryType = query.value(16).toInt();
        rows.append(row);
    }
    m_history.setRows(std::move(rows));
    syncLastPlayed();
}

void Library::syncLastPlayed() {
    QHash<QString, qint64> playedAt;
    QSqlQuery query(m_db);
    if (query.exec(QStringLiteral("SELECT link, last_played_at FROM history")))
        while (query.next()) playedAt.insert(query.value(0).toString(), query.value(1).toLongLong());
    for (int i = 0; i < m_displayCache.size(); ++i) {
        const qint64 at = playedAt.value(m_displayCache[i].link, 0);
        if (m_displayCache[i].lastPlayed == at) continue;
        m_displayCache[i].lastPlayed = at;
        emit dataChanged(index(i), index(i));
    }
}

int Library::indexOf(const QString &link) const {
    if (link.isEmpty()) return -1;
    for (int i = 0; i < m_displayCache.size(); ++i)
        if (m_displayCache[i].link == link)
            return i;
    return -1;
}

bool Library::add(const ShowData& show, int libraryType) {
    QSqlQuery check = prepared(m_db, "SELECT library_type FROM shows WHERE link = ?", {show.link});
    if (!runQuery(check, "DB check error:")) return false;

    if (check.next()) {
        int oldLibraryType = check.value(0).toInt();
        if (oldLibraryType == libraryType) {
            return true;
        }
        changeLibraryType(show.link, libraryType);
    } else {
        auto playlist = show.playlist();
        int lastWatchedIndex = playlist ? playlist->placeIndex() : -1;
        int placeCount = playlist ? playlist->placeCount(lastWatchedIndex, m_watchedFraction) : -1;
        int totalEpisodes = playlist ? playlist->episodeCount() : 0;
        auto currentItem = lastWatchedIndex >= 0 ? playlist->at(lastWatchedIndex) : nullptr;
        double progress = currentItem ? currentItem->progress() : 0.0;
        QString placeLink = currentItem ? currentItem->link : QString();
        // an Explore result carries no list, so a show played from there starts at History's place, though
        // not at History's total: its first count is never news
        if (const LibraryEntry played = lastWatchedIndex < 0 ? historyEntry(show.link) : LibraryEntry{}; played.valid) {
            lastWatchedIndex = played.lastWatchedIndex;
            progress = played.progress;
            placeLink = played.lastWatchedLink;
            placeCount = firstValue(m_db, "SELECT place_count FROM history WHERE link = ?", {show.link}).toInt();
        }

        bool affectsDisplay = m_allLists || libraryType == m_displayLibraryType;

        const QString providerName = show.provider ? show.provider->name() : QString();
        QSqlQuery insert = prepared(m_db, R"(
            INSERT INTO shows (link, title, provider, cover, library_type, last_watched_index, progress, total_episodes,
                               show_type, place_count, sort_order)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, (
                SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?
            ))
        )", {show.link, show.title, providerName, show.coverUrl, libraryType,
             lastWatchedIndex, progressPercentage(progress), totalEpisodes, show.type, placeCount, libraryType});
        if (!runQuery(insert, "Failed to insert show to DB:")) return false;
        if (affectsDisplay) {
            LibraryEntry e;
            e.link             = show.link;
            e.title            = show.title;
            e.cover            = show.coverUrl;
            e.provider         = providerName;
            e.libraryType      = libraryType;
            e.lastWatchedIndex = lastWatchedIndex;
            e.lastWatchedLink  = placeLink;
            e.progress         = progress;
            e.totalEpisodes    = totalEpisodes;
            e.placeCount       = placeCount;
            e.showType         = show.type;
            e.valid            = true;
            int insertIndex = m_displayCache.size();
            beginInsertRows(QModelIndex(), insertIndex, insertIndex);
            m_displayCache.push_back(e);
            endInsertRows();
        }
        if (totalEpisodes <= 0)
            fetchEpisodeCount(show.link, providerName, libraryType);
        emit libraryChanged();
    }

    return true;
}

bool Library::linkExists(const QString &link) const {
    return !link.isEmpty()
           && firstValue(m_db, "SELECT 1 FROM shows WHERE link = ? LIMIT 1", {link}).isValid();
}

int Library::count(int libraryType) const {
    if (libraryType == -1) return m_displayCache.size();
    if (!m_allLists && libraryType == m_displayLibraryType)
        return m_displayCache.size();
    return firstValue(m_db, "SELECT COUNT(*) FROM shows WHERE library_type = ?",
                      {libraryType}).toInt();
}

QVariantList Library::remove(const QString &link) {
    // an empty link would read every row as this show's
    if (link.isEmpty()) return {};
    const QVariantList rows = rowsOf(QStringLiteral("shows"), link);
    QSqlQuery query = prepared(m_db, "DELETE FROM shows WHERE link = ?", {link});
    if (!runQuery(query, "Failed to remove a show:")) return {};
    // ponytail: one entry per show removed this session, never pruned
    m_placeWhileGone.insert(link, {});

    if (const int row = indexOf(link); row >= 0) {
        beginRemoveRows(QModelIndex(), row, row);
        m_displayCache.removeAt(row);
        endRemoveRows();
    }
    emit libraryChanged();
    return rows;
}

QVariantList Library::rowsOf(const QString &table, const QString &link) const {
    QSqlQuery query = link.isEmpty() ? prepared(m_db, QStringLiteral("SELECT * FROM %1").arg(table))
                                     : prepared(m_db, QStringLiteral("SELECT * FROM %1 WHERE link = ?").arg(table), {link});
    return runQuery(query, "Failed to read rows for undo:") ? records(query) : QVariantList();
}

QVariantList Library::records(QSqlQuery &query) {
    QVariantList rows;
    while (query.next()) {
        const QSqlRecord record = query.record();
        QVariantMap row;
        for (int i = 0; i < record.count(); ++i) row.insert(record.fieldName(i), record.value(i));
        rows.append(row);
    }
    return rows;
}

void Library::restoreRows(const QString &table, const QVariantList &rows) {
    // names go into the SQL: only these tables and plain column names
    static const QStringList tables{QStringLiteral("shows"), QStringLiteral("history"), QStringLiteral("watch_time")};
    if (!tables.contains(table) || rows.isEmpty()) return;
    static const QRegularExpression plainName(QStringLiteral("^[a-z_]+$"));
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not start restoring rows:" << m_db.lastError().text();
        return;
    }
    for (const QVariant &value : rows) {
        const QVariantMap row = value.toMap();
        const QStringList columns = row.keys();
        if (columns.isEmpty() || !std::all_of(columns.cbegin(), columns.cend(),
                                              [](const QString &name) { return plainName.match(name).hasMatch(); })) {
            m_db.rollback();
            return;
        }
        // a show still there was only moved: its list comes back, and a place or count saved since stays
        const QString link = row.value(QStringLiteral("link")).toString();
        if (table == QLatin1String("shows")
            && firstValue(m_db, "SELECT COUNT(*) FROM shows WHERE link = ?", {link}).toInt() > 0) {
            QSqlQuery move = prepared(m_db, "UPDATE shows SET library_type = ?, sort_order = ? WHERE link = ?",
                                      {row.value(QStringLiteral("library_type")), row.value(QStringLiteral("sort_order")), link});
            if (!runQuery(move, "Failed to restore a list:")) {
                m_db.rollback();
                return;
            }
            continue;
        }
        QSqlQuery insert(m_db);
        const bool watchTime = table == QLatin1String("watch_time");
        // a History row still there was only hidden and may have moved on since, so it just shows again
        const bool history = table == QLatin1String("history");
        insert.prepare(QStringLiteral("INSERT %1INTO %2 (%3) VALUES (%4)%5")
                           .arg(watchTime || history ? QString() : QStringLiteral("OR REPLACE "), table,
                                columns.join(QLatin1Char(',')),
                                QStringList(columns.size(), QStringLiteral("?")).join(QLatin1Char(',')),
                                watchTime ? QLatin1String(kAddWatchTime)
                                          : history ? QLatin1String(" ON CONFLICT(link) DO UPDATE SET hidden = 0")
                                                    : QLatin1String()));
        for (const QString &column : columns) insert.addBindValue(row.value(column));
        if (!runQuery(insert, "Failed to restore a row:")) {
            m_db.rollback();
            return;
        }
        // a place saved while the show was gone had no row to land in
        if (const QVariantList place = table == QLatin1String("shows") ? m_placeWhileGone.take(link) : QVariantList();
            !place.isEmpty()) {
            QSqlQuery later = prepared(m_db, "UPDATE shows SET last_watched_index = ?, progress = ?, place_count = ? "
                                             "WHERE link = ?", place);
            if (!runQuery(later, "Failed to restore the place:")) {
                m_db.rollback();
                return;
            }
        }
    }
    if (!m_db.commit()) {
        logError() << "Library" << "Could not restore rows:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    if (table == QLatin1String("history")) {
        reloadHistory();
        return;
    }
    if (table == QLatin1String("watch_time")) {
        emit watchTimeChanged();
        return;
    }
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit displayedCountChanged();
    emit libraryChanged();
}

QVariantMap Library::placeOf(const QString &link) const {
    if (link.isEmpty()) return {};
    return {{"shows", rowsOf(QStringLiteral("shows"), link).value(0)}, {"history", rowsOf(QStringLiteral("history"), link).value(0)}};
}

void Library::restorePlace(const QString &link, const QVariantMap &place) {
    // the columns updateProgress writes
    static const QList<std::pair<QString, QStringList>> columns{
        {QStringLiteral("shows"), {"last_watched_index", "progress", "place_count"}},
        {QStringLiteral("history"), {"last_watched_index", "progress", "place_count", "duration", "next_number",
                                     "episode_title", "episode_number", "episode_aired"}}};
    if (link.isEmpty()) return;
    bool history = false;
    for (const auto &[table, names] : columns) {
        const QVariantMap row = place.value(table).toMap();
        if (row.isEmpty()) continue;
        QStringList sets;
        QVariantList binds;
        for (const QString &name : names) {
            sets << name + QStringLiteral(" = ?");
            binds << row.value(name);
        }
        QSqlQuery query = prepared(m_db, QStringLiteral("UPDATE %1 SET %2 WHERE link = ?").arg(table, sets.join(QStringLiteral(", "))),
                                   binds << link);
        if (runQuery(query, "Failed to restore the place:") && table == QLatin1String("history")) history = true;
    }
    if (history) reloadHistory();
    if (const int idx = indexOf(link); idx >= 0) {
        auto &e = m_displayCache[idx];
        const LibraryEntry stored = entryForLink(link);
        e.lastWatchedIndex = stored.lastWatchedIndex;
        e.lastWatchedLink = stored.lastWatchedLink;
        e.progress = stored.progress;
        e.placeCount = stored.placeCount;
        emit dataChanged(index(idx), index(idx));
    }
}

void Library::move(int from, int to) {
    if (m_allLists || from == to || from < 0 || to < 0) return;
    if (from >= m_displayCache.size() || to >= m_displayCache.size()) return;

    QList<LibraryEntry> reordered = m_displayCache;
    reordered.move(from, to);

    if (!m_db.transaction()) return;
    QSqlQuery update(m_db);
    update.prepare("UPDATE shows SET sort_order = ? WHERE link = ?");
    for (int i = 0; i < reordered.size(); ++i) {
        update.addBindValue(i);
        update.addBindValue(reordered[i].link);
        if (!update.exec()) {
            logError() << "Library" << "Failed to persist move:" << update.lastError().text();
            m_db.rollback();
            return;
        }
    }
    if (!m_db.commit()) {
        logError() << "Library" << "Failed to commit move";
        m_db.rollback();
        return;
    }

    beginMoveRows(QModelIndex(), from, from, QModelIndex(), to + (to > from ? 1 : 0));
    m_displayCache.move(from, to);
    endMoveRows();
}

void Library::updateProgress(const QString &link, int lastWatchedIndex, double progress, double duration) {
    if (link.isEmpty() || !std::isfinite(progress)) return;
    const auto list = m_lists.value(link).toStrongRef();
    // an open list's place follows the saved one, though its pointer may look back
    if (list) list->keepPlace(lastWatchedIndex);
    // back to before the first play, the pointer a mark moved goes too, unless the list plays
    if (list && lastWatchedIndex < 0 && !(list->parent() && list->parent()->currentIndex() == list->row()))
        list->setCurrentIndex(-1);
    const int placeCount = list ? list->placeCount(lastWatchedIndex, m_watchedFraction) : -1;
    // an Undo back to before the first play takes away the place a mark saved
    if (lastWatchedIndex < 0) {
        QSqlQuery clear = prepared(m_db, "UPDATE shows SET last_watched_index = -1, progress = 0, place_count = ? "
                                         "WHERE link = ?", {placeCount, link});
        if (!runQuery(clear, "Failed to clear the place:")) return;
        if (const int idx = indexOf(link); idx >= 0) {
            auto &e = m_displayCache[idx];
            e.lastWatchedIndex = -1;
            e.lastWatchedLink.clear();
            e.progress = 0;
            e.placeCount = placeCount;
            emit dataChanged(index(idx), index(idx));
        }
        return;
    }
    progress = progressFraction(progress);
    if (!std::isfinite(duration)) duration = 0;
    const QVariantList binds{lastWatchedIndex, progressPercentage(progress), placeCount, link};
    const bool atomic = m_db.transaction();
    const QVariantList keys = episodeKeysAt(link, lastWatchedIndex);
    QSqlQuery episode = prepared(m_db, kSaveEpisode,
                                 QVariantList{link, lastWatchedIndex, progressPercentage(progress)} + keys);
    if (!runQuery(episode, "Failed to save episode progress:")) {
        if (atomic) m_db.rollback();
        return;
    }
    QSqlQuery query = prepared(m_db, "UPDATE shows SET last_watched_index = ?, progress = ?, place_count = ? "
                                     "WHERE link = ?", binds);
    if (!runQuery(query, "Failed to save the place:")) {
        if (atomic) m_db.rollback();
        return;
    }
    if (query.numRowsAffected() == 0 && m_placeWhileGone.contains(link)) m_placeWhileGone.insert(link, binds);

    // a length belongs to its episode: a mark that moves the place without one forgets it, and a place
    // moved with no list open to name it shows its row until a play names it
    const auto place = list ? list->at(lastWatchedIndex) : nullptr;
    QSqlQuery hq = prepared(m_db, "UPDATE history SET duration = CASE WHEN ? > 0 THEN ? "
                                  "WHEN last_watched_index = ? THEN duration ELSE 0 END, "
                                  "next_number = CASE WHEN ? THEN ? WHEN last_watched_index = ? THEN next_number END, "
                                  "episode_title = CASE WHEN ? THEN IFNULL(?, '') "
                                  "WHEN last_watched_index = ? THEN episode_title ELSE '' END, "
                                  "episode_number = CASE WHEN ? THEN ? WHEN last_watched_index = ? THEN episode_number END, "
                                  "episode_aired = CASE WHEN ? THEN ? WHEN last_watched_index = ? THEN episode_aired ELSE 0 END, "
                                  "last_watched_index = ?, progress = ?, place_count = ? WHERE link = ?",
                            {duration, duration, lastWatchedIndex,
                             bool(list), nextNumber(list.data(), lastWatchedIndex, m_watchedFraction), lastWatchedIndex,
                             bool(place), place ? place->name : QString(), lastWatchedIndex,
                             bool(place), historyNumber(place.data()), lastWatchedIndex,
                             bool(place), place && place->titled ? place->airedAt : 0, lastWatchedIndex,
                             lastWatchedIndex, progressPercentage(progress), placeCount, link});
    const bool inHistory = runQuery(hq, "Failed to save the history place:") && hq.numRowsAffected() > 0;
    if (atomic && !m_db.commit()) {
        logError() << "Library" << "Could not save progress:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    if (inHistory) reloadHistory();

    int idx = indexOf(link);
    if (idx >= 0) {
        auto &e = m_displayCache[idx];
        e.lastWatchedIndex = lastWatchedIndex;
        // with no list open to name the episode, its row keeps the link saved with it
        e.lastWatchedLink = !keys.constFirst().toString().isEmpty()
                                ? keys.constFirst().toString()
                                : firstValue(m_db, "SELECT episode_link FROM episode_progress WHERE show_link = ? AND episode_index = ?",
                                             {link, lastWatchedIndex}).toString();
        e.progress = progress;
        e.placeCount = placeCount;
        emit dataChanged(index(idx), index(idx));
    }
}

// a skipped episode takes the place after 30 s, a watched one once watched through again
void Library::updatePlayedProgress(const QString &link, int index, double progress, double duration, bool extra) {
    if (link.isEmpty() || index < 0 || !std::isfinite(progress)) return;
    const bool past = progressFraction(progress) >= m_watchedFraction;
    const double before = progressFromPercentage(firstValue(m_db,
        "SELECT progress FROM episode_progress WHERE show_link = ? AND episode_index = ?", {link, index}).toDouble());
    const bool watched = before >= m_watchedFraction;
    const QString key = link + QLatin1Char('\n') + QString::number(index);
    // the start reports the old progress, so a watched one counts only after going below the mark
    const bool crossed = past && (!watched || m_playedBelow.contains(key));
    if (!past) m_playedBelow.insert(key);
    QSqlQuery stored = prepared(m_db, "SELECT last_watched_index, progress FROM shows WHERE link = ? UNION ALL "
                                      "SELECT last_watched_index, progress FROM history WHERE link = ? LIMIT 1",
                                {link, link});
    const auto played = episodeAt(link, index);
    // a watched episode played again stays watched, so a look back never makes it one to move the place to
    const bool rewatched = watched && !past;
    // a download played from its folder is another item than the show's row it counts for; the start
    // reports the stored progress, which leaves a replay's point for a reload to resume from
    if (played && qAbs(progressFraction(progress) - before) > 1e-9) {
        played->setProgress(rewatched ? before : progressFraction(progress));
        played->replayedTo = rewatched ? progressFraction(progress) : 0;
    }
    bool keepPlace = extra || (played && played->extra);
    if (!keepPlace && stored.exec() && stored.next()) {
        const int place = stored.value(0).toInt();
        if (index < place)
            keepPlace = !crossed && (watched || progressFraction(progress) * duration < 30);
        else if (index == place)
            keepPlace = !past && progressFromPercentage(stored.value(1).toDouble()) >= m_watchedFraction;
    }
    if (!keepPlace) {
        updateProgress(link, index, rewatched ? before : progress, duration);
    } else if (!rewatched) {
        QSqlQuery episode = prepared(m_db, kSaveEpisode,
                                     QVariantList{link, index, progressPercentage(progress)} + episodeKeysAt(link, index));
        runQuery(episode, "Failed to save episode progress:");
        // an extra counts by its own progress, so crossing the mark either way changes the count
        if (played && played->extra && past != (before >= m_watchedFraction)) countPlace(link, *played->parent());
    }
    // once per play, so a seek back or an A-B loop across the mark adds nothing
    if (!crossed || std::exchange(m_finishCounted, key) == key) return;
    // a show is completed once all of it is watched and its site says no more are coming (a lone episode
    // needs no word), and not while it is known to air again
    const auto list = played ? played->parent() : nullptr;
    const int ended = m_historyMeta.value(link).ended;
    const bool last = list && list->allWatched(m_watchedFraction)
                      && (ended > 0 || (ended < 0 && list->episodeCount() == 1))
                      && firstValue(m_db, "SELECT next_at FROM airing WHERE link = ?", {link}).toLongLong()
                             <= QDateTime::currentSecsSinceEpoch();
    countWatch(link, 0, 0, 0, 1, last ? 1 : 0);
}

void Library::markEpisodes(const QString &link, const QVariantList &indices, double progress) {
    if (link.isEmpty() || indices.isEmpty() || !std::isfinite(progress)) return;
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not start marking episodes:" << m_db.lastError().text();
        return;
    }
    QSqlQuery episode(m_db);
    episode.prepare(kSaveEpisode);
    for (const QVariant &index : indices) {
        episode.addBindValue(link);
        episode.addBindValue(index.toInt());
        episode.addBindValue(progressPercentage(progress));
        for (const QVariant &key : episodeKeysAt(link, index.toInt())) episode.addBindValue(key);
        if (!runQuery(episode, "Failed to mark an episode:")) {
            m_db.rollback();
            return;
        }
    }
    if (!m_db.commit()) {
        logError() << "Library" << "Could not mark episodes:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    // extras count by their own progress, and an Undo may mark a show no longer open
    if (const auto list = m_lists.value(link).toStrongRef()) {
        for (const QVariant &index : indices)
            if (const auto item = list->at(index.toInt())) item->setProgress(progress);
        countPlace(link, *list);
    }
    emit marksChanged();
}

void Library::reloadFromStore() {
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit libraryChanged();
    reloadHistory();
}

QList<QPair<QString, double>> Library::localFolderProgress(const QString &folder) const {
    QList<QPair<QString, double>> rows;
    if (folder.isEmpty()) return rows;
    QSqlQuery query = prepared(m_db, "SELECT path, progress FROM local_progress WHERE folder = ? "
                                     "ORDER BY last_played_at DESC, rowid DESC", {folder});
    if (!runQuery(query, "Failed to read local progress:")) return rows;
    while (query.next())
        rows.append({query.value(0).toString(), progressFromPercentage(query.value(1).toDouble())});
    return rows;
}

QVariantList Library::watchedFilesUnder(const QString &folder) const {
    QString root = QDir::cleanPath(folder);
    // a drive's root keeps its slash ("D:/")
    if (!root.endsWith(QLatin1Char('/'))) root += QLatin1Char('/');
    QSet<QString> own;
    QSqlQuery downloads(m_db);
    if (downloads.exec(QStringLiteral("SELECT path FROM finished_downloads")))
        while (downloads.next()) own.insert(QDir::cleanPath(downloads.value(0).toString()).toLower());
    QSqlQuery query = prepared(m_db, "SELECT path FROM local_progress WHERE progress >= ?",
                               {progressPercentage(Settings::instance().watchedFraction())});
    QVariantList files;
    if (!query.exec()) return files;
    while (query.next()) {
        const QString path = query.value(0).toString();
        const QFileInfo info(path);
        if (QDir::cleanPath(path).startsWith(root, Qt::CaseInsensitive) && own.contains(QDir::cleanPath(path).toLower())
            && info.isFile())
            files.append(QVariantMap{{"path", path}, {"size", info.size()}});
    }
    return files;
}

QVariantMap Library::watchStats(int days) const {
    const QDate today = QDate::currentDate();
    // ISO days sort as text, every one after "" (a null QString would bind as NULL and match nothing)
    const QString from = days > 0 ? today.addDays(1 - days).toString(Qt::ISODate) : QStringLiteral("");
    double seconds = 0, content = 0, skipped = 0;
    int finished = 0, activeDays = 0, run = 0, best = 0;
    QDate streakEnd;
    QString since;
    QVariantList series;
    // every day, since a streak can start before the period
    QSqlQuery perDay(m_db);
    if (perDay.exec(QStringLiteral("SELECT day, SUM(seconds), SUM(content_seconds), SUM(skipped_seconds), SUM(finished) "
                                   "FROM watch_time GROUP BY day ORDER BY day")))
        while (perDay.next()) {
            const QString day = perDay.value(0).toString();
            const double watched = perDay.value(1).toDouble();
            if (watched > 0 && since.isEmpty()) since = day;
            if (watched >= kStreakSeconds) {
                const QDate date = QDate::fromString(day, Qt::ISODate);
                run = streakEnd.isValid() && streakEnd.daysTo(date) == 1 ? run + 1 : 1;
                streakEnd = date;
                best = qMax(best, run);
            }
            if (day < from) continue;
            seconds += watched;
            content += perDay.value(2).toDouble();
            skipped += perDay.value(3).toDouble();
            finished += perDay.value(4).toInt();
            if (watched > 0) ++activeDays;
            series.append(QVariantMap{{"day", day}, {"seconds", watched}, {"finished", perDay.value(4).toInt()}});
        }
    const auto grouped = [&](const QString &sql, const QStringList &names) {
        QVariantList rows;
        QSqlQuery query = prepared(m_db, sql, {from});
        if (!runQuery(query, "Failed to read watch time:")) return rows;
        while (query.next()) {
            QVariantMap row;
            for (int i = 0; i < names.size(); ++i) row.insert(names[i], query.value(i));
            rows.append(row);
        }
        return rows;
    };
    const auto spread = [&](const char *sql, int size) {
        QVariantList buckets(size, 0.0);
        for (const QVariant &row : grouped(QLatin1String(sql), {QStringLiteral("at"), QStringLiteral("seconds")}))
            if (const int at = row.toMap().value("at").toInt(); at >= 0 && at < size) buckets[at] = row.toMap().value("seconds");
        return buckets;
    };
    // one type a show: the library's, else History's, else the one it was counted with
    const QVariantList types = grouped(
        QStringLiteral("WITH kinds AS (SELECT link, COALESCE((SELECT NULLIF(show_type, 0) FROM shows WHERE shows.link = w.link), "
                       "(SELECT NULLIF(show_type, 0) FROM history WHERE history.link = w.link), w.type) AS type "
                       "FROM (SELECT show_link AS link, MAX(show_type) AS type FROM watch_time GROUP BY show_link) w) "
                       "SELECT CASE WHEN provider <> '' THEN IFNULL(kinds.type, 0) WHEN %1 THEN -1 ELSE 0 END AS kind, "
                       "SUM(seconds) AS spent FROM watch_time LEFT JOIN kinds ON kinds.link = show_link "
                       "WHERE day >= ? GROUP BY kind HAVING spent > 0 ORDER BY spent DESC").arg(QLatin1String(kLocalRow)),
        {QStringLiteral("type"), QStringLiteral("seconds")});
    const QVariantList shows = grouped(QStringLiteral(
        "SELECT show_link, MAX(title), MAX(provider), SUM(seconds) AS spent, SUM(finished) AS done FROM watch_time "
        "WHERE day >= ? GROUP BY show_link HAVING spent > 0 OR done > 0 ORDER BY spent DESC, done DESC LIMIT 5"),
        {QStringLiteral("link"), QStringLiteral("title"), QStringLiteral("provider"), QStringLiteral("seconds"),
         QStringLiteral("finished")});
    const QVariantList sources = grouped(
        QStringLiteral("SELECT provider, %1 AS local, SUM(seconds) AS spent FROM watch_time WHERE day >= ? "
                       "GROUP BY 1, 2 HAVING spent > 0 ORDER BY spent DESC").arg(QLatin1String(kLocalRow)),
        {QStringLiteral("provider"), QStringLiteral("local"), QStringLiteral("seconds")});
    // a show starts on its first day of 5 minutes or a finished episode, unless it played a day before
    const QVariant started = since.isEmpty() ? QVariant(0) : firstValue(m_db,
        "SELECT COUNT(*) FROM (SELECT show_link, MIN(day) AS first FROM (SELECT show_link, day FROM watch_time "
        "GROUP BY show_link, day HAVING SUM(seconds) >= 300 OR SUM(finished) > 0) GROUP BY show_link) s WHERE first >= ? "
        "AND NOT EXISTS (SELECT 1 FROM episode_progress WHERE episode_progress.show_link = s.show_link "
        "AND last_played_at > 0 AND last_played_at < CAST(strftime('%s', s.first, '-1 day') AS INTEGER))",
        {std::max(from, since)});
    // the period's days since time began counting, today included
    QDate first = QDate::fromString(since, Qt::ISODate);
    if (days > 0 && today.addDays(1 - days) > first) first = today.addDays(1 - days);
    const QVariant completed = firstValue(m_db, "SELECT COUNT(DISTINCT show_link) FROM watch_time "
                                                "WHERE completed > 0 AND day >= ?", {from});
    return {{"since", since}, {"seconds", seconds}, {"content", content}, {"skipped", skipped}, {"finished", finished},
            {"activeDays", activeDays}, {"periodDays", first.isValid() ? first.daysTo(today) + 1 : 0}, {"bestStreak", best},
            // today is not over, so a streak through yesterday still runs
            {"streak", streakEnd.isValid() && streakEnd.daysTo(today) <= 1 ? run : 0},
            {"days", series}, {"types", types}, {"shows", shows}, {"sources", sources},
            {"hours", spread("SELECT hour, SUM(seconds) FROM watch_time WHERE day >= ? GROUP BY hour", 24)},
            // 0 is Sunday
            {"weekdays", spread("SELECT CAST(strftime('%w', day) AS INTEGER), SUM(seconds) FROM watch_time "
                                "WHERE day >= ? GROUP BY 1", 7)},
            {"started", started.toInt()}, {"completed", completed.toInt()}};
}

QVariantList Library::clearWatchTime() {
    const QVariantList rows = rowsOf(QStringLiteral("watch_time"));
    QSqlQuery query(m_db);
    if (!query.exec(QStringLiteral("DELETE FROM watch_time"))) return {};
    emit watchTimeChanged();
    return rows;
}

void Library::addWatchTime(const QString &link, double seconds, double content, double skipped) {
    countWatch(link, seconds, content, skipped, 0, 0);
}

// adds to the row for this hour; a show not played this session takes its title from History
void Library::countWatch(const QString &link, double seconds, double content, double skipped, int finished,
                         int completed) {
    if (link.isEmpty()) return;
    HistoryMeta meta = m_historyMeta.value(link);
    if (meta.title.isEmpty()) {
        const LibraryEntry known = historyEntry(link);
        meta.title = known.title;
        meta.provider = known.provider;
    }
    if (meta.type == 0)
        meta.type = firstValue(m_db, "SELECT show_type FROM shows WHERE link = ? AND show_type > 0 UNION ALL "
                                     "SELECT show_type FROM history WHERE link = ? AND show_type > 0", {link, link}).toInt();
    const QDateTime now = QDateTime::currentDateTime();
    QSqlQuery query = prepared(m_db, QLatin1String(
        "INSERT INTO watch_time (day, hour, show_link, title, provider, show_type, seconds, content_seconds, "
        "skipped_seconds, finished, completed) VALUES (?, ?, ?, IFNULL(?, ''), IFNULL(?, ''), ?, ?, ?, ?, ?, ?)")
        + QLatin1String(kAddWatchTime),
        {now.date().toString(Qt::ISODate), now.time().hour(), link, meta.title, meta.provider, meta.type,
         seconds, content, skipped, finished, completed});
    if (runQuery(query, "Failed to count watch time:")) emit watchTimeChanged();
}

int Library::trashFiles(const QStringList &paths) {
    QStringList moved;
    int stuck = 0;
    for (const QString &path : paths) {
        if (QFile::moveToTrash(path)) moved << path;
        else if (QFileInfo::exists(path)) ++stuck;
    }
    forgetLocalProgress(moved);
    // a show's folder goes with its last episode; rmdir refuses one with anything left
    const QString root = QDir::cleanPath(Settings::instance().downloadDir());
    for (const QString &path : std::as_const(moved))
        if (const QString parent = QDir::cleanPath(QFileInfo(path).absolutePath());
            parent.compare(root, Qt::CaseInsensitive) != 0)
            QDir().rmdir(parent);
    if (stuck > 0)
        MainWindow::instance().reportWarning(tr("Could not move %1 of %2 files to the Recycle Bin. Close what is using "
                                                "them and try again.").arg(stuck).arg(paths.size()), tr("Downloads"));
    return int(moved.size());
}

void Library::updateLocalProgress(const QString &path, const QString &folder, double progress) {
    if (path.isEmpty() || folder.isEmpty()) return;
    QSqlQuery query = prepared(m_db,
        "INSERT INTO local_progress (path, folder, progress, last_played_at) "
        "VALUES (?, ?, ?, strftime('%s','now')) "
        "ON CONFLICT(path) DO UPDATE SET folder = excluded.folder, progress = excluded.progress, "
        "                                last_played_at = excluded.last_played_at",
        {path, folder, progressPercentage(progress)});
    runQuery(query, "Failed to save local progress:");
}

void Library::forgetLocalProgress(const QStringList &paths) {
    if (paths.isEmpty()) return;
    QSqlQuery query(m_db);
    query.prepare("DELETE FROM local_progress WHERE path = ?");
    query.addBindValue(QVariantList(paths.cbegin(), paths.cend()));
    if (!query.execBatch()) {
        logError() << "Library" << "Failed to forget local progress:" << query.lastError().text();
        return;
    }
    logInfo() << "Library" << "Forgot" << paths.size() << "deleted files";
}

void Library::cacheHistoryMeta(const QString &link, const QString &title,
                                      const QString &cover, const QString &provider, int total, int type, int ended) {
    if (link.isEmpty()) return;
    // a download played from its folder knows no type or end, so the show's own stay
    const HistoryMeta known = m_historyMeta.value(link);
    m_historyMeta[link] = { title, cover, provider, total, type ? type : known.type, ended >= 0 ? ended : known.ended };
}

void Library::recordHistory(const QString &link, int playedIndex, const QString &playedTitle) {
    m_finishCounted.clear();
    m_playedBelow.clear();
    if (!m_historyMeta.contains(link)) return;
    const HistoryMeta meta = m_historyMeta.value(link);
    const auto list = m_lists.value(link).toStrongRef();
    // a look back or an extra leaves History on the saved place, as both leave Continue
    const QVariant saved = firstValue(m_db, "SELECT last_watched_index FROM shows WHERE link = ? UNION ALL "
                                            "SELECT last_watched_index FROM history WHERE link = ? LIMIT 1", {link, link});
    const int place = saved.isNull() ? -1 : saved.toInt();
    const auto played = list ? list->at(playedIndex) : nullptr;
    const bool extra = played && played->extra;
    const bool peek = list && list->at(place) && (place > playedIndex || extra);
    // an extra alone starts no History row, since it never holds the place
    if (extra && !peek) return;
    const int lastWatchedIndex = peek ? place : playedIndex;
    const auto episode = list ? list->at(lastWatchedIndex) : nullptr;
    const QString episodeTitle = peek ? episode->name : playedTitle;
    const QVariant number = historyNumber(episode.data());
    const qint64 aired = episode && episode->titled ? episode->airedAt : 0;
    const bool atomic = m_db.transaction();
    QSqlQuery q = prepared(m_db,
        "INSERT INTO history "
        "(link, title, cover, provider, last_watched_index, total_episodes, episode_title, last_played_at, "
        " place_count, episode_number, episode_aired, next_number, show_type) "
        "VALUES (?, ?, ?, ?, ?, ?, IFNULL(?, ''), strftime('%s','now'), ?, ?, ?, ?, ?) "
        "ON CONFLICT(link) DO UPDATE SET "
        "  duration = CASE WHEN last_watched_index = excluded.last_watched_index THEN duration ELSE 0 END,"
        "  progress = CASE WHEN last_watched_index = excluded.last_watched_index THEN progress"
        "    ELSE IFNULL((SELECT progress FROM episode_progress WHERE show_link = excluded.link"
        "                 AND episode_index = excluded.last_watched_index), 0) END,"
        "  next_number = excluded.next_number,"
        "  title = CASE WHEN excluded.title != '' THEN excluded.title ELSE title END,"
        "  cover = CASE WHEN excluded.cover != '' THEN excluded.cover ELSE cover END,"
        "  provider = CASE WHEN excluded.provider != '' THEN excluded.provider ELSE provider END,"
        "  total_episodes = CASE WHEN excluded.total_episodes > 0 THEN excluded.total_episodes ELSE total_episodes END,"
        "  last_watched_index = excluded.last_watched_index,"
        "  episode_title = excluded.episode_title,"
        "  last_played_at = excluded.last_played_at,"
        "  place_count = excluded.place_count,"
        "  episode_number = excluded.episode_number,"
        "  episode_aired = excluded.episode_aired,"
        "  hidden = 0,"
        "  show_type = CASE WHEN excluded.show_type <> 0 THEN excluded.show_type ELSE show_type END",
        {link, meta.title, meta.cover, meta.provider, lastWatchedIndex, meta.total, episodeTitle,
         list ? list->placeCount(lastWatchedIndex, m_watchedFraction) : -1, number, aired,
         nextNumber(list.data(), lastWatchedIndex, m_watchedFraction),
         meta.type});
    if (!runQuery(q, "Failed to record History:")) {
        if (atomic) m_db.rollback();
        return;
    }
    auto stamp = prepared(m_db, "INSERT INTO episode_progress(show_link,episode_index,progress,last_played_at,"
        "episode_link,episode_number) VALUES(?,?,0,strftime('%s','now'),IFNULL(?, ''),IFNULL(?, '')) "
        "ON CONFLICT(show_link,episode_index) DO UPDATE SET last_played_at=excluded.last_played_at, "
        "episode_link=CASE WHEN excluded.episode_link <> '' THEN excluded.episode_link ELSE episode_link END, "
        "episode_number=CASE WHEN excluded.episode_link <> '' THEN excluded.episode_number ELSE episode_number END",
        QVariantList{link, playedIndex} + episodeKeysAt(link, playedIndex));
    if (!runQuery(stamp, "Failed to record episode history:") && atomic) {
        m_db.rollback();
        return;
    }
    if (atomic && !m_db.commit()) {
        logError() << "Library" << "Could not record history:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    reloadHistory();
    emit marksChanged();
}

// History hides rows rather than deleting them: a library show's row holds its Last played, and every
// row its place for sync, so marks, Continue, Stats and sync stay; a play shows it again
QVariantList Library::clearHistory() {
    QVariantList rows;
    for (const QVariant &row : rowsOf(QStringLiteral("history")))
        if (row.toMap().value(QStringLiteral("hidden")).toInt() == 0) rows.append(row);
    QSqlQuery q(m_db);
    if (!q.exec("UPDATE history SET hidden = 1 WHERE hidden = 0")) return {};
    m_history.clear();
    return rows;
}

QVariantList Library::removeFromHistory(const QStringList &links) {
    QVariantList rows;
    for (const QString &link : links) {
        if (link.isEmpty()) continue;
        const QVariantList found = rowsOf(QStringLiteral("history"), link);
        QSqlQuery q = prepared(m_db, "UPDATE history SET hidden = 1 WHERE link = ? AND hidden = 0", {link});
        if (!q.exec() || q.numRowsAffected() <= 0) continue;
        rows += found;
        m_history.removeLink(link);
    }
    return rows;
}

int Library::historyLimit() const { return Settings::instance().historyLimit(); }

QVariantList Library::setHistoryLimit(int limit) {
    limit = qMax(0, limit);
    QVariantList dropped;
    if (limit > 0) {
        QSqlQuery over = prepared(m_db, QLatin1String("SELECT * ") + QLatin1String(Store::kHistoryPastLimit), {limit, limit});
        if (!runQuery(over, "Failed to read the history past its limit:")) return {};
        dropped = records(over);
        QSqlQuery drop = prepared(m_db, QLatin1String("DELETE ") + QLatin1String(Store::kHistoryPastLimit), {limit, limit});
        if (!runQuery(drop, "Failed to shorten the history:")) return {};
    }
    if (limit != historyLimit()) {
        Settings::instance().setHistoryLimit(limit);
        emit historyLimitChanged();
    }
    reloadHistory();
    return dropped;
}

LibraryEntry Library::historyEntry(const QString &link) const {
    LibraryEntry e;
    QSqlQuery q = prepared(m_db, QLatin1String("SELECT title, cover, provider, last_watched_index, total_episodes, progress, "
                                               "show_type") + placeColumns("history") + QLatin1String("FROM history WHERE link = ?"),
                           {link});
    if (q.exec() && q.next()) {
        e.link = link;
        e.title = q.value(0).toString();
        e.cover = q.value(1).toString();
        e.provider = q.value(2).toString();
        e.lastWatchedIndex = q.value(3).toInt();
        e.totalEpisodes = q.value(4).toInt();
        e.progress = progressFromPercentage(q.value(5).toDouble());
        e.showType = q.value(6).toInt();
        e.lastWatchedLink = q.value(7).toString();
        e.placeNumber = placeNumber(q.value(8));
        e.valid = true;
    }
    return e;
}

void Library::updateShowCover(const QString &link, const QString &cover) {
    // a search result or a site without posters would blank the card
    if (cover.isEmpty()) return;
    QSqlQuery query = prepared(m_db, "UPDATE shows SET cover = ? WHERE link = ? AND cover IS NOT ?", {cover, link, cover});
    if (!runQuery(query, "Failed to update show cover:") || query.numRowsAffected() <= 0) return;
    int idx = indexOf(link);
    if (idx >= 0) {
        m_displayCache[idx].cover = cover;
        emit dataChanged(index(idx), index(idx));
    }
    emit libraryChanged();
}

void Library::updateShowType(const QString &link, int type) {
    // only a show saved with none: the type it was added with stays
    if (type == 0) return;
    QSqlQuery query = prepared(m_db, "UPDATE shows SET show_type = ? WHERE link = ? AND show_type = 0", {type, link});
    if (!runQuery(query, "Failed to update show type:") || query.numRowsAffected() <= 0) return;
    if (const int idx = indexOf(link); idx >= 0) {
        m_displayCache[idx].showType = type;
        emit dataChanged(index(idx), index(idx));
    }
}

void Library::updateShowTitle(const QString &link, const QString &title) {
    if (title.isEmpty()) return;
    QSqlQuery query = prepared(m_db, "UPDATE shows SET title = ? WHERE link = ? AND title IS NOT ?", {title, link, title});
    if (!runQuery(query, "Failed to update show title:") || query.numRowsAffected() <= 0) return;
    if (const int idx = indexOf(link); idx >= 0) {
        m_displayCache[idx].title = title;
        emit dataChanged(index(idx), index(idx));
    }
}

// never lowers it: a lower count would read as new episodes
void Library::raiseEpisodeCount(const QString &link, int total) {
    if (const LibraryEntry entry = entryForLink(link); !entry.valid || total <= entry.totalEpisodes) return;
    persistEpisodeCounts({{link, total}});
    if (const int idx = indexOf(link); idx >= 0) {
        m_displayCache[idx].totalEpisodes = total;
        emit dataChanged(index(idx), index(idx));
    }
}

LibraryEntry Library::entryAt(int index) const {
    return (index >= 0 && index < m_displayCache.size()) ? m_displayCache[index] : LibraryEntry{};
}

QVariantList Library::changeLibraryType(const QString &link, int libraryType) {
    const int oldLibraryType = libraryTypeOf(link);
    if (oldLibraryType < 0 || oldLibraryType == libraryType) return {};

    const QVariantList before = rowsOf(QStringLiteral("shows"), link);
    const int oldIndex = indexOf(link);
    QSqlQuery update = prepared(m_db, "UPDATE shows SET library_type = ?, sort_order = "
                                      "(SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?) "
                                      "WHERE link = ?", {libraryType, libraryType, link});
    if (!runQuery(update, "Failed to update libraryType:")) return {};

    if (m_allLists && oldIndex >= 0) {
        m_displayCache[oldIndex].libraryType = libraryType;
        emit dataChanged(index(oldIndex), index(oldIndex), {Role::Type});
        emit libraryChanged();
        return before;
    }
    if (oldIndex >= 0) {
        beginRemoveRows(QModelIndex(), oldIndex, oldIndex);
        m_displayCache.removeAt(oldIndex);
        endRemoveRows();
    }
    if (libraryType == m_displayLibraryType) {
        LibraryEntry e = entryForLink(link);
        if (e.valid) {
            int insertIndex = m_displayCache.size();
            beginInsertRows(QModelIndex(), insertIndex, insertIndex);
            m_displayCache.push_back(e);
            endInsertRows();
            if (e.totalEpisodes <= 0)
                fetchEpisodeCount(link, e.provider, libraryType);
        }
    }
    emit libraryChanged();
    return before;
}

int Library::libraryTypeOf(const QString &link) const {
    const QVariant type = firstValue(m_db, "SELECT library_type FROM shows WHERE link = ?", {link});
    return type.isValid() ? type.toInt() : -1;
}

static QThreadPool &countPool() {
    static QThreadPool pool;
    static const bool configured = [] { pool.setMaxThreadCount(6); pool.setExpiryTimeout(-1); return true; }();
    Q_UNUSED(configured);
    return pool;
}

// -1: the site was not asked; 0 is an answer
static int episodeCountOf(Client &client, Provider *provider, ShowData &show, bool scheduled) {
    try {
        return scheduled ? provider->fetchEpisodeCountAndAiring(&client, show) : provider->fetchEpisodeCount(&client, show);
    } catch (AppException &e) {
        e.log("Library");
    } catch (const std::exception &e) {
        logWarn() << "Library" << show.link << e.what();
    } catch (...) {
        logWarn() << "Library" << show.link << "unknown error";
    }
    return -1;
}

// the newest episode's label, which an alert names when the list titles its episodes
static QString newestLabel(const ShowData &show) {
    const auto list = show.playlist();
    for (int i = list ? list->count() - 1 : -1; i >= 0; --i)
        if (const auto item = list->at(i); !item->preview) return item->titled ? item->name : QString();
    return {};
}

// one show, beside any running list fetch rather than restarting it
void Library::fetchEpisodeCount(const QString &link, const QString &providerName, int libraryType) {
    Provider *provider = ProviderList::byName(providerName);
    if (!provider) return;
    const bool scheduled = libraryType == Watching && provider->publishesAiringTimes();
    countPool().start([this, link, provider, scheduled, cancel = m_shutdown]() {
        Client client(cancel, false);
        ShowData show("", link);
        const int total = episodeCountOf(client, provider, show, scheduled);
        if (cancel.isCancelled() || total < 0) return;
        const qint64 next = show.nextEpisodeAt.isValid() ? show.nextEpisodeAt.toSecsSinceEpoch() : 0;
        QMetaObject::invokeMethod(this, [this, link, total, scheduled, next, label = newestLabel(show)]() {
            if (scheduled && total > 0) applyAiringTimes({{link, next}});
            applyEpisodeCounts({{link, total}}, {{link, label}});
            emit fetchedAllEpCounts();
        }, Qt::QueuedConnection);
    });
}

void Library::setBusy(bool busy) {
    if (m_busy == busy) return;
    m_busy = busy;
    emit busyChanged();
}

void Library::refreshAllUnwatched() {
    if (m_fetchWatcher.isRunning()) {
        if (m_userRefresh) return;
        m_cancel.cancel();
        m_pendingFetchLibraryType = -1;
        m_pendingFetchForced = true;
        m_pendingUserRefresh = true;
        return;
    }
    m_userRefresh = true;
    fetchUnwatchedEpisodes(-1, true);
    if (!m_busy) m_userRefresh = false;
}

void Library::fetchUnwatchedEpisodes(int libraryType, bool force) {
    if (libraryType < -1 || libraryType > LibraryType::Completed) return;

    if (!force) {
        const qint64 last = m_lastFetchMs.value(libraryType, 0);
        if (last != 0 && QDateTime::currentMSecsSinceEpoch() - last < kFetchDebounceMs)
            return;
    }

    if (m_fetchWatcher.isRunning()) {
        if (m_userRefresh || m_pendingUserRefresh) return;
        m_cancel.cancel();
        m_pendingFetchLibraryType = libraryType;
        m_pendingFetchForced = force;
        return;
    }
    m_pendingFetchLibraryType = kNoPendingFetch;
    m_cancel = CancelToken{};

    QSqlQuery query = prepared(m_db, "SELECT link, provider, library_type FROM shows WHERE (? = -1 OR library_type = ?)",
                               {libraryType, libraryType});
    if (!query.exec()) return;
    QList<QPair<QString, Provider*>> shows;
    QSet<QString> withAiring;
    while (query.next()) {
        QString providerName = query.value(1).toString();
        Provider *provider = ProviderList::byName(providerName);
        if (!provider) continue;
        shows.emplaceBack(query.value(0).toString(), provider);
        if (query.value(2).toInt() == Watching && provider->publishesAiringTimes())
            withAiring.insert(query.value(0).toString());
    }

    setBusy(true);
    ++m_fetchesStarted;
    m_fetchWatcher.setFuture(QtConcurrent::run([this, shows, withAiring, libraryType, cancel = m_cancel] {
        constexpr int kLanesPerProvider = 2;
        QHash<Provider *, QStringList> byProvider;
        for (const auto &[link, provider] : shows) byProvider[provider].append(link);

        QMutex resultsMutex;
        QList<QPair<QString, int>> results;
        results.reserve(shows.size());
        QHash<QString, QString> labels;
        QList<QPair<QString, qint64>> airing;
        QList<QFuture<void>> lanes;
        for (auto it = byProvider.cbegin(); it != byProvider.cend(); ++it) {
            for (int lane = 0; lane < kLanesPerProvider; ++lane) {
                lanes.push_back(QtConcurrent::run(&countPool(),
                    [provider = it.key(), links = it.value(), lane, cancel, &withAiring, &resultsMutex, &results,
                     &labels, &airing]() {
                    Client client(cancel, false);
                    for (int i = lane; i < links.size() && !cancel.isCancelled(); i += kLanesPerProvider) {
                        auto dummyShow = ShowData("", links[i]);
                        const bool scheduled = withAiring.contains(links[i]);
                        const int totalEpisodes = episodeCountOf(client, provider, dummyShow, scheduled);
                        const QString label = newestLabel(dummyShow);
                        QMutexLocker lock(&resultsMutex);
                        results.append({links[i], totalEpisodes});
                        labels.insert(links[i], label);
                        if (scheduled && totalEpisodes > 0)
                            airing.append({links[i], dummyShow.nextEpisodeAt.isValid()
                                                         ? dummyShow.nextEpisodeAt.toSecsSinceEpoch() : 0});
                    }
                }));
            }
        }
        for (auto &lane : lanes) lane.waitForFinished();

        QMetaObject::invokeMethod(this, [this, results, labels, airing, libraryType,
                                         partial = cancel.isCancelled()]() {
            if (!partial) m_lastFetchMs[libraryType] = QDateTime::currentMSecsSinceEpoch();
            applyAiringTimes(airing);
            applyEpisodeCounts(results, labels);
            emit fetchedAllEpCounts();
            if (partial || !m_userRefresh) return;
            m_userRefresh = false;
            const int failed = int(std::count_if(results.cbegin(), results.cend(), [](const auto &count) { return count.second < 0; }));
            emit refreshFinished(failed);
            if (failed == 0) MainWindow::instance().reportDone(tr("Updated."));
            else MainWindow::instance().reportWarning(failed == 1 ? tr("Updated. 1 show could not be checked.")
                                                                  : tr("Updated. %1 shows could not be checked.").arg(failed),
                                                      tr("Library"));
        }, Qt::QueuedConnection);
    }));
}

void Library::applyEpisodeCounts(const QList<QPair<QString, int>> &counts, const QHash<QString, QString> &labels) {
    QList<QPair<QString, int>> valid;
    valid.reserve(counts.size());
    for (const auto &count : counts)
        if (count.second > 0) valid.append(count);
    if (valid.isEmpty()) return;

    struct Watched { QString title, provider; int total; };
    QHash<QString, Watched> watching;
    QSqlQuery query = prepared(m_db, "SELECT link, title, provider, total_episodes FROM shows WHERE library_type = ?",
                               {int(LibraryType::Watching)});
    if (query.exec())
        while (query.next())
            watching.insert(query.value(0).toString(),
                            {query.value(1).toString(), query.value(2).toString(), query.value(3).toInt()});
    // a Watching show's count only rises, as from Details, or a dip would return as new episodes
    valid.removeIf([&watching](const QPair<QString, int> &count) {
        const auto it = watching.constFind(count.first);
        return it != watching.constEnd() && count.second < it->total;
    });
    QVariantList grown;
    for (const auto &[link, total] : std::as_const(valid)) {
        const auto it = watching.constFind(link);
        if (it != watching.constEnd() && it->total > 0 && total > it->total)
            grown.append(QVariantMap{{"title", it->title}, {"link", link}, {"provider", it->provider},
                                     {"total", total}, {"added", total - it->total}, {"label", labels.value(link)}});
    }

    persistEpisodeCounts(valid);
    for (const auto &[link, total] : std::as_const(valid)) {
        const int idx = indexOf(link);
        if (idx >= 0 && m_displayCache[idx].totalEpisodes != total) {
            m_displayCache[idx].totalEpisodes = total;
            emit dataChanged(index(idx), index(idx));
        }
    }
    if (!grown.isEmpty()) emit newEpisodesFound(grown);
}

void Library::applyAiringTimes(const QList<QPair<QString, qint64>> &times) {
    const bool atomic = m_db.transaction();
    QSqlQuery store = prepared(m_db, "INSERT OR REPLACE INTO airing (link, next_at) VALUES (?, ?)");
    QSqlQuery drop = prepared(m_db, "DELETE FROM airing WHERE link = ?");
    for (const auto &[link, at] : times) {
        QSqlQuery &query = at > 0 ? store : drop;
        query.addBindValue(link);
        if (at > 0) query.addBindValue(at);
        if (!query.exec()) logError() << "Library" << "Could not store the airing time of" << link << query.lastError().text();
    }
    if (atomic && !m_db.commit()) {
        logError() << "Library" << "Could not commit airing times:" << m_db.lastError().text();
        m_db.rollback();
    }
}

QVariantList Library::airingSchedule() const {
    QSqlQuery query = prepared(m_db,
        "SELECT s.link, s.title, s.provider, s.total_episodes, a.next_at FROM airing a JOIN shows s ON s.link = a.link "
        "WHERE s.library_type = ? AND a.next_at > ? ORDER BY a.next_at",
        {int(Watching), QDateTime::currentSecsSinceEpoch() - 3600});
    QVariantList shows;
    if (!query.exec()) return shows;
    while (query.next())
        shows.append(QVariantMap{{"link", query.value(0)}, {"title", query.value(1)}, {"provider", query.value(2)},
                                 {"episode", query.value(3).toInt() + 1},
                                 {"at", QDateTime::fromSecsSinceEpoch(query.value(4).toLongLong())}});
    return shows;
}

void Library::persistEpisodeCounts(const QList<QPair<QString, int>> &counts) {
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not open a transaction for episode counts:" << m_db.lastError().text();
        return;
    }
    QSqlQuery update(m_db);
    // an unchanged count is not rewritten, since a refresh covers every show
    update.prepare(QStringLiteral("UPDATE shows SET total_episodes = ? WHERE link = ? AND total_episodes IS NOT ?"));
    for (const auto &[link, total] : counts) {
        update.bindValue(0, total);
        update.bindValue(1, link);
        update.bindValue(2, total);
        if (!update.exec())
            logError() << "Library" << "Could not set total_episodes for" << link << ":" << update.lastError().text();
    }

    if (!m_db.commit()) {
        logError() << "Library" << "Could not commit episode counts:" << m_db.lastError().text();
        m_db.rollback();
    }
}

void Library::setDisplayLibraryType(int newLibraryType) {
    newLibraryType = qBound<int>(Watching, newLibraryType, Completed);
    if (m_displayLibraryType != newLibraryType) {
        Settings::instance().setValue(kTabKey, newLibraryType);
        beginResetModel();
        m_displayLibraryType = newLibraryType;
        refreshDisplayCache();
        endResetModel();
        emit libraryTypeChanged();
        fetchUnwatchedEpisodes(newLibraryType);
    }
}

qint64 Library::episodePlayedAt(const QString &showLink, int index) const {
    auto query = prepared(m_db, "SELECT last_played_at FROM episode_progress WHERE show_link=? AND episode_index=?",
                          {showLink, index});
    return query.exec() && query.next() ? query.value(0).toLongLong() : 0;
}

// the episode's link and number, both empty while its show's list is not open
QSharedPointer<PlaylistItem> Library::episodeAt(const QString &showLink, int row) const {
    const auto list = m_lists.value(showLink).toStrongRef();
    return list ? list->at(row) : nullptr;
}

QVariantList Library::episodeKeysAt(const QString &showLink, int row) const {
    const auto item = episodeAt(showLink, row);
    return {item ? item->link : QString(), item ? item->seasonNumber() : QString()};
}

// marks follow their episode as the site adds, drops, reorders or re-hosts episodes; a gone one's
// mark waits at a negative row, and a list whose links all changed keeps its rows
void Library::restoreEpisodeProgress(const QSharedPointer<PlaylistItem> &playlist) {
    if (!playlist || playlist->link.isEmpty()) return;
    const QString show = playlist->link;
    m_lists.insert(show, playlist);
    // a folder's files keep their own progress, so only its list is needed
    if (playlist->isLocalDir()) return;
    emit progressRestoring(playlist);

    struct Mark {
        int row; QString link, number; QVariant progress, playedAt;
        std::optional<int> to; QString newLink, newNumber;
    };
    QList<Mark> marks;
    auto query = prepared(m_db, "SELECT episode_index,episode_link,episode_number,progress,last_played_at "
                                "FROM episode_progress WHERE show_link=? ORDER BY episode_index", {show});
    if (!query.exec()) return;
    while (query.next()) {
        const QString link = query.value(1).toString(), number = query.value(2).toString();
        marks.append({query.value(0).toInt(), link, number, query.value(3), query.value(4), std::nullopt, link, number});
    }

    QHash<QString, QList<int>> rowsByLink, rowsNumbered;
    for (int i = 0; i < playlist->count(); ++i) {
        const auto item = playlist->at(i);
        if (!item->link.isEmpty()) rowsByLink[item->link].append(i);
        if (const QString number = item->seasonNumber(); !number.isEmpty()) rowsNumbered[number].append(i);
    }
    const auto stamp = [&](Mark &m, int row) {
        m.to = row;
        if (const auto item = playlist->at(row)) {
            m.newLink = item->link;
            m.newNumber = item->seasonNumber();
        }
    };
    const bool linked = std::any_of(marks.cbegin(), marks.cend(),
                                    [&](const Mark &m) { return rowsByLink.value(m.link).size() == 1; });
    if (linked) {
        QSet<int> taken;
        const auto place = [&](Mark &m, int row) {
            stamp(m, row);
            taken.insert(row);
        };
        // a mark already on a row of its episode keeps it, so of two with one link the moved one goes
        for (Mark &m : marks)
            if (rowsByLink.value(m.link).contains(m.row) && !taken.contains(m.row)) place(m, m.row);
        for (Mark &m : marks) {
            int best = -1;
            for (const int row : rowsByLink.value(m.link))
                if (!taken.contains(row) && (best < 0 || std::abs(row - m.row) < std::abs(best - m.row))) best = row;
            if (!m.to && best >= 0) place(m, best);
        }
        const auto shifted = [&](const Mark &m) {
            const Mark *near = nullptr;
            for (const Mark &n : std::as_const(marks))
                if (n.to && !n.link.isEmpty() && n.row >= 0
                    && (!near || std::abs(n.row - m.row) < std::abs(near->row - m.row)))
                    near = &n;
            return m.row + (near ? *near->to - near->row : 0);
        };
        // a re-hosted episode keeps its number, between linked marks that moved alike; a list numbered by
        // position gives a dropped episode's number to the next one, on the same row
        const auto between = [&](const Mark &m) -> std::optional<int> {
            const Mark *below = nullptr, *above = nullptr;
            for (const Mark &n : std::as_const(marks)) {
                if (!n.to || n.link.isEmpty() || n.row < 0) continue;
                if (n.row < m.row && (!below || n.row > below->row)) below = &n;
                if (n.row > m.row && (!above || n.row < above->row)) above = &n;
            }
            if (!below || !above || *below->to - below->row != *above->to - above->row) return std::nullopt;
            return m.row + *below->to - below->row;
        };
        QSet<QString> known;
        for (const Mark &m : std::as_const(marks)) known.insert(m.link);
        for (Mark &m : marks) {
            const QList<int> rows = rowsNumbered.value(m.number);
            const int row = rows.size() == 1 ? rows.constFirst() : -1;
            if (!m.to && m.row >= 0 && row >= 0 && row == between(m) && !taken.contains(row)
                && !known.contains(playlist->at(row)->link))
                place(m, row);
        }
        // one saved without its link moves as the nearest linked mark did, or waits past the list's end
        for (Mark &m : marks) {
            if (m.to || !m.link.isEmpty() || m.row < 0) continue;
            for (const int row : {shifted(m), m.row})
                if (!m.to && row >= 0 && !taken.contains(row)) place(m, row);
        }
        // below -1, which stands for no saved place
        int park = -2;
        for (const Mark &m : std::as_const(marks)) park = qMin(park, m.row - 1);
        for (Mark &m : marks)
            if (!m.to) m.to = m.row < 0 ? m.row : park--;
    } else {
        for (Mark &m : marks) stamp(m, m.row);
    }

    QHash<int, int> moved;
    QSet<int> parked;
    bool changed = false;
    for (const Mark &m : std::as_const(marks)) {
        changed = changed || m.to != m.row || m.newLink != m.link || m.newNumber != m.number;
        if (m.to && *m.to >= 0 && m.row >= 0 && *m.to != m.row) moved.insert(m.row, *m.to);
        if (m.to && *m.to < 0 && m.row >= 0) parked.insert(m.row);
    }
    // a place whose own episode is gone moves to the nearest earlier mark still listed, else to none
    const auto earlierThan = [&marks](int row) {
        int to = -1, from = -1;
        for (const Mark &m : std::as_const(marks))
            if (m.row >= 0 && m.row < row && m.row > from && m.to && *m.to >= 0) {
                from = m.row;
                to = *m.to;
            }
        return to;
    };
    std::optional<int> shelfRow;
    bool historyMoved = false;
    if (changed && m_db.transaction()) {
        auto clear = prepared(m_db, "DELETE FROM episode_progress WHERE show_link=?", {show});
        bool ok = runQuery(clear, "Failed to move episode progress:");
        QSqlQuery insert(m_db);
        insert.prepare("INSERT INTO episode_progress(show_link,episode_index,episode_link,episode_number,progress,"
                       "last_played_at) VALUES(?,?,IFNULL(?, ''),IFNULL(?, ''),?,?)");
        for (const Mark &m : std::as_const(marks)) {
            if (!ok || !m.to) continue;
            for (const QVariant &bind : QVariantList{show, *m.to, m.newLink, m.newNumber, m.progress, m.playedAt})
                insert.addBindValue(bind);
            ok = runQuery(insert, "Failed to move episode progress:");
        }
        for (const char *table : {"shows", "history"}) {
            const QVariant at = firstValue(m_db, QStringLiteral("SELECT last_watched_index FROM %1 WHERE link = ?")
                                                     .arg(QLatin1String(table)), {show});
            const int row = at.isNull() ? -1 : at.toInt();
            const bool gone = parked.contains(row);
            const int to = gone ? earlierThan(row) : moved.value(row, -1);
            if (!ok || (to < 0 && !gone)) continue;
            const bool shelf = qstrcmp(table, "shows") == 0;
            // the dropped episode's progress and details no longer describe the place
            const QString reset = !gone ? QString()
                : shelf ? QStringLiteral(", progress = IFNULL((SELECT progress FROM episode_progress "
                                         "WHERE show_link = shows.link AND episode_index = ?), 0)")
                        : QStringLiteral(", progress = IFNULL((SELECT progress FROM episode_progress "
                                         "WHERE show_link = history.link AND episode_index = ?), 0), "
                                         "duration = 0, episode_title = '', episode_number = NULL, "
                                         "next_number = NULL, episode_aired = 0");
            auto update = prepared(m_db, QStringLiteral("UPDATE %1 SET last_watched_index = ?%2 WHERE link = ?")
                                             .arg(QLatin1String(table), reset),
                                   gone ? QVariantList{to, to, show} : QVariantList{to, show});
            ok = runQuery(update, "Failed to move the saved place:");
            if (shelf) shelfRow = to;
            else historyMoved = true;
        }
        if (!ok || !m_db.commit()) {
            m_db.rollback();
            shelfRow.reset();
            historyMoved = false;
        } else {
            emit marksChanged();
        }
    }
    if (const int idx = shelfRow ? indexOf(show) : -1; idx >= 0) {
        m_displayCache[idx].lastWatchedIndex = *shelfRow;
        if (const QVariant at = firstValue(m_db, QStringLiteral("SELECT progress FROM shows WHERE link = ?"), {show});
            !at.isNull())
            m_displayCache[idx].progress = progressFromPercentage(at.toDouble());
        emit dataChanged(index(idx), index(idx));
    }
    if (historyMoved) reloadHistory();

    for (const Mark &m : std::as_const(marks))
        if (const auto item = m.to ? playlist->at(*m.to) : nullptr)
            item->setProgress(progressFromPercentage(m.progress.toDouble()));
    countPlace(show, *playlist);
}

// a list the site changed or an extra watched counts its place again
void Library::countPlace(const QString &show, const PlaylistItem &playlist) {
    bool historyChanged = false;
    // the total only rises, as from Details, or a dip would come back as new episodes
    const int total = playlist.episodeCount();
    for (const char *table : {"shows", "history"}) {
        const bool shows = qstrcmp(table, "shows") == 0;
        const QVariant at = firstValue(m_db, QStringLiteral("SELECT last_watched_index FROM %1 WHERE link = ?")
                                                 .arg(QLatin1String(table)), {show});
        if (at.isNull()) continue;
        const int count = playlist.placeCount(at.toInt(), m_watchedFraction);
        auto update = prepared(m_db, QStringLiteral("UPDATE %1 SET place_count = ?, total_episodes = MAX(IFNULL(total_episodes, 0), ?) "
                                                    "WHERE link = ? AND (place_count <> ? OR IFNULL(total_episodes, 0) < ?)")
                                         .arg(QLatin1String(table)),
                               {count, total, show, count, total});
        if (!runQuery(update, "Failed to count the saved place:") || update.numRowsAffected() == 0) continue;
        if (!shows) historyChanged = true;
        else if (const int idx = indexOf(show); idx >= 0) {
            m_displayCache[idx].placeCount = count;
            m_displayCache[idx].totalEpisodes = qMax(m_displayCache[idx].totalEpisodes, total);
            emit dataChanged(index(idx), index(idx));
        }
    }
    if (historyChanged) reloadHistory();
}

void LibraryProxyModel::setSourceModel(QAbstractItemModel *source) {
    QSortFilterProxyModel::setSourceModel(source);
    m_library = qobject_cast<Library *>(source);
    if (!m_library) return;
    connect(m_library, &Library::libraryTypeChanged, this, &LibraryProxyModel::restoreTabState);
    restoreTabState();
}

void LibraryProxyModel::restoreTabState() {
    if (!m_library) return;
    const int tab = m_library->displayLibraryType();
    Settings &settings = Settings::instance();
    m_restoring = true;
    setSortMode(qBound<int>(Manual, settings.value(tabKey("sort", tab), int(Manual)).toInt(), RecentlyWatched));
    setTypeFilter(qMax(0, settings.value(tabKey("type", tab), 0).toInt()));
    setHasUnwatchedEpisodesOnly(settings.value(tabKey("unwatched", tab), settings.get(Config::UnwatchedOnly)).toBool());
    m_restoring = false;
}

void LibraryProxyModel::rebuildRegex() {
    if (!m_useRegex) return;
    m_titleRegex = QRegularExpression(
        Hans::fold(m_titleFilter),
        m_caseSensitive ? QRegularExpression::NoPatternOption
                        : QRegularExpression::CaseInsensitiveOption);
}

void LibraryProxyModel::setTitleFilter(const QString &filter) {
    if (m_titleFilter == filter) return;
    beginFilterChange();
    m_titleFilter = filter;
    rebuildRegex();
    emit titleFilterChanged();
    endFilterChange();
}

void LibraryProxyModel::setUseRegex(bool enabled) {
    if (m_useRegex == enabled) return;
    beginFilterChange();
    m_useRegex = enabled;
    rebuildRegex();
    emit useRegexChanged();
    endFilterChange();
}

void LibraryProxyModel::setCaseSensitive(bool sensitive) {
    if (m_caseSensitive == sensitive) return;
    beginFilterChange();
    m_caseSensitive = sensitive;
    rebuildRegex();
    emit caseSensitiveChanged();
    endFilterChange();
}

void LibraryProxyModel::setTypeFilter(int type) {
    if (m_typeFilter == type) return;
    beginFilterChange();
    m_typeFilter = type;
    if (!m_restoring && m_library) Settings::instance().setValue(tabKey("type", m_library->displayLibraryType()), type);
    emit typeFilterChanged();
    endFilterChange();
}

void LibraryProxyModel::setHasUnwatchedEpisodesOnly(bool enabled) {
    if (m_hasUnwatchedEpisodesOnly == enabled) return;
    beginFilterChange();
    m_hasUnwatchedEpisodesOnly = enabled;
    if (!m_restoring && m_library) Settings::instance().setValue(tabKey("unwatched", m_library->displayLibraryType()), enabled);
    emit hasUnwatchedEpisodesOnlyChanged();
    endFilterChange();
}

void LibraryProxyModel::setSortMode(int mode) {
    if (m_sortMode == mode) return;
    m_sortMode = mode;
    if (!m_restoring && m_library) Settings::instance().setValue(tabKey("sort", m_library->displayLibraryType()), mode);
    sort(-1);
    if (mode != Manual) sort(0, Qt::AscendingOrder);
    emit sortModeChanged();
}

QStringList LibraryProxyModel::linksBetween(const QString &from, const QString &to) const {
    int first = -1, last = -1;
    for (int row = 0; row < rowCount(); ++row) {
        const QString link = linkAt(row);
        if (link == from) first = row;
        if (link == to) last = row;
    }
    if (first < 0 || last < 0) return {};
    QStringList links;
    for (int row = qMin(first, last); row <= qMax(first, last); ++row) links.append(linkAt(row));
    return links;
}

QStringList LibraryProxyModel::inViewOrder(const QStringList &links) const {
    QStringList shown;
    for (int row = 0; row < rowCount(); ++row)
        if (const QString link = linkAt(row); links.contains(link)) shown.append(link);
    return shown;
}

LibraryProxyModel::LibraryProxyModel(QObject *parent) : QSortFilterProxyModel(parent) {
    setDynamicSortFilter(true);
    m_collator.setNumericMode(true);
    m_collator.setCaseSensitivity(Qt::CaseInsensitive);
    // A-Z follows the app's language, not Windows'
    const auto useLanguage = [this] {
        m_collator.setLocale(QLocale(Settings::instance().uiLanguage()));
        if (m_sortMode != TitleAscending) return;
        sort(-1);
        sort(0, Qt::AscendingOrder);
    };
    useLanguage();
    connect(&Settings::instance(), &Settings::uiLanguageChanged, this, useLanguage);
}

bool LibraryProxyModel::lessThan(const QModelIndex &left, const QModelIndex &right) const {
    switch (m_sortMode) {
    case TitleAscending:
        return m_collator.compare(left.data(Library::Role::Title).toString(),
                                  right.data(Library::Role::Title).toString()) < 0;
    case MostUnwatched:
        return left.data(Library::Role::UnwatchedEpisodes).toInt() > right.data(Library::Role::UnwatchedEpisodes).toInt();
    case RecentlyWatched:
        return left.data(Library::Role::LastPlayed).toLongLong() > right.data(Library::Role::LastPlayed).toLongLong();
    default:
        return QSortFilterProxyModel::lessThan(left, right);
    }
}

bool LibraryProxyModel::filterAcceptsRow(int sourceRow, const QModelIndex &sourceParent) const {
    if (m_titleFilter.isEmpty() && m_typeFilter == 0 && !m_hasUnwatchedEpisodesOnly)
        return true;

    const auto idx = sourceModel()->index(sourceRow, 0, sourceParent);

    if (m_typeFilter != 0 && idx.data(Library::Role::ShowType).toInt() != m_typeFilter)
        return false;

    if (m_hasUnwatchedEpisodesOnly && idx.data(Library::Role::UnwatchedEpisodes).toInt() == 0)
        return false;

    if (!m_titleFilter.isEmpty()) {
        // either script finds a title
        const QString title = Hans::fold(idx.data(Library::Role::Title).toString());
        if (m_useRegex)
            return m_titleRegex.isValid() && m_titleRegex.match(title).hasMatch();
        else
            return title.contains(Hans::fold(m_titleFilter), m_caseSensitive ? Qt::CaseSensitive : Qt::CaseInsensitive);
    }

    return true;
}
