#include "library/library.h"
#include "library/store.h"
#include "library/choices.h"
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

// row by row, so the list stays where it is scrolled as a show comes back or moves to the top
void HistoryModel::setRows(QList<Row> rows) {
    if (m_rows.isEmpty() || rows.isEmpty()) {
        beginResetModel();
        m_rows = std::move(rows);
        endResetModel();
        emit countChanged();
        return;
    }
    QSet<QString> links;
    for (const Row &row : std::as_const(rows)) links.insert(row.link);
    const QList<Row> old = m_rows;
    for (const Row &row : old)
        if (!links.contains(row.link)) removeLink(row.link);
    for (qsizetype i = 0; i < rows.size(); ++i) {
        if (i >= m_rows.size() || m_rows[i].link != rows[i].link) {
            // removed and inserted, since the filter passes a move on as a whole new list
            removeLink(rows[i].link);
            beginInsertRows({}, int(i), int(i));
            m_rows.insert(i, rows[i]);
            endInsertRows();
            emit countChanged();
        } else if (m_rows[i] != rows[i]) {
            m_rows[i] = rows[i];
            emit dataChanged(index(int(i)), index(int(i)));
        }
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

QVariantMap HistoryModel::rowAt(int row) const { return rowMap(*this, row); }

int HistoryModel::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant HistoryModel::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const Row &row = m_rows[index.row()];
    switch (role) {
    case Link: return row.link;
    case Title: return row.title;
    case Cover: return row.cover;
    case Episode: return row.episode;
    case Total: return row.total;
    case ProviderName: return row.provider;
    case EpisodeTitle: return row.episodeTitle;
    case PlayedAt: return row.playedAt;
    case SearchText: return Hans::fold(row.title + QLatin1Char('\n') + row.episodeTitle);
    case Titled: return row.titled;
    case Season: return row.season;
    case Aired: return row.aired;
    case EpisodeProgress: return row.episodeProgress;
    case Duration: return row.duration;
    case WatchState: return row.watchState;
    case Day: return QDateTime::fromSecsSinceEpoch(row.playedAt).date().toString(Qt::ISODate);
    case Kind: return row.kind;
    case LibraryType: return row.libraryType;
    case Still: return row.still;
    }
    return {};
}

QHash<int, QByteArray> HistoryModel::roleNames() const {
    return {{Link, "link"}, {Title, "title"}, {Cover, "cover"},
            {Episode, "episode"}, {Total, "total"}, {ProviderName, "provider"},
            {EpisodeTitle, "episodeTitle"}, {PlayedAt, "playedAt"}, {Titled, "titled"}, {Season, "season"}, {Aired, "aired"},
            {EpisodeProgress, "episodeProgress"}, {Duration, "duration"}, {WatchState, "watchState"}, {Day, "day"},
            {Kind, "kind"}, {LibraryType, "libraryType"}, {Still, "still"}};
}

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

// a progress the store gave back differs by its rounding to a millisecond
bool sameProgress(double a, double b) { return qAbs(a - b) < 1e-5; }

// stands for an episode's link until a list names it
QString rowName(int row) { return QStringLiteral("row:%1").arg(row); }
bool isRowName(const QString &link) { return link.startsWith(QLatin1String("row:")); }

// a show, and the episode it stands at
const char kEntry[] =
    "SELECT s.link, s.title, s.cover, s.provider, s.library_type, s.total_episodes, s.show_type, s.last_played_at, s.place_count, "
    "e.link, e.row, e.season, e.number, e.watched, e.position, e.duration, e.uncounted "
    "FROM shows s LEFT JOIN episodes e ON e.show_link = s.link AND e.link = s.place ";
const char kKnown[] = "(s.library_type >= 0 OR s.last_played_at > 0)";

// unwatched counts and History's progress count main episodes, not rows
int placeThrough(int placeCount, int lastWatchedIndex) {
    return placeCount >= 0 ? placeCount : lastWatchedIndex + 1;
}

using Store::prepared;
using Store::Progress;

const char kSaveEpisode[] =
    "INSERT INTO episodes (show_link, link, row, season, number, title, titled, aired_at, still, watched, position, duration, uncounted) "
    "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(show_link, link) DO UPDATE SET "
    "watched = excluded.watched, position = excluded.position, duration = excluded.duration, uncounted = excluded.uncounted";
const char kDescribeEpisode[] =
    ", row = excluded.row, season = excluded.season, number = excluded.number, title = excluded.title, titled = excluded.titled, "
    "aired_at = excluded.aired_at, still = excluded.still";

// counting, a migration and an Undo all add to an hour's row rather than replace it
const char kAddWatchTime[] =
    " ON CONFLICT(day, hour, show_link) DO UPDATE SET "
    "seconds = seconds + excluded.seconds, content_seconds = content_seconds + excluded.content_seconds, "
    "skipped_seconds = skipped_seconds + excluded.skipped_seconds, finished = finished + excluded.finished, "
    "completed = MAX(completed, excluded.completed)";

// pasted links ("videos", "paste/<site>") lack a provider too, yet are no local files
const char kLocalRow[] = "(IFNULL(s.provider, '') = '' AND w.show_link NOT LIKE 'http%' AND w.show_link <> 'videos' "
                         "AND w.show_link NOT LIKE 'paste/%')";

// a play since keeps its place, and what History dropped is as it was
const char kPutShowBack[] =
    " ON CONFLICT(link) DO UPDATE SET hidden = CASE last_played_at WHEN 0 THEN excluded.hidden ELSE 0 END, "
    "last_played_at = MAX(last_played_at, excluded.last_played_at), "
    "place_count = CASE place WHEN '' THEN excluded.place_count ELSE place_count END, "
    "place = CASE place WHEN '' THEN excluded.place ELSE place END";
// the higher of the two, but one that dropShow cleared (played at 1) is as it was
#define AOWAVE_THEIRS "CASE WHEN last_played_at = 1 OR excluded.watched > watched OR (excluded.watched = watched AND " \
    "excluded.position * 1.0 / MAX(1, ABS(excluded.duration)) > position * 1.0 / MAX(1, ABS(duration))) THEN excluded."
const char kPutMarkBack[] =
    " ON CONFLICT(show_link, link) DO UPDATE SET "
    "watched = " AOWAVE_THEIRS "watched ELSE watched END, position = " AOWAVE_THEIRS "position ELSE position END, "
    "duration = " AOWAVE_THEIRS "duration ELSE duration END, uncounted = " AOWAVE_THEIRS "uncounted ELSE uncounted END, "
    "last_played_at = CASE last_played_at WHEN 1 THEN excluded.last_played_at ELSE MAX(last_played_at, excluded.last_played_at) END";
#undef AOWAVE_THEIRS

bool runQuery(QSqlQuery &query, const char *what) {
    if (query.exec()) return true;
    logError() << "Library" << what << query.lastError().text();
    return false;
}

QVariant firstValue(const QSqlDatabase &db, const QString &sql, const QVariantList &binds = {}) {
    QSqlQuery query = prepared(db, sql, binds);
    return (query.exec() && query.next()) ? query.value(0) : QVariant();
}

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
    // the other lists' counts are read along with it
    connect(this, &Library::libraryChanged, this, &Library::displayedCountChanged);
    connect(this, &Library::displayedCountChanged, this, &Library::displayedUnwatchedChanged);
    connect(this, &QAbstractItemModel::dataChanged, this, &Library::displayedUnwatchedChanged);
    initDatabase();
    refreshDisplayCache();
    m_watchedFraction = Settings::instance().watchedFraction();
    reloadHistory();
    // History's list chips follow the library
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
        while (!m_waitingFetches.isEmpty()) {
            const WaitingFetch next = m_waitingFetches.takeFirst();
            m_userRefresh = std::exchange(m_pendingUserRefresh, false);
            const int started = m_fetchesStarted;
            fetchUnwatchedEpisodes(next.type, next.forced);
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

int Library::displayedUnwatched() const {
    int sum = 0;
    for (int row = 0; row < rowCount(); ++row) sum += qMax(0, data(index(row), Role::UnwatchedEpisodes).toInt());
    return sum;
}

QVariant Library::data(const QModelIndex &index, int role) const {
    if (index.row() < 0 || index.row() >= m_displayCache.size()) return {};
    const LibraryEntry &e = m_displayCache[index.row()];
    switch (role) {
    case Role::Title: return e.title;
    case Role::Cover: return e.cover;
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
    finish();
}

void Library::finish() {
    disconnect(&m_fetchWatcher, nullptr, this, nullptr);
    m_cancel.cancel();
    m_shutdown.cancel();
    waitFor(m_fetchWatcher, "Library episode-count fetch");
    countPool().waitForDone();
    Choices::instance().close();
    m_db.close();
    m_db = QSqlDatabase();
    QSqlDatabase::removeDatabase(kConnectionName);
}

void Library::initDatabase() {
    QString err;
    m_db = Store::open(kConnectionName, &err);
    Choices::instance().open(m_db);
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
    entry.totalEpisodes    = query.value(5).toInt();
    entry.showType         = query.value(6).toInt();
    entry.lastPlayed       = query.value(7).toLongLong();
    entry.placeCount       = query.value(8).toInt();
    entry.valid            = true;
    if (query.isNull(9)) return entry;
    if (const QString place = query.value(9).toString(); !isRowName(place)) entry.lastWatchedLink = place;
    entry.lastWatchedIndex = query.value(10).toInt();
    entry.placeSeason      = query.value(11).toInt();
    entry.placeNumber      = query.value(12).toDouble();
    entry.progress         = Progress::read(query, 13).fraction();
    return entry;
}

QVariantList Library::findShows(const QString &text, int limit) const {
    const QString needle = Hans::fold(text.trimmed());
    if (needle.isEmpty()) return {};
    // matched here rather than by LIKE, so either script finds a title
    QSqlQuery query = prepared(m_db, R"(
        SELECT title, link, provider, library_type FROM shows
        WHERE library_type >= 0 OR (last_played_at > 0 AND hidden = 0))");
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
    matches.resize(qMin(matches.size(), qsizetype(limit)));
    QVariantList found;
    for (Match &match : matches) {
        for (int row = 0; row < m_history.rowCount(); ++row) {
            if (m_history.linkAt(row) != match.row.value("link").toString()) continue;
            match.row.insert("watchState", m_history.index(row).data(HistoryModel::WatchState));
            break;
        }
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
    // only the newest unread failure stays, since offline every episode fails
    QSqlQuery older = prepared(m_db, "DELETE FROM notifications WHERE kind = 'tracker' AND seen = 0 AND link = ? "
                                     "AND message LIKE ?",
                               {showLink, message.arg(tracker, QStringLiteral("%"), QStringLiteral("%"))});
    runQuery(older, "Failed to replace a tracker notification:");
    addNotification(QStringLiteral("tracker"), entry.valid ? entry.title : tracker,
                    message.arg(tracker, QString::number(episode), error), showLink,
                    entry.valid ? entry.provider : QString());
}

void Library::notifyDownloaded(const QString &path, const QString &title, const QString &show) {
    const QString folder = QFileInfo(path).path();
    Arrived &arrived = m_arrived[show.isEmpty() ? path : folder];
    QSqlQuery unread = prepared(m_db, "DELETE FROM notifications WHERE id = ? AND seen = 0", {arrived.id});
    if (!runQuery(unread, "Failed to replace a download's notification:") || unread.numRowsAffected() == 0) arrived.files = 0;
    ++arrived.files;
    arrived.id = arrived.files == 1 ? addNotification(QStringLiteral("download"), title, tr("Downloaded"), path)
                                    : addNotification(QStringLiteral("downloads"), show, tr("Downloaded %1 episodes").arg(arrived.files), folder);
}

QStringList Library::freshShows() const {
    // with History off nothing says when a show was played, only that all of it is seen
    QSqlQuery query = prepared(m_db, "SELECT DISTINCT n.link FROM notifications n JOIN shows s ON s.link = n.link "
                                     "LEFT JOIN episodes e ON e.show_link = s.link AND e.link = s.place "
                                     "WHERE n.kind = 'episode' AND s.library_type >= 0 AND n.at > s.last_played_at AND s.total_episodes > "
                                     "CASE WHEN s.place_count >= 0 THEN s.place_count ELSE IFNULL(e.row, -1) + 1 END");
    QStringList links;
    if (!runQuery(query, "Failed to read notifications:")) return links;
    while (query.next()) links << query.value(0).toString();
    return links;
}

int Library::unseenNotifications() const {
    return firstValue(m_db, "SELECT COUNT(*) FROM notifications WHERE seen = 0").toInt();
}

void Library::markNotificationsSeen() {
    if (unseenNotifications() == 0) return;
    QSqlQuery update = prepared(m_db, "UPDATE notifications SET seen = 1 WHERE seen = 0");
    if (runQuery(update, "Failed to mark notifications seen:")) emit notificationsChanged();
}

QVariantList Library::clearNotifications(qint64 upToId) {
    QVariantList cleared = notifications();
    cleared.removeIf([upToId](const QVariant &row) { return upToId >= 0 && row.toMap().value(QStringLiteral("id")).toLongLong() > upToId; });
    QSqlQuery clear = prepared(m_db, "DELETE FROM notifications WHERE ? < 0 OR id <= ?", {upToId, upToId});
    if (!runQuery(clear, "Failed to clear notifications:")) return {};
    emit notificationsChanged();
    return cleared;
}

void Library::restoreNotifications(const QVariantList &rows) {
    for (const QVariant &kept : rows) {
        const QVariantMap row = kept.toMap();
        QSqlQuery insert = prepared(m_db, "INSERT OR IGNORE INTO notifications (id, kind, title, message, link, provider, at, seen) "
                                          "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                                    {row["id"], row["kind"], row["title"], row["message"], row["link"], row["provider"], row["at"], row["seen"].toInt()});
        if (!runQuery(insert, "Failed to restore a notification:")) break;
    }
    if (!rows.isEmpty()) emit notificationsChanged();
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
    QSqlQuery query = prepared(m_db, QLatin1String(kEntry) + QLatin1String("WHERE s.library_type >= 0 AND ? IN (-1, s.library_type) "
                                                                           "ORDER BY s.library_type, s.sort_order"),
                               {m_allLists ? -1 : m_displayLibraryType});
    if (!runQuery(query, "Failed to load display cache:")) return;
    while (query.next())
        m_displayCache.push_back(entryFromQuery(query));
}

LibraryEntry Library::entryWhere(const QString &link, const char *which) const {
    QSqlQuery query = prepared(m_db, QLatin1String(kEntry) + QLatin1String("WHERE s.link = ? AND ") + QLatin1String(which), {link});
    return runQuery(query, "Failed to read a show:") && query.next() ? entryFromQuery(query) : LibraryEntry();
}

LibraryEntry Library::entryForLink(const QString &link) const { return entryWhere(link, "s.library_type >= 0"); }

LibraryEntry Library::historyEntry(const QString &link) const { return entryWhere(link, "s.last_played_at > 0"); }

// the library's or History's, whichever holds it
LibraryEntry Library::knownEntry(const QString &link) const { return entryWhere(link, kKnown); }

bool Library::migrate(const QString &oldLink, const QString &newLink, const QString &title,
                             const QString &cover, const QString &provider, int showType,
                             int lastWatchedIndex, int totalEpisodes, bool keepProgress, const PlaylistItem *list) {
    if (oldLink.isEmpty() || newLink.isEmpty()) return false;
    if (newLink != oldLink && linkExists(newLink)) return false;
    const LibraryEntry was = entryForLink(oldLink);
    if (!was.valid || !m_db.transaction()) return false;
    const auto run = [this](const QString &sql, const QVariantList &binds) {
        QSqlQuery query = prepared(m_db, sql, binds);
        return runQuery(query, "Failed to move a show:");
    };
    // a show without a place, or taken out of History, stays where it was played under its new link
    const bool shelved = firstValue(m_db, "SELECT hidden FROM shows WHERE link = ?", {oldLink}).toBool();
    const LibraryEntry played = newLink == oldLink || (was.lastWatchedIndex >= 0 && !shelved) ? LibraryEntry() : historyEntry(newLink);
    if (played.lastWatchedIndex >= 0) lastWatchedIndex = played.lastWatchedIndex;
    bool ok = true;
    if (newLink != oldLink) {
        // the later play of the two, but one taken out of History never replaces one still in it
        ok = run(QStringLiteral("UPDATE shows SET (last_played_at, hidden) = (SELECT last_played_at, hidden FROM shows WHERE link = ?) "
                                "WHERE link = ? AND EXISTS (SELECT 1 FROM shows AS new WHERE new.link = ? AND new.last_played_at > 0 "
                                "AND (shows.last_played_at = 0 OR new.hidden < shows.hidden "
                                "OR (new.hidden = shows.hidden AND new.last_played_at > shows.last_played_at)))"), {newLink, oldLink, newLink})
             && run(QStringLiteral("DELETE FROM shows WHERE link = ?"), {newLink});
    }
    // the place's progress goes along to the same episode, unless that got further under the new link
    const auto episode = list ? list->at(lastWatchedIndex) : nullptr;
    const bool brought = keepProgress && played.lastWatchedIndex < 0
                         && was.progress > storedMark(newLink, episode ? episode->link : QString(), lastWatchedIndex);
    const bool sameList = !list && was.provider == provider && was.lastWatchedIndex == lastWatchedIndex;
    ok = ok && run(QStringLiteral("UPDATE shows SET link = ?, title = ?, cover = ?, provider = ?, show_type = ?, total_episodes = ?, "
                                  "place = '', place_count = -1 WHERE link = ?"),
                   {newLink, title, cover, provider, showType, totalEpisodes, oldLink});
    const QString place = !ok || lastWatchedIndex < 0 ? QString()
                                                      : saveEpisode(newLink, lastWatchedIndex, brought ? std::optional(was.progress) : std::nullopt, 0, episode.data(),
                                                                    sameList ? was.lastWatchedLink : QString());
    ok = ok && (lastWatchedIndex < 0 || !place.isEmpty())
         && run(QStringLiteral("UPDATE shows SET place = ? WHERE link = ?"), {place, newLink})
         && run(QStringLiteral("DELETE FROM tracker_links WHERE show_link = ? AND service IN "
                               "(SELECT service FROM tracker_links WHERE show_link = ?) AND show_link <> ?"), {newLink, oldLink, oldLink})
         && run(QStringLiteral("UPDATE tracker_links SET show_link = ? WHERE show_link = ?"), {newLink, oldLink});
    if (newLink != oldLink)
        ok = ok && run(QStringLiteral("UPDATE notes SET text = text || char(10, 10) || (SELECT text FROM notes WHERE show_link = ?) "
                                      "WHERE show_link = ? AND EXISTS (SELECT 1 FROM notes WHERE show_link = ?)"), {newLink, oldLink, newLink})
             && run(QStringLiteral("UPDATE OR REPLACE notes SET show_link = ? WHERE show_link = ?"), {newLink, oldLink})
             && run(QStringLiteral("UPDATE photos SET show_link = ? WHERE show_link = ?"), {newLink, oldLink})
             && run(QStringLiteral("UPDATE OR REPLACE stickers SET why = ? WHERE why = ? AND kind IN ('season', 'ten')"), {newLink, oldLink})
             && run(QLatin1String("INSERT INTO watch_time (day, hour, show_link, seconds, content_seconds, skipped_seconds, finished, completed) "
                                  "SELECT day, hour, ?, seconds, content_seconds, skipped_seconds, finished, completed "
                                  "FROM watch_time WHERE show_link = ?") + QLatin1String(kAddWatchTime), {newLink, oldLink})
             && run(QStringLiteral("DELETE FROM watch_time WHERE show_link = ?"), {oldLink});
    if (!ok || !m_db.commit()) { m_db.rollback(); return false; }

    // a queued copy plays on under the new link before anything loads it again
    if (newLink != oldLink && m_historyMeta.contains(oldLink))
        m_historyMeta.insert(newLink, {title, cover, provider, totalEpisodes, showType, m_historyMeta.take(oldLink).ended});
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit libraryChanged();
    if (newLink != oldLink) emit watchTimeChanged();
    reloadHistory();
    return true;
}

// a Bilibili chart names the season alone, ss 33802 for the saved 28229233 33802
QString Library::rowLink(const QString &link) const {
    if (!link.startsWith(QLatin1String("ss ")) || linkExists(link)) return link;
    const QString row = firstValue(m_db, QLatin1String("SELECT link FROM shows s WHERE provider = ? AND link LIKE ? AND link NOT LIKE 'ss %' AND ")
                                             + QLatin1String(kKnown) + QLatin1String(" ORDER BY library_type < 0 LIMIT 1"),
                                   {QStringLiteral("哔哩哔哩"), QString(QLatin1Char('%') + link.mid(2))}).toString();
    return row.isEmpty() ? link : row;
}

void Library::relink(const QString &asked, const QString &link) {
    const LibraryEntry row = asked == link ? LibraryEntry{} : entryForLink(asked);
    if (!row.valid) return;
    // the row itself, since remove() takes the asked link as another name of the one that stays
    if (linkExists(link)) {
        removeRow(asked);
        return;
    }
    const LibraryEntry played = historyEntry(link);
    const LibraryEntry &place = played.valid ? played : row;
    migrate(asked, link, row.title, row.cover, row.provider, row.showType, place.lastWatchedIndex, row.totalEpisodes, !played.valid);
}

int Library::downloadedSeason(const QString &showLink, const QString &episodeLink) const {
    return firstValue(m_db, "SELECT season FROM finished_downloads WHERE show_link = ? AND episode_link = ?", {showLink, episodeLink}).toInt();
}

QList<Library::TrackerRow> Library::trackerRows(const QString &showLink, const QString &service) const {
    QSqlQuery query = prepared(m_db, "SELECT remote_id, title, status, begins, progress, total, score, via, mal_id, alone, updated_at "
                                     "FROM tracker_links WHERE show_link = ? AND service = ? AND remote_id <> '' ORDER BY begins, rowid",
                               {showLink, service});
    QList<TrackerRow> rows;
    if (runQuery(query, "Failed to read the tracker links:"))
        while (query.next())
            rows.append({query.value(0).toString(), query.value(1).toString(), query.value(2).toString(), query.value(3).toInt(),
                         query.value(4).toInt(), query.value(5).toInt(), query.value(6).toDouble(), query.value(7).toString(),
                         query.value(8).toString(), query.value(9).toBool(), query.value(10).toLongLong()});
    return rows;
}

void Library::setTrackerRows(const QString &showLink, const QString &service, const QList<TrackerRow> &rows, bool unlinked) {
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not start writing tracker links:" << m_db.lastError().text();
        return;
    }
    QSqlQuery clear = prepared(m_db, "DELETE FROM tracker_links WHERE show_link = ? AND service = ?", {showLink, service});
    bool ok = runQuery(clear, "Failed to clear the tracker links:");
    QList<TrackerRow> kept = rows;
    // a row without a number says it was unlinked by hand, so nothing links it again by itself
    if (rows.isEmpty() && unlinked) kept.append({QString::fromLatin1(""), {}, {}, 1, 0, 0, 0, {}, {}, false, QDateTime::currentSecsSinceEpoch()});
    for (const TrackerRow &row : std::as_const(kept)) {
        if (!ok) break;
        QSqlQuery insert = prepared(m_db,
            "INSERT OR REPLACE INTO tracker_links (show_link, service, remote_id, title, status, begins, progress, total, score, via, "
            "mal_id, alone, updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
            {showLink, service, row.remoteId, row.title, row.status, row.begins, row.progress, row.total, row.score, row.via,
             row.malId, row.alone, row.readAt});
        ok = runQuery(insert, "Failed to write a tracker link:");
    }
    if (!ok || !m_db.commit()) m_db.rollback();
}

int Library::linkedShows(const QString &service) const {
    return firstValue(m_db, "SELECT COUNT(DISTINCT show_link) FROM tracker_links WHERE service = ? AND remote_id <> ''", {service}).toInt();
}

bool Library::trackerUnlinked(const QString &showLink, const QString &service) const {
    return firstValue(m_db, "SELECT 1 FROM tracker_links WHERE show_link = ? AND service = ? AND remote_id = ''",
                      {showLink, service}).toBool();
}

Library::SyncState Library::syncState(const QString &episodeLink, const QString &service) const {
    QSqlQuery query = prepared(m_db, "SELECT base_pos, pushed_pos FROM sync_state "
                                     "WHERE episode_link = ? AND service = ?", {episodeLink, service});
    SyncState state;
    if (query.exec() && query.next()) {
        state.basePos   = query.value(0).toDouble();
        state.pushedPos = query.value(1).toDouble();
        state.valid = true;
    }
    return state;
}

void Library::setSyncState(const QString &episodeLink, const QString &service, const SyncState &state) {
    QSqlQuery query = prepared(m_db,
        "INSERT INTO sync_state (episode_link, service, base_pos, pushed_pos) "
        "VALUES (?,?,?,?) ON CONFLICT(episode_link, service) DO UPDATE SET "
        "base_pos=excluded.base_pos, pushed_pos=excluded.pushed_pos",
        {episodeLink, service, state.basePos, state.pushedPos});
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
    QSqlQuery query = prepared(m_db, QLatin1String(
        "SELECT s.link, s.title, s.cover, s.provider, s.library_type, s.total_episodes, s.show_type, s.last_played_at, s.place_count, s.next_at, "
        "e.row, e.season, e.number, e.title, e.titled, e.aired_at, e.still, e.watched, e.position, e.duration, e.uncounted "
        "FROM shows s LEFT JOIN episodes e ON e.show_link = s.link AND e.link = s.place "
        "WHERE s.last_played_at > 0 AND s.hidden = 0 ORDER BY s.last_played_at DESC LIMIT ?"), {limit > 0 ? limit : -1});
    if (!runQuery(query, "Failed to read History:")) return;
    const qint64 now = QDateTime::currentSecsSinceEpoch(), today = QDate::currentDate().startOfDay().toSecsSinceEpoch();
    QList<HistoryModel::Row> rows;
    while (query.next()) {
        const bool placed = !query.isNull(10);
        const int lwi = placed ? query.value(10).toInt() : -1, total = query.value(5).toInt();
        const Progress progress = Progress::read(query, 17);
        const double raw = placed ? progress.fraction() : 0;
        const double watched = raw >= m_watchedFraction ? 1.0 : raw;
        const int through = placeThrough(query.value(8).toInt(), lwi);
        // an unnumbered episode (a migrated show's) shows its place instead, a titled one its name
        const double number = query.value(12).toDouble();
        const bool titled = placed && query.value(14).toBool();
        const bool allWatched = watched >= 1.0 && total > 0 && through >= total;
        // a guessed day is below zero, and only Watching's are kept up
        const qint64 next = query.value(4).toInt() == Watching ? query.value(9).toLongLong() : 0;
        HistoryModel::Row row{query.value(0).toString(), query.value(1).toString(), query.value(2).toString(),
                              query.value(3).toString(), !placed ? -1 : titled ? -1 : number < 0 ? lwi + 1 : number, total,
                              query.value(13).toString(), query.value(7).toLongLong(), titled,
                              titled ? query.value(15).toLongLong() : 0};
        row.episodeProgress = raw;
        row.duration = progress.seconds();
        row.watchState = !placed ? QStringLiteral("notStarted")
                       : watched < 1.0 ? QStringLiteral("resume")
                       : !allWatched ? QStringLiteral("next")
                       : next > now || next <= -today ? QStringLiteral("caughtUp") : QStringLiteral("finished");
        row.kind = historyKind(row.link, row.provider, query.value(6).toInt());
        row.libraryType = query.value(4).toInt();
        row.still = query.value(16).toString();
        if (!titled) row.season = query.value(11).toInt();
        rows.append(row);
    }
    m_history.setRows(std::move(rows));
    emit ongoingChanged();
    syncLastPlayed();
}

QVariantMap Library::finishedShow(const QString &link) const {
    for (int row = 0; row < m_history.rowCount(); ++row) {
        const QModelIndex at = m_history.index(row);
        if (at.data(HistoryModel::Link).toString() != link) continue;
        // History knows release days of Watching alone, so the show's own word counts as well
        if (at.data(HistoryModel::WatchState).toString() != QLatin1String("finished") || m_historyMeta.value(link).ended == 0) break;
        QVariantMap show{{"link", link}, {"provider", at.data(HistoryModel::ProviderName)}, {"title", at.data(HistoryModel::Title)},
                         {"cover", at.data(HistoryModel::Cover)}, {"episodes", at.data(HistoryModel::Total)}};
        QSqlQuery query = prepared(m_db, "SELECT julianday(MAX(day)) - julianday(MIN(day)) + 1, SUM(seconds) FROM watch_time WHERE show_link = ?", {link});
        if (runQuery(query, "Failed to read how long a show took:") && query.next()) {
            show.insert(QStringLiteral("days"), qRound(query.value(0).toDouble()));
            show.insert(QStringLiteral("seconds"), query.value(1).toDouble());
        }
        QVariantMap seen;
        QSqlQuery days = prepared(m_db, "SELECT row, last_played_at * 1000 FROM episodes WHERE show_link = ? AND row >= 0 AND last_played_at > 1", {link});
        if (runQuery(days, "Failed to read when a show's episodes were watched:"))
            while (days.next()) seen.insert(days.value(0).toString(), days.value(1));
        show.insert(QStringLiteral("seen"), seen);
        return show;
    }
    return {};
}

QVariantList Library::ongoing() const {
    QVariantList rows;
    for (int row = 0; row < m_history.rowCount() && rows.size() < 4; ++row) {
        const QModelIndex at = m_history.index(row);
        const QString state = at.data(HistoryModel::WatchState).toString(), provider = at.data(HistoryModel::ProviderName).toString();
        if ((state != QLatin1String("resume") && state != QLatin1String("next")) || at.data(HistoryModel::LibraryType).toInt() == Dropped)
            continue;
        // a folder plays again, a pasted link's list lasts only while the app runs
        if (provider.isEmpty() ? !QDir::isAbsolutePath(at.data(HistoryModel::Link).toString()) : !ProviderList::byName(provider)) continue;
        rows << rowMap(m_history, row);
    }
    return rows;
}

void Library::syncLastPlayed() {
    QHash<QString, qint64> playedAt;
    QSqlQuery query(m_db);
    if (query.exec(QStringLiteral("SELECT link, last_played_at FROM shows WHERE last_played_at > 0")))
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
    const QString link = rowLink(show.link);
    if (const int old = libraryTypeOf(link); old >= 0) {
        if (old != libraryType) changeLibraryType(link, libraryType);
        return true;
    }
    const auto playlist = show.playlist();
    const int row = playlist ? playlist->placeIndex() : -1;
    const auto at = row >= 0 ? playlist->at(row) : nullptr;
    const QString providerName = show.provider ? show.provider->name() : QString();
    const bool atomic = m_db.transaction();
    const QString place = at ? saveEpisode(link, row, at->mark(), 0, at.data()) : QString();
    // a Browse result has no list, so what History knows of its place and count stays
    QSqlQuery insert = prepared(m_db, R"(
        INSERT INTO shows (link, title, provider, cover, show_type, total_episodes, place, place_count, library_type, sort_order)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, (SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?))
        ON CONFLICT(link) DO UPDATE SET title = excluded.title,
            provider = CASE excluded.provider WHEN '' THEN provider ELSE excluded.provider END,
            cover = CASE excluded.cover WHEN '' THEN cover ELSE excluded.cover END,
            show_type = CASE excluded.show_type WHEN 0 THEN show_type ELSE excluded.show_type END,
            total_episodes = CASE excluded.total_episodes WHEN 0 THEN total_episodes ELSE excluded.total_episodes END,
            place_count = CASE excluded.place WHEN '' THEN place_count ELSE excluded.place_count END,
            place = CASE excluded.place WHEN '' THEN place ELSE excluded.place END,
            library_type = excluded.library_type, sort_order = excluded.sort_order
    )", {link, show.title, providerName, show.coverUrl, show.type, playlist ? playlist->episodeCount() : 0, place,
         playlist ? playlist->placeCount(row, m_watchedFraction) : -1, libraryType, libraryType});
    if (!runQuery(insert, "Failed to insert show to DB:") || (atomic && !m_db.commit())) {
        m_db.rollback();
        return false;
    }
    if (m_allLists || libraryType == m_displayLibraryType) {
        const int insertIndex = m_displayCache.size();
        beginInsertRows(QModelIndex(), insertIndex, insertIndex);
        m_displayCache.push_back(entryForLink(link));
        endInsertRows();
    }
    if (!playlist || playlist->episodeCount() <= 0) fetchEpisodeCount(link, providerName, libraryType);
    emit libraryChanged();
    return true;
}

bool Library::linkExists(const QString &link) const { return libraryTypeIn(link) >= 0; }

int Library::libraryTypeIn(const QString &link) const {
    const QVariant type = link.isEmpty() ? QVariant() : firstValue(m_db, "SELECT library_type FROM shows WHERE link = ?", {link});
    return type.isNull() ? -1 : type.toInt();
}

int Library::count(int libraryType) const {
    if (libraryType == -1) return m_displayCache.size();
    if (!m_allLists && libraryType == m_displayLibraryType)
        return m_displayCache.size();
    return firstValue(m_db, "SELECT COUNT(*) FROM shows WHERE library_type = ?",
                      {libraryType}).toInt();
}

QVariantList Library::inOneGo(const QStringList &links, const std::function<QVariantList(const QString &)> &change) {
    const bool atomic = links.size() > 1 && m_db.transaction();
    QVariantList rows;
    m_gathering = true;
    for (const QString &link : links) rows += change(link);
    m_gathering = false;
    if (atomic && !m_db.commit()) {
        logError() << "Library" << "Could not save the change to" << links.size() << "shows:" << m_db.lastError().text();
        m_db.rollback();
        reloadFromStore();
        return {};
    }
    if (!rows.isEmpty()) emit libraryChanged();
    return rows;
}

QVariantList Library::remove(const QString &link) { return removeRow(rowLink(link)); }

QVariantList Library::remove(const QStringList &links) {
    return inOneGo(links, [this](const QString &link) { return remove(link); });
}

QVariantList Library::removeRow(const QString &link) {
    // an empty link would read every row as this show's
    if (link.isEmpty() || !linkExists(link)) return {};
    const QVariantList rows = rowsWhere(QStringLiteral("shows"), QStringLiteral("link = ?"), {link});
    // the row stays until the next start, so a place saved while it is gone is there for an Undo
    QSqlQuery query = prepared(m_db, "UPDATE shows SET library_type = -1 WHERE link = ?", {link});
    if (!runQuery(query, "Failed to remove a show:")) return {};

    if (const int row = indexOf(link); row >= 0) {
        beginRemoveRows(QModelIndex(), row, row);
        m_displayCache.removeAt(row);
        endRemoveRows();
    }
    if (!m_gathering) emit libraryChanged();
    return rows;
}

QVariantList Library::rowsWhere(const QString &table, const QString &which, const QVariantList &binds) const {
    QSqlQuery query = prepared(m_db, QStringLiteral("SELECT * FROM %1 WHERE %2").arg(table, which), binds);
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
    // names go into the SQL, so only these tables and plain column names pass; History is a side of shows
    static const QHash<QString, QString> putBack{
        {QStringLiteral("shows"), QStringLiteral(" ON CONFLICT(link) DO UPDATE SET library_type = excluded.library_type, sort_order = excluded.sort_order")},
        {QStringLiteral("history"), QString::fromLatin1(kPutShowBack)},
        {QStringLiteral("episodes"), QString::fromLatin1(kPutMarkBack)},
        {QStringLiteral("watch_time"), QString::fromLatin1(kAddWatchTime)},
        {QStringLiteral("files"), QStringLiteral(" ON CONFLICT DO NOTHING")}, {QStringLiteral("sync_state"), QStringLiteral(" ON CONFLICT DO NOTHING")},
        {QStringLiteral("notes"), QStringLiteral(" ON CONFLICT DO NOTHING")}, {QStringLiteral("photos"), QStringLiteral(" ON CONFLICT DO NOTHING")},
        {QStringLiteral("stickers"), QStringLiteral(" ON CONFLICT DO NOTHING")}};
    if (!putBack.contains(table) || rows.isEmpty()) return;
    static const QRegularExpression plainName(QStringLiteral("^[a-z_]+$"));
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not start restoring rows:" << m_db.lastError().text();
        return;
    }
    const bool shows = table == QLatin1String("shows"), history = table == QLatin1String("history");
    for (const QVariant &value : rows) {
        QVariantMap row = value.toMap();
        // the show may have taken its season's full link since
        if (shows) row.insert(QStringLiteral("link"), rowLink(row.value(QStringLiteral("link")).toString()));
        const QStringList columns = row.keys();
        bool ok = !columns.isEmpty() && std::all_of(columns.cbegin(), columns.cend(),
                                                    [](const QString &name) { return plainName.match(name).hasMatch(); });
        if (ok) {
            QSqlQuery insert(m_db);
            insert.prepare(QStringLiteral("INSERT INTO %1 (%2) VALUES (%3)%4")
                               .arg(history ? QStringLiteral("shows") : table, columns.join(QLatin1Char(',')),
                                    QStringList(columns.size(), QStringLiteral("?")).join(QLatin1Char(',')), putBack.value(table)));
            for (const QString &column : columns) insert.addBindValue(row.value(column));
            ok = runQuery(insert, "Failed to restore a row:");
        }
        if (!ok) {
            m_db.rollback();
            return;
        }
    }
    if (!m_db.commit()) {
        logError() << "Library" << "Could not restore rows:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    if (history) reloadHistory();
    if (table == QLatin1String("watch_time")) emit watchTimeChanged();
    if (!shows) return;
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit displayedCountChanged();
    emit libraryChanged();
}

QVariantMap Library::placeOf(const QString &link) const {
    return rowsWhere(QStringLiteral("shows"), QStringLiteral("link = ?"), {link}).value(0).toMap();
}

void Library::restorePlace(const QString &link, const QVariantMap &place) {
    if (link.isEmpty() || place.isEmpty()) return;
    QSqlQuery query = prepared(m_db, "UPDATE shows SET place = ?, place_count = ? WHERE link = ?",
                               {place.value(QStringLiteral("place")), place.value(QStringLiteral("place_count")), link});
    if (!runQuery(query, "Failed to restore the place:")) return;
    reloadHistory();
    refreshEntry(link);
}

void Library::refreshEntry(const QString &link) {
    const int at = indexOf(link);
    if (at < 0) return;
    m_displayCache[at] = entryForLink(link);
    emit dataChanged(index(at), index(at));
}

void Library::move(const QString &link, int to) {
    const int list = libraryTypeOf(link);
    const bool open = !m_allLists && list == m_displayLibraryType;
    QStringList links;
    if (open) {
        for (const LibraryEntry &entry : std::as_const(m_displayCache)) links << entry.link;
    } else {
        QSqlQuery query = prepared(m_db, "SELECT link FROM shows WHERE library_type = ? ORDER BY sort_order", {list});
        if (!runQuery(query, "Failed to read a list's order:")) return;
        while (query.next()) links << query.value(0).toString();
    }
    const int from = int(links.indexOf(link));
    if (from < 0 || to < 0 || to >= links.size() || from == to) return;
    links.move(from, to);

    if (!m_db.transaction()) return;
    QSqlQuery update(m_db);
    update.prepare("UPDATE shows SET sort_order = ? WHERE link = ?");
    for (int i = 0; i < links.size(); ++i) {
        update.addBindValue(i);
        update.addBindValue(links[i]);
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
    if (!open) return;

    beginMoveRows(QModelIndex(), from, from, QModelIndex(), to + (to > from ? 1 : 0));
    m_displayCache.move(from, to);
    endMoveRows();
}

// what an episode goes by: its list's word, its own record, a download of it, else its row
QString Library::episodeLinkAt(const QString &show, int row) const {
    if (const auto item = episodeAt(show, row); item && !item->link.isEmpty()) return item->link;
    const QString link = row < 0 ? QString() : firstValue(m_db,
        "SELECT link FROM (SELECT link, link LIKE 'row:%' AS late FROM episodes WHERE show_link = ? AND row = ? UNION ALL "
        "SELECT episode_link, 0 FROM finished_downloads WHERE show_link = ? AND row = ? AND episode_link <> '') ORDER BY late LIMIT 1",
        {show, row, show, row}).toString();
    return link.isEmpty() ? rowName(row) : link;
}

QString Library::saveEpisode(const QString &show, int row, std::optional<double> mark, double seconds, const PlaylistItem *item, const QString &known) {
    const auto open = item ? nullptr : episodeAt(show, row);
    if (!item) item = open.data();
    const QString link = item && !item->link.isEmpty() ? item->link : known.isEmpty() ? episodeLinkAt(show, row) : known;
    QSqlQuery there = prepared(m_db, QLatin1String("SELECT ") + QLatin1String(Store::kProgress) + QLatin1String(" FROM episodes WHERE show_link = ? AND link = ?"),
                               {show, link});
    if (!runQuery(there, "Failed to read an episode:")) return {};
    const Progress was = there.next() ? Progress::read(there, 0) : Progress();
    there.finish();
    int season = item ? item->season : 0;
    double number = item ? double(item->number) : -1;
    if (!item) {
        QSqlQuery file = prepared(m_db, "SELECT season, number FROM finished_downloads WHERE show_link = ? AND episode_link = ?", {show, link});
        if (file.exec() && file.next()) {
            season = file.value(0).toInt();
            number = file.value(1).toDouble();
        }
    }
    QSqlQuery save = prepared(m_db, item ? QLatin1String(kSaveEpisode) + QLatin1String(kDescribeEpisode) : QString::fromLatin1(kSaveEpisode),
                              QVariantList{show, link, row, season, number, item ? item->name : QString(), item && item->titled,
                                           item ? item->airedAt : 0, item ? item->thumbnail : QString()}
                                  + (mark ? Progress::of(*mark, seconds, was.duration) : was).binds());
    return runQuery(save, "Failed to save an episode:") ? link : QString();
}

void Library::updateProgress(const QString &link, int lastWatchedIndex, double progress, double duration) {
    if (link.isEmpty() || !std::isfinite(progress)) return;
    const auto list = m_lists.value(link).toStrongRef();
    // an open list's place follows the saved one, though its pointer may look back
    if (list) lastWatchedIndex < 0 ? list->keepNoPlace() : list->keepPlace(lastWatchedIndex);
    // an unchanged progress is not set again, which would lose where a replay stands
    if (const auto place = list ? list->at(lastWatchedIndex) : nullptr; place && !sameProgress(place->progress(), progressFraction(progress)))
        place->setProgress(progressFraction(progress));
    // back to before the first play, the pointer a mark moved goes too, unless the list plays
    if (list && lastWatchedIndex < 0 && !list->playing) list->setCurrentIndex(-1);
    if (!Settings::instance().keepHistory() && !linkExists(link)) return;
    const int placeCount = list ? list->placeCount(lastWatchedIndex, m_watchedFraction) : -1;
    const bool atomic = m_db.transaction();
    // an Undo back to before the first play takes away the place a mark saved
    const QString place = lastWatchedIndex < 0 ? QString() : saveEpisode(link, lastWatchedIndex, progressFraction(progress), duration);
    QSqlQuery query = prepared(m_db, "UPDATE shows SET place = ?, place_count = ? WHERE link = ?", {place, placeCount, link});
    if ((lastWatchedIndex >= 0 && place.isEmpty()) || !runQuery(query, "Failed to save the place:")) {
        if (atomic) m_db.rollback();
        return;
    }
    if (atomic && !m_db.commit()) {
        logError() << "Library" << "Could not save progress:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    if (query.numRowsAffected() > 0) reloadHistory();
    refreshEntry(link);
}

// an earlier or passed-over episode takes the place after 30 s, a watched one once watched again
void Library::updatePlayedProgress(const QString &link, int index, double progress, double duration, bool extra) {
    if (link.isEmpty() || index < 0 || !std::isfinite(progress)) return;
    const bool past = progressFraction(progress) >= m_watchedFraction;
    const double mark = storedMark(link, {}, index), before = progressFraction(mark);
    const bool watched = before >= m_watchedFraction;
    const QString key = link + QLatin1Char('\n') + QString::number(index);
    // the start reports the old progress, so a watched one counts only after going below the mark
    const bool crossed = past && (!watched || m_playedBelow.contains(key));
    if (!past) m_playedBelow.insert(key);
    const auto played = episodeAt(link, index);
    // a rewatched episode stays watched, so a look back never moves the place to it
    const bool rewatched = watched && !past;
    // the show's row is set for a folder play too; a start's stored progress keeps a replay's point
    if (played && !sameProgress(progressFraction(progress), before)) {
        played->setProgress(rewatched ? before : progressFraction(progress));
        played->replayedTo = rewatched ? progressFraction(progress) : 0;
    }
    const bool aside = extra || (played && played->extra);
    const bool looked = progressFraction(progress) * duration < 30;
    const auto list = played ? played->parent() : nullptr;
    const LibraryEntry stored = knownEntry(link);
    bool keepPlace = aside;
    int place = -1;
    // what a jump ahead passes over counts as watched only once the one jumped to is
    QVariantList over;
    if (!keepPlace && stored.valid) {
        place = stored.lastWatchedIndex;
        if (list && (index > place || crossed)) over = list->passedOver(place, index, m_watchedFraction);
        if (index == place)
            keepPlace = !past && stored.progress >= m_watchedFraction;
        else if (index < place || (place >= 0 && !over.isEmpty()))
            keepPlace = !crossed && (watched || looked);
    } else if (!keepPlace && list) {
        over = list->passedOver(-1, index, m_watchedFraction);
    }
    if (!keepPlace) {
        if (!over.isEmpty()) setPassedOver(link, *list, over, crossed);
        // back to one unmarked by hand, what the place alone counted keeps its tick
        if (played && std::exchange(played->unmarked, false)) {
            played->skipped = false;
            QVariantList rows;
            for (int i = index + 1; i < place; ++i)
                if (const auto item = list->at(i); item && !item->preview && !item->extra && !item->unmarked && item->progress() <= 0)
                    rows << i;
            markEpisodes(link, rows, 1);
        }
        updateProgress(link, index, rewatched ? before : progress, duration);
    } else if (!rewatched && (Settings::instance().keepHistory() || linkExists(link))) {
        saveEpisode(link, index, mark < 0 && !aside ? mark : progressFraction(progress), duration);
    }
    // once per play, so a seek back or an A-B loop across the mark adds nothing
    if (!crossed || std::exchange(m_finishCounted, key) == key) return;
    // completed means all watched, a lone episode or no more coming, and not due to air again
    const int ended = m_historyMeta.value(link).ended;
    const bool last = list && list->allWatched(m_watchedFraction)
                      && (ended > 0 || (ended < 0 && list->episodeCount() == 1))
                      && firstValue(m_db, "SELECT next_at FROM shows WHERE link = ?", {link}).toLongLong()
                             <= QDateTime::currentSecsSinceEpoch();
    countWatch(link, 0, 0, 0, 1, last ? 1 : 0);
}

// skipped until the one jumped to is watched, then counted by the place like any before it
void Library::setPassedOver(const QString &link, PlaylistItem &list, const QVariantList &rows, bool watched) {
    if (rows.isEmpty()) return;
    QMap<double, QVariantList> marks;
    for (const QVariant &row : rows)
        if (const auto item = list.at(row.toInt()); item && (watched || !item->skipped))
            marks[watched ? item->progress() : -2 - item->progress()] << row;
    for (auto it = marks.cbegin(); it != marks.cend(); ++it) markEpisodes(link, it.value(), it.key());
    if (watched) emit passedOver(link, rows);
}

void Library::unmarkPassedOver(const QString &link, const QVariantList &rows) {
    const auto list = m_lists.value(link).toStrongRef();
    QMap<double, QVariantList> marks;
    for (const QVariant &row : rows) {
        const auto item = list ? list->at(row.toInt()) : nullptr;
        marks[-1 - (item ? item->progress() : 0)] << row;
    }
    for (auto it = marks.cbegin(); it != marks.cend(); ++it) markEpisodes(link, it.value(), it.key());
}

void Library::markEpisodes(const QString &link, const QVariantList &indices, double progress) {
    if (link.isEmpty() || indices.isEmpty() || !std::isfinite(progress)) return;
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not start marking episodes:" << m_db.lastError().text();
        return;
    }
    for (const QVariant &index : indices)
        if (saveEpisode(link, index.toInt(), progress).isEmpty()) {
            m_db.rollback();
            return;
        }
    if (!m_db.commit()) {
        logError() << "Library" << "Could not mark episodes:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    // an Undo may mark a show no longer open
    if (const auto list = m_lists.value(link).toStrongRef()) {
        for (const QVariant &index : indices)
            if (const auto item = list->at(index.toInt())) item->setMark(progress);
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
    QSqlQuery query = prepared(m_db, QLatin1String("SELECT path, ") + QLatin1String(Store::kProgress)
                                         + QLatin1String(" FROM files WHERE folder = ? ORDER BY last_played_at DESC, rowid DESC"), {folder});
    if (!runQuery(query, "Failed to read local progress:")) return rows;
    while (query.next())
        rows.append({query.value(0).toString(), Progress::read(query, 1).mark()});
    return rows;
}

QVariantList Library::watchedFilesUnder(const QString &folder, const QString &playing) const {
    QString root = QDir::cleanPath(folder);
    // a drive's root keeps its slash ("D:/")
    if (!root.endsWith(QLatin1Char('/'))) root += QLatin1Char('/');
    QSet<QString> played;
    QSqlQuery local = prepared(m_db, QLatin1String("SELECT path, ") + QLatin1String(Store::kProgress) + QLatin1String(" FROM files"));
    if (local.exec())
        while (local.next())
            if (Progress::read(local, 1).mark() >= m_watchedFraction) played.insert(QDir::cleanPath(local.value(0).toString()).toLower());
    // the episode's own mark decides, however it got it; a file without one counts by its own play
    QSqlQuery own = prepared(m_db, QLatin1String("SELECT d.path, ") + QLatin1String(Store::kEpisodeProgress) + QLatin1String(" FROM finished_downloads d")
                                       + QLatin1String(Store::kEpisodeOfFile) + QLatin1String("ORDER BY d.path"));
    QVariantList files;
    if (!runQuery(own, "Failed to list watched downloads:")) return files;
    while (own.next()) {
        const QString path = QDir::cleanPath(own.value(0).toString());
        const bool playedOut = played.contains(path.toLower());
        const bool rewatching = !playedOut && path.compare(QDir::cleanPath(playing), Qt::CaseInsensitive) == 0;
        if (!path.startsWith(root, Qt::CaseInsensitive) || rewatching
            || !(own.isNull(1) ? playedOut : Progress::read(own, 1).mark() >= m_watchedFraction)) continue;
        if (const QFileInfo info(path); info.isFile()) files.append(QVariantMap{{"path", path}, {"size", info.size()}});
    }
    return files;
}

QVariantMap Library::watchStats(int days) const {
    const QDate today = QDate::currentDate();
    // every ISO day sorts after "", while a null QString would bind as NULL and match nothing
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
    const QVariantList types = grouped(
        QStringLiteral("SELECT CASE WHEN s.provider <> '' THEN s.show_type WHEN %1 THEN -1 ELSE 0 END AS kind, "
                       "SUM(w.seconds) AS spent FROM watch_time w LEFT JOIN shows s ON s.link = w.show_link "
                       "WHERE w.day >= ? GROUP BY kind HAVING spent > 0 ORDER BY spent DESC").arg(QLatin1String(kLocalRow)),
        {QStringLiteral("type"), QStringLiteral("seconds")});
    const QVariantList shows = grouped(QStringLiteral(
        "SELECT w.show_link, IFNULL(s.title, ''), IFNULL(s.provider, ''), SUM(w.seconds) AS spent, SUM(w.finished) AS done "
        "FROM watch_time w LEFT JOIN shows s ON s.link = w.show_link "
        "WHERE w.day >= ? GROUP BY w.show_link HAVING spent > 0 OR done > 0 ORDER BY spent DESC, done DESC LIMIT 5"),
        {QStringLiteral("link"), QStringLiteral("title"), QStringLiteral("provider"), QStringLiteral("seconds"),
         QStringLiteral("finished")});
    const QVariantList sources = grouped(
        QStringLiteral("SELECT IFNULL(s.provider, ''), %1 AS local, SUM(w.seconds) AS spent FROM watch_time w "
                       "LEFT JOIN shows s ON s.link = w.show_link WHERE w.day >= ? "
                       "GROUP BY 1, 2 HAVING spent > 0 ORDER BY spent DESC").arg(QLatin1String(kLocalRow)),
        {QStringLiteral("provider"), QStringLiteral("local"), QStringLiteral("seconds")});
    // a show starts on its first day of 5 minutes or a finished episode, if not played before
    const QVariant started = since.isEmpty() ? QVariant(0) : firstValue(m_db,
        "SELECT COUNT(*) FROM (SELECT show_link, MIN(day) AS first FROM (SELECT show_link, day FROM watch_time "
        "GROUP BY show_link, day HAVING SUM(seconds) >= 300 OR SUM(finished) > 0) GROUP BY show_link) s WHERE first >= ? "
        "AND NOT EXISTS (SELECT 1 FROM episodes WHERE episodes.show_link = s.show_link "
        "AND last_played_at > 0 AND last_played_at < CAST(strftime('%s', s.first, '-1 day') AS INTEGER))",
        {std::max(from, since)});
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

void Library::addWatchTime(const QString &link, double seconds, double content, double skipped) {
    countWatch(link, seconds, content, skipped, 0, 0);
}

void Library::nameShow(const QString &link, const QString &title, const QString &provider, const QString &cover, int type) {
    QSqlQuery query = prepared(m_db,
        "INSERT INTO shows (link, title, provider, cover, show_type) VALUES (?, ?, ?, ?, ?) ON CONFLICT(link) DO UPDATE SET "
        "title = CASE WHEN title = '' THEN excluded.title ELSE title END, "
        "provider = CASE WHEN provider = '' THEN excluded.provider ELSE provider END, "
        "cover = CASE WHEN cover = '' THEN excluded.cover ELSE cover END, "
        "show_type = CASE show_type WHEN 0 THEN excluded.show_type ELSE show_type END",
        {link, title, provider, cover, type});
    runQuery(query, "Failed to name a show:");
}

void Library::countWatch(const QString &link, double seconds, double content, double skipped, int finished,
                         int completed) {
    if (link.isEmpty() || !Settings::instance().keepStatistics()) return;
    const HistoryMeta meta = m_historyMeta.value(link);
    const QDateTime now = QDateTime::currentDateTime();
    nameShow(link, meta.title, meta.provider, meta.cover, meta.type);
    QSqlQuery query = prepared(m_db, QLatin1String(
        "INSERT INTO watch_time (day, hour, show_link, seconds, content_seconds, skipped_seconds, finished, completed) "
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?)") + QLatin1String(kAddWatchTime),
        {now.date().toString(Qt::ISODate), now.time().hour(), link, seconds, content, skipped, finished, completed});
    if (runQuery(query, "Failed to count watch time:")) emit watchTimeChanged();
}

int Library::trashFiles(const QStringList &paths, bool quiet) {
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
    if (stuck > 0 && !quiet)
        MainWindow::instance().reportWarning(tr("Could not move %1 of %2 files to the Recycle Bin. Close what is using "
                                                "them and try again.").arg(stuck).arg(paths.size()), tr("Downloads"));
    return int(moved.size());
}

void Library::updateLocalProgress(const QString &path, const QString &folder, double mark, double duration) {
    if (path.isEmpty() || folder.isEmpty() || !Settings::instance().keepHistory()) return;
    const qint64 known = firstValue(m_db, "SELECT duration FROM files WHERE path = ?", {path}).toLongLong();
    QSqlQuery query = prepared(m_db,
        "INSERT INTO files (path, folder, last_played_at, watched, position, duration, uncounted) "
        "VALUES (?, ?, strftime('%s','now'), ?, ?, ?, ?) ON CONFLICT(path) DO UPDATE SET folder = excluded.folder, "
        "watched = excluded.watched, position = excluded.position, duration = excluded.duration, uncounted = excluded.uncounted, "
        "last_played_at = excluded.last_played_at",
        QVariantList{path, folder} + Progress::of(mark, duration, known).binds());
    runQuery(query, "Failed to save local progress:");
}

void Library::forgetLocalProgress(const QStringList &paths) {
    if (paths.isEmpty()) return;
    QSqlQuery query(m_db);
    query.prepare("DELETE FROM files WHERE path = ?");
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
    // a download played from its folder may know no cover, type or end, so the show's own stay
    const HistoryMeta known = m_historyMeta.value(link);
    m_historyMeta[link] = { title, cover.isEmpty() ? known.cover : cover, provider, total, type ? type : known.type,
                            ended >= 0 ? ended : known.ended };
}

void Library::recordHistory(const QString &link, int playedIndex, const QString &playedTitle) {
    m_finishCounted.clear();
    m_playedBelow.clear();
    if (!m_historyMeta.contains(link) || !Settings::instance().keepHistory()) return;
    const HistoryMeta meta = m_historyMeta.value(link);
    const auto list = m_lists.value(link).toStrongRef();
    // a look back or ahead or an extra leaves History on the saved place, as each leaves Continue
    const int place = knownEntry(link).lastWatchedIndex;
    const auto played = list ? list->at(playedIndex) : nullptr;
    const bool extra = played && played->extra;
    // a jump ahead takes the place once it is more than a look (updatePlayedProgress)
    const bool peek = list && list->at(place)
                      && (place > playedIndex || extra || (place < playedIndex && !list->passedOver(place, playedIndex, m_watchedFraction).isEmpty()));
    // an extra alone starts no History row, since it never holds the place
    if (extra && !peek) return;
    const bool atomic = m_db.transaction();
    const auto run = [this](const QString &sql, const QVariantList &binds) {
        QSqlQuery query = prepared(m_db, sql, binds);
        return runQuery(query, "Failed to record History:");
    };
    const QString episode = saveEpisode(link, playedIndex, std::nullopt);
    bool ok = !episode.isEmpty()
              && run(QStringLiteral("UPDATE episodes SET last_played_at = strftime('%s','now'), title = CASE WHEN ? THEN ? ELSE title END "
                                    "WHERE show_link = ? AND link = ?"), {!played && !playedTitle.isEmpty(), playedTitle, link, episode});
    // a library show keeps the name, picture and type it was added with
    ok = ok && run(QStringLiteral(
        "INSERT INTO shows (link, title, cover, provider, show_type, total_episodes, last_played_at) "
        "VALUES (?, ?, ?, ?, ?, ?, strftime('%s','now')) ON CONFLICT(link) DO UPDATE SET "
        "title = CASE WHEN excluded.title <> '' AND (library_type < 0 OR title = '') THEN excluded.title ELSE title END, "
        "cover = CASE WHEN excluded.cover <> '' AND (library_type < 0 OR cover = '') THEN excluded.cover ELSE cover END, "
        "provider = CASE WHEN excluded.provider <> '' AND (library_type < 0 OR provider = '') THEN excluded.provider ELSE provider END, "
        "show_type = CASE WHEN excluded.show_type <> 0 AND (library_type < 0 OR show_type = 0) THEN excluded.show_type ELSE show_type END, "
        "total_episodes = CASE WHEN excluded.total_episodes > 0 AND (library_type < 0 OR excluded.total_episodes > total_episodes) "
        "THEN excluded.total_episodes ELSE total_episodes END, "
        "last_played_at = excluded.last_played_at, hidden = 0"),
        {link, meta.title, meta.cover, meta.provider, meta.type, meta.total});
    if (ok && !peek)
        ok = run(QStringLiteral("UPDATE shows SET place = ?, place_count = ? WHERE link = ?"),
                 {episode, list ? list->placeCount(playedIndex, m_watchedFraction) : -1, link});
    if (atomic && (!ok || !m_db.commit())) {
        logError() << "Library" << "Could not record history:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    // a first play in the middle passes over those before it, as a jump ahead does
    if (place < 0 && list) setPassedOver(link, *list, list->passedOver(-1, playedIndex, m_watchedFraction), false);
    reloadHistory();
    refreshEntry(link);
    emit marksChanged();
}

// History only hides rows, which keep Last played and sync's place; a play shows them again
QVariantList Library::clearHistory() {
    const QVariantList rows = rowsWhere(QStringLiteral("shows"), QStringLiteral("last_played_at > 0 AND hidden = 0"));
    QSqlQuery q(m_db);
    if (!q.exec("UPDATE shows SET hidden = 1 WHERE last_played_at > 0 AND hidden = 0")) return {};
    m_history.clear();
    emit ongoingChanged();
    return rows;
}

QVariantList Library::removeFromHistory(const QStringList &links) {
    QVariantList rows;
    for (const QString &link : links) {
        if (link.isEmpty()) continue;
        const QVariantList found = rowsWhere(QStringLiteral("shows"), QStringLiteral("link = ? AND last_played_at > 0"), {link});
        QSqlQuery q = prepared(m_db, "UPDATE shows SET hidden = 1 WHERE link = ? AND last_played_at > 0 AND hidden = 0", {link});
        if (!q.exec() || q.numRowsAffected() <= 0) continue;
        rows += found;
        m_history.removeLink(link);
    }
    emit ongoingChanged();
    return rows;
}

bool Library::dropRows(QVariantMap &dropped, const char *table, const QString &where, const QVariantList &binds) {
    const QString from = QStringLiteral("FROM %1 WHERE %2").arg(QLatin1String(table), where);
    QSqlQuery read = prepared(m_db, QStringLiteral("SELECT * ") + from, binds);
    if (!runQuery(read, "Failed to read what to delete:")) return false;
    const QVariantList rows = records(read);
    if (rows.isEmpty()) return true;
    QSqlQuery drop = prepared(m_db, QStringLiteral("DELETE ") + from, binds);
    if (!runQuery(drop, "Failed to delete:")) return false;
    dropped.insert(QLatin1String(table), dropped.value(QLatin1String(table)).toList() + rows);
    return true;
}

bool Library::finishDrop(QVariantMap &dropped, bool ok) {
    // a show nothing kept needs any more goes too, and comes back with what is put back
    if (ok) {
        const QString which = QString::fromLatin1(Store::kUnreferenced);
        QVariantList shows = dropped.value(QStringLiteral("history")).toList();
        QSet<QString> held;
        for (const QVariant &row : std::as_const(shows)) held.insert(row.toMap().value(QStringLiteral("link")).toString());
        if (!dropped.isEmpty())
            for (const QVariant &row : rowsWhere(QStringLiteral("shows"), which))
                if (!held.contains(row.toMap().value(QStringLiteral("link")).toString())) shows << row;
        QSqlQuery drop(m_db);
        ok = drop.exec(QStringLiteral("DELETE FROM shows WHERE ") + which);
        if (!shows.isEmpty()) dropped.insert(QStringLiteral("history"), shows);
    }
    if (ok && m_db.commit()) {
        reread(dropped);
        return true;
    }
    logError() << "Library" << "Could not delete:" << m_db.lastError().text();
    m_db.rollback();
    return false;
}

// a library show's marks are the library's, so only those of other shows go with their History
QVariantMap Library::dropHistory(const QStringList &ids, qint64 before) {
    if (!m_db.transaction()) return {};
    QVariantMap dropped;
    bool ok = true;
    const auto drop = [&](const QString &marksOf, const QVariantList &markBinds, const QString &shows, const QString &files, const QVariantList &binds) {
        const QString marks = QStringLiteral("show_link NOT IN (SELECT link FROM shows WHERE library_type >= 0) AND ") + marksOf;
        ok = ok && dropRows(dropped, "sync_state", QStringLiteral("episode_link IN (SELECT link FROM episodes WHERE %1)").arg(marks), markBinds)
             && dropRows(dropped, "episodes", marks, markBinds) && dropRows(dropped, "files", files, binds);
        const QString played = QStringLiteral("last_played_at > 0 AND ") + shows;
        const QVariantList rows = rowsWhere(QStringLiteral("shows"), played, binds);
        if (!rows.isEmpty()) dropped.insert(QStringLiteral("history"), dropped.value(QStringLiteral("history")).toList() + rows);
        QSqlQuery outside = prepared(m_db, QLatin1String(Store::kForgetPlay) + QLatin1String("library_type < 0 AND ") + played, binds);
        QSqlQuery library = prepared(m_db, QStringLiteral("UPDATE shows SET last_played_at = 0, hidden = 0 WHERE ") + played, binds);
        ok = ok && runQuery(outside, "Failed to delete History:") && runQuery(library, "Failed to delete History:");
    };
    for (const QString &id : ids)
        drop(QStringLiteral("show_link = ?"), {id}, QStringLiteral("link = ?"), QStringLiteral("path = ?"), {id});
    if (ids.isEmpty() && before > 0)
        // a mark without a play has no time (0), so it is never old
        drop(QStringLiteral("(show_link IN (SELECT link FROM shows WHERE last_played_at BETWEEN 1 AND ?) OR "
                            "(show_link NOT IN (SELECT link FROM shows WHERE last_played_at > 0) AND last_played_at BETWEEN 1 AND ?))"),
             {before - 1, before}, QStringLiteral("last_played_at < ?"), QStringLiteral("last_played_at < ?"), {before});
    else if (ids.isEmpty())
        drop(QStringLiteral("1"), {}, QStringLiteral("1"), QStringLiteral("1"), {});
    return finishDrop(dropped, ok) ? dropped : QVariantMap();
}

QVariantMap Library::dropWatchTime(const QStringList &links, const QString &beforeDay) {
    if (!m_db.transaction()) return {};
    QVariantMap dropped;
    bool ok = true;
    for (const QString &link : links) ok = ok && dropRows(dropped, "watch_time", QStringLiteral("show_link = ?"), {link});
    if (links.isEmpty())
        ok = beforeDay.isEmpty() ? dropRows(dropped, "watch_time", QStringLiteral("1"))
                                 : dropRows(dropped, "watch_time", QStringLiteral("day < ?"), {beforeDay});
    return finishDrop(dropped, ok) ? dropped : QVariantMap();
}

QVariantMap Library::dropShow(const QString &asked) {
    const QString link = rowLink(asked);
    if (link.isEmpty() || !m_db.transaction()) return {};
    QVariantMap dropped;
    const QVariantList show = rowsWhere(QStringLiteral("shows"), QStringLiteral("link = ?"), {link}),
                       marks = rowsWhere(QStringLiteral("episodes"), QStringLiteral("show_link = ?"), {link});
    bool ok = dropRows(dropped, "sync_state", QStringLiteral("episode_link IN (SELECT link FROM episodes WHERE show_link = ?)"), {link})
              && dropRows(dropped, "watch_time", QStringLiteral("show_link = ?"), {link})
              && dropRows(dropped, "notes", QStringLiteral("show_link = ?"), {link})
              && dropRows(dropped, "photos", QStringLiteral("show_link = ?"), {link})
              && dropRows(dropped, "stickers", QStringLiteral("why = ? AND kind = 'season'"), {link});
    // the phone learns of it by marks at zero, which a later start drops
    const bool shared = firstValue(m_db, "SELECT 1 FROM mangayomi_rows WHERE show = ? AND entity = 'chapters' LIMIT 1", {link}).toBool();
    QSqlQuery unmark = prepared(m_db, shared ? "UPDATE episodes SET watched = 0, position = 0, uncounted = 0, last_played_at = 1 WHERE show_link = ?"
                                             : "DELETE FROM episodes WHERE show_link = ?", {link});
    QSqlQuery unplace = prepared(m_db, QLatin1String(Store::kForgetPlay) + QLatin1String("link = ?"), {link});
    ok = ok && runQuery(unmark, "Failed to delete a show's marks:") && runQuery(unplace, "Failed to clear the place:");
    // a show never played has a row and zeroed marks, which are nothing to forget
    const auto any = [](const QVariantList &rows, const QStringList &names) {
        return std::ranges::any_of(rows, [&](const QVariant &row) {
            const QVariantMap one = row.toMap();
            return std::ranges::any_of(names, [&](const QString &name) { return one.value(name).toLongLong() != 0; })
                   || one.value(QStringLiteral("last_played_at")).toLongLong() > 1 || !one.value(QStringLiteral("place")).toString().isEmpty();
        });
    };
    if (!dropped.isEmpty() || any(marks, {QStringLiteral("watched"), QStringLiteral("position"), QStringLiteral("uncounted")}) || any(show, {})) {
        if (!marks.isEmpty()) dropped.insert(QStringLiteral("episodes"), marks);
        if (!show.isEmpty()) dropped.insert(QStringLiteral("history"), show);
    }
    return finishDrop(dropped, ok) ? dropped : QVariantMap();
}

void Library::putBack(const QVariantMap &dropped) {
    // the stickers first, or the watched time that earned them earns them anew
    for (const char *table : {"stickers", "history", "episodes", "files", "sync_state", "watch_time", "notes", "photos"})
        restoreRows(QLatin1String(table), dropped.value(QLatin1String(table)).toList());
    reread(dropped);
}

void Library::reread(const QVariantMap &rows) {
    if (rows.contains(QStringLiteral("watch_time")) || rows.contains(QStringLiteral("stickers"))) emit watchTimeChanged();
    static constexpr std::pair<const char *, const char *> kShows[] = {{"history", "link"}, {"episodes", "show_link"}};
    QStringList shows;
    for (const auto &[table, column] : kShows)
        for (const QVariant &row : rows.value(QLatin1String(table)).toList())
            shows << row.toMap().value(QLatin1String(column)).toString();
    shows.removeDuplicates();
    if (!shows.isEmpty()) rereadLists(shows);
    else if (rows.contains(QStringLiteral("notes")) || rows.contains(QStringLiteral("photos"))) emit marksChanged();
}

void Library::rereadAll() {
    Choices::instance().open(m_db);
    emit historyLimitChanged();
    emit watchTimeChanged();
    rereadLists(m_lists.keys());
    emit libraryChanged();
}

void Library::rereadLists(const QStringList &shows) {
    reloadHistory();
    beginResetModel();
    refreshDisplayCache();
    endResetModel();
    emit displayedCountChanged();
    for (const QString &show : shows) {
        const auto list = m_lists.value(show).toStrongRef();
        if (!list || list->isLocalDir()) continue;
        for (int i = 0; i < list->count(); ++i) {
            const auto item = list->at(i);
            item->setMark(0);
            item->replayedTo = 0;
        }
        restoreEpisodeProgress(list);
        // a mark made by hand holds through its play as long as the store says the same
        for (const auto &item : list->children()) {
            item->markedWatched = item->markedWatched && item->progress() >= m_watchedFraction;
            item->markedUnwatched = item->markedUnwatched && item->progress() <= 0;
        }
        const int place = savedEntry(show).watchState().lastWatchedRow(*list);
        place < 0 ? list->keepNoPlace() : list->keepPlace(place);
        if (!list->playing) list->setCurrentIndex(place);
        emit listReread(show);
    }
    emit marksChanged();
}

QString Library::titleOf(const QString &link) const {
    if (const QString title = m_historyMeta.value(link).title; !title.isEmpty()) return title;
    return firstValue(m_db, "SELECT title FROM shows WHERE link = ?", {link}).toString();
}

std::optional<double> Library::markOf(const QString &showLink, const QString &episodeLink, int index) const {
    QSqlQuery query = prepared(m_db, QLatin1String("SELECT ") + QLatin1String(Store::kProgress) + QLatin1String(" FROM episodes WHERE show_link = ? AND link = ?"),
                               {showLink, episodeLink.isEmpty() ? episodeLinkAt(showLink, index) : episodeLink});
    return runQuery(query, "Failed to read a mark:") && query.next() ? std::optional(Progress::read(query, 0).mark()) : std::nullopt;
}

double Library::episodeProgress(const QString &showLink, const QString &episodeLink, int index) const {
    const std::optional<double> mark = markOf(showLink, episodeLink, index);
    return mark ? progressFraction(*mark) : -1;
}

double Library::storedMark(const QString &showLink, const QString &episodeLink, int index) const {
    return markOf(showLink, episodeLink, index).value_or(0);
}

bool Library::markOne(const QString &link, int row, bool extra, bool watched, bool onward) {
    if (link.isEmpty() || row < 0 || !(Settings::instance().keepHistory() || linkExists(link))) return false;
    const auto list = openList(link);
    const int place = list ? list->placeIndex() : knownEntry(link).lastWatchedIndex;
    if (!extra && (row == place || (watched && onward && row > place))) updateProgress(link, row, watched ? 1 : 0);
    // the place alone would still count one before it
    markEpisodes(link, {row}, watched ? 1 : !extra && row < place ? -1 : 0);
    return true;
}

int Library::historyLimit() const { return Settings::instance().historyLimit(); }

QVariantList Library::setHistoryLimit(int limit) {
    limit = qMax(0, limit);
    QVariantList dropped;
    if (limit > 0) {
        dropped = rowsWhere(QStringLiteral("shows"), QString::fromLatin1(Store::kPastLimit), {limit, limit});
        QSqlQuery drop = prepared(m_db, QLatin1String(Store::kForgetPlay) + QLatin1String(Store::kPastLimit), {limit, limit});
        if (!runQuery(drop, "Failed to shorten the history:")) return {};
    }
    if (limit != historyLimit()) {
        Settings::instance().setHistoryLimit(limit);
        emit historyLimitChanged();
    }
    reloadHistory();
    return dropped;
}

bool Library::describe(const QString &link, const char *column, const QVariant &value) {
    QSqlQuery query = prepared(m_db, QStringLiteral("UPDATE shows SET %1 = ? WHERE link = ? AND %1 IS NOT ?").arg(QLatin1String(column)),
                               {value, link, value});
    if (!runQuery(query, "Failed to update a show:") || query.numRowsAffected() <= 0) return false;
    reloadHistory();
    refreshEntry(link);
    return linkExists(link);
}

void Library::updateShowCover(const QString &link, const QString &cover) {
    // a search result or a site without posters would blank the card
    if (!cover.isEmpty() && describe(link, "cover", cover)) emit libraryChanged();
}

void Library::updateShowType(const QString &link, int type) {
    if (type != 0 && knownEntry(link).showType == 0) describe(link, "show_type", type);
}

void Library::updateShowTitle(const QString &link, const QString &title) {
    if (!title.isEmpty()) describe(link, "title", title);
}

EpisodeCount::EpisodeCount(const QString &link, int total, const PlaylistItem *list) : link(link), total(total) {
    if (!list) return;
    extras = list->extraCount();
    for (int i = list->count() - 1; i >= 0; --i) {
        const auto item = list->at(i);
        if (item->isList()) continue;
        if (item->extra) {
            if (extraLabel.isEmpty()) extraLabel = item->name;
            continue;
        }
        if (item->preview) continue;
        if (item->titled) {
            label = item->name;
        } else {
            newestSeason = item->season;
            newestNumber = item->number;
        }
        break;
    }
}

// never lowers it, as a lower count would later read as new episodes
void Library::raiseEpisodeCount(const QString &link, int total, const PlaylistItem *list) {
    const LibraryEntry entry = entryForLink(link);
    if (!entry.valid) return;
    persistEpisodeCounts({EpisodeCount(link, qMax(total, entry.totalEpisodes), list)});
    if (total <= entry.totalEpisodes) return;
    if (const int idx = indexOf(link); idx >= 0) {
        m_displayCache[idx].totalEpisodes = total;
        emit dataChanged(index(idx), index(idx));
    }
}

LibraryEntry Library::entryAt(int index) const {
    return (index >= 0 && index < m_displayCache.size()) ? m_displayCache[index] : LibraryEntry{};
}

QVariantList Library::changeLibraryType(const QStringList &links, int libraryType) {
    return inOneGo(links, [this, libraryType](const QString &link) { return changeLibraryType(link, libraryType); });
}

QVariantList Library::changeLibraryType(const QString &asked, int libraryType) {
    const QString link = rowLink(asked);
    const int oldLibraryType = libraryTypeOf(link);
    if (oldLibraryType < 0 || oldLibraryType == libraryType) return {};

    const QVariantList before = rowsWhere(QStringLiteral("shows"), QStringLiteral("link = ?"), {link});
    const int oldIndex = indexOf(link);
    QSqlQuery update = prepared(m_db, "UPDATE shows SET library_type = ?, sort_order = "
                                      "(SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?) "
                                      "WHERE link = ?", {libraryType, libraryType, link});
    if (!runQuery(update, "Failed to update libraryType:")) return {};

    if (m_allLists && oldIndex >= 0) {
        m_displayCache[oldIndex].libraryType = libraryType;
        emit dataChanged(index(oldIndex), index(oldIndex), {Role::Type});
        if (!m_gathering) emit libraryChanged();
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
    if (!m_gathering) emit libraryChanged();
    return before;
}

int Library::libraryTypeOf(const QString &link) const { return libraryTypeIn(rowLink(link)); }

static QThreadPool &countPool() {
    static QThreadPool pool;
    static const bool configured = [] { pool.setMaxThreadCount(6); pool.setExpiryTimeout(kIdleThreadMs); return true; }();
    Q_UNUSED(configured);
    return pool;
}

// -1 when the site was not asked; 0 is an answer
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

// 0 for no next episode, below zero for a guessed day, nullopt where the page failed
static std::optional<qint64> nextAiring(const Client &client, const ShowData &show) {
    if (show.nextEpisodeAt.isValid()) return show.nextEpisodeAt.toSecsSinceEpoch();
    if (const QDate day = show.nextDay(QDate::currentDate()); day.isValid()) return -day.startOfDay().toSecsSinceEpoch();
    return client.lastError().isEmpty() ? std::optional<qint64>(0) : std::nullopt;
}

// one show, beside any running list fetch rather than restarting it
void Library::fetchEpisodeCount(const QString &link, const QString &providerName, int libraryType) {
    Provider *provider = ProviderList::byName(providerName);
    if (!provider) return;
    const bool scheduled = libraryType == Watching;
    countPool().start([this, link, provider, scheduled, cancel = m_shutdown]() {
        Client client(cancel, false);
        ShowData show("", link);
        const int total = episodeCountOf(client, provider, show, scheduled);
        if (cancel.isCancelled() || total < 0) return;
        const std::optional<qint64> next = nextAiring(client, show);
        QMetaObject::invokeMethod(this, [this, asked = link, count = EpisodeCount(show.link, total, show.playlist().data()),
                                         scheduled, next, type = show.type, list = show.playlist()]() {
            relink(asked, count.link);
            updateShowType(count.link, type);
            if (scheduled && count.total > 0 && next) applyAiringTimes({{count.link, *next}});
            applyEpisodeCounts({count}, false);
            recountPlace(count.link, list);
            emit fetchedAllEpCounts();
        }, Qt::QueuedConnection);
    });
}

void Library::setBusy(bool busy) {
    if (m_busy == busy) return;
    m_busy = busy;
    emit busyChanged();
}

void Library::refreshAllUnwatched(const QStringList &only) {
    if (m_fetchWatcher.isRunning()) {
        if (m_userRefresh) return;
        m_cancel.cancel();
        m_waitingFetches = {{-1, true}};
        m_pendingUserRefresh = true;
        m_refreshOnly = only;
        return;
    }
    m_userRefresh = true;
    m_refreshOnly = only;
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
        if (m_userRefresh || m_pendingUserRefresh || m_fetchingType == libraryType) return;
        // of the lists looked at meanwhile only the last one waits
        m_waitingFetches.removeIf([&](const WaitingFetch &waiting) { return waiting.type == libraryType || (!force && !waiting.forced); });
        m_waitingFetches.append({libraryType, force});
        return;
    }
    m_fetchingType = libraryType;
    m_cancel = CancelToken{};
    const QStringList only = std::exchange(m_refreshOnly, {});

    QSqlQuery query = prepared(m_db, "SELECT link, provider, library_type FROM shows WHERE (? = -1 OR library_type = ?)",
                               {libraryType, libraryType});
    if (!query.exec()) return;
    QList<QPair<QString, Provider*>> shows;
    QSet<QString> withAiring;
    while (query.next()) {
        if (!only.isEmpty() && !only.contains(query.value(0).toString())) continue;
        QString providerName = query.value(1).toString();
        Provider *provider = ProviderList::byName(providerName);
        if (!provider) continue;
        shows.emplaceBack(query.value(0).toString(), provider);
        if (query.value(2).toInt() == Watching) withAiring.insert(query.value(0).toString());
    }

    setBusy(true);
    ++m_fetchesStarted;
    m_fetchWatcher.setFuture(QtConcurrent::run([this, shows, withAiring, libraryType, whole = only.isEmpty(), cancel = m_cancel] {
        constexpr int kLanesPerProvider = 2;
        QHash<Provider *, QStringList> byProvider;
        for (const auto &[link, provider] : shows) byProvider[provider].append(link);

        QMutex resultsMutex;
        QList<EpisodeCount> results;
        results.reserve(shows.size());
        QHash<QString, QSharedPointer<PlaylistItem>> lists;
        QHash<QString, int> types;
        QHash<QString, QString> links;
        QList<QPair<QString, qint64>> airing;
        QList<QFuture<void>> lanes;
        for (auto it = byProvider.cbegin(); it != byProvider.cend(); ++it) {
            for (int lane = 0; lane < kLanesPerProvider; ++lane) {
                lanes.push_back(QtConcurrent::run(&countPool(),
                    [provider = it.key(), asked = it.value(), lane, cancel, &withAiring, &resultsMutex, &results,
                     &lists, &types, &links, &airing]() {
                    Client client(cancel, false);
                    for (int i = lane; i < asked.size() && !cancel.isCancelled(); i += kLanesPerProvider) {
                        ShowData show("", asked[i]);
                        const bool scheduled = withAiring.contains(asked[i]);
                        const int totalEpisodes = episodeCountOf(client, provider, show, scheduled);
                        const std::optional<qint64> next = nextAiring(client, show);
                        QMutexLocker lock(&resultsMutex);
                        results.append(EpisodeCount(show.link, totalEpisodes, show.playlist().data()));
                        if (show.hasVarietyEpisodes()) lists.insert(show.link, show.playlist());
                        types.insert(show.link, show.type);
                        links.insert(asked[i], show.link);
                        if (scheduled && totalEpisodes > 0 && next) airing.append({show.link, *next});
                    }
                }));
            }
        }
        for (auto &lane : lanes) lane.waitForFinished();

        QMetaObject::invokeMethod(this, [this, results, lists, types, links, airing, libraryType, whole,
                                         partial = cancel.isCancelled()]() {
            if (!partial && whole) {
                const qint64 now = QDateTime::currentMSecsSinceEpoch();
                if (libraryType < 0) {
                    for (int type = Watching; type <= Completed; ++type) m_lastFetchMs[type] = now;
                } else {
                    m_lastFetchMs[libraryType] = now;
                }
            }
            for (auto it = links.cbegin(); it != links.cend(); ++it)
                if (it.key() != it.value()) relink(it.key(), it.value());
            for (auto it = types.cbegin(); it != types.cend(); ++it) updateShowType(it.key(), it.value());
            applyAiringTimes(airing);
            applyEpisodeCounts(results);
            for (auto it = lists.cbegin(); it != lists.cend(); ++it) recountPlace(it.key(), it.value());
            emit fetchedAllEpCounts();
            if (partial || !m_userRefresh) return;
            m_userRefresh = false;
            QStringList missed, titles;
            for (const EpisodeCount &count : results)
                // nothing where there were episodes is no answer
                if (const int known = savedEntry(count.link).totalEpisodes; count.total < 0 || (count.total == 0 && known > 0)) {
                    missed << count.link;
                    titles << savedEntry(count.link).title;
                }
            tellMissed(missed, titles);
            emit refreshFinished(int(missed.size()));
        }, Qt::QueuedConnection);
    }));
}

void Library::tellMissed(const QStringList &links, const QStringList &titles) {
    QSqlQuery older = prepared(m_db, "DELETE FROM notifications WHERE kind = 'missed'");
    if (runQuery(older, "Failed to replace the missed shows:") && older.numRowsAffected() > 0) emit notificationsChanged();
    const qsizetype count = links.size();
    if (count == 0) {
        MainWindow::instance().reportDone(tr("Updated."));
        return;
    }
    addNotification(QStringLiteral("missed"), count == 1 ? tr("1 show could not be checked")
                                                         : tr("%1 shows could not be checked").arg(count),
                    titles.join(QLatin1Char('\n')), links.join(QLatin1Char('\n')));
    MainWindow::instance().reportWarning(count == 1 ? tr("Updated. “%1” could not be checked.").arg(titles.first())
                                                    : tr("Updated. %1 shows could not be checked: see the bell.").arg(count),
                                         tr("Library"));
}

// a variety site puts extras between issues, so the place is counted again as the list grows
void Library::recountPlace(const QString &link, const QSharedPointer<PlaylistItem> &list) {
    if (!list || !m_lists.value(link).toStrongRef().isNull()) return;
    if (std::none_of(list->children().cbegin(), list->children().cend(), [](const auto &row) { return row->extra; })) return;
    restoreEpisodeProgress(list);
}

void Library::applyEpisodeCounts(const QList<EpisodeCount> &counts, bool news) {
    QList<EpisodeCount> valid;
    valid.reserve(counts.size());
    for (const EpisodeCount &count : counts)
        if (count.total > 0) valid.append(count);
    if (valid.isEmpty()) return;

    struct Watched { QString title, provider, cover; int total, extras; };
    QHash<QString, Watched> watching;
    QSqlQuery query = prepared(m_db, "SELECT link, title, provider, cover, total_episodes, extras FROM shows WHERE library_type = ?",
                               {int(LibraryType::Watching)});
    if (query.exec())
        while (query.next())
            watching.insert(query.value(0).toString(), {query.value(1).toString(), query.value(2).toString(),
                                                        query.value(3).toString(), query.value(4).toInt(), query.value(5).toInt()});
    // a Watching show's count only rises, as from Details, or a dip would return as new episodes
    valid.removeIf([&watching](const EpisodeCount &count) {
        const auto it = watching.constFind(count.link);
        return it != watching.constEnd() && count.total < it->total;
    });
    QVariantList grown;
    for (const EpisodeCount &count : std::as_const(valid)) {
        const auto it = watching.constFind(count.link);
        if (it == watching.constEnd() || it->total <= 0) continue;
        const int added = count.total - it->total;
        const int extras = Settings::instance().showExtras() && it->extras >= 0 && count.extras >= 0 ? qMax(0, count.extras - it->extras) : 0;
        if (added > 0 || extras > 0)
            grown.append(QVariantMap{{"title", it->title}, {"link", count.link}, {"provider", it->provider}, {"cover", it->cover},
                                     {"total", count.total}, {"added", added}, {"extras", extras}, {"label", count.label},
                                     {"extraLabel", count.extraLabel},
                                     {"newest", PlaylistItem::seasonNumber(count.newestSeason, count.newestNumber)}});
    }

    persistEpisodeCounts(valid);
    for (const EpisodeCount &count : std::as_const(valid)) {
        const int idx = indexOf(count.link), total = count.total;
        if (idx >= 0 && m_displayCache[idx].totalEpisodes != total) {
            m_displayCache[idx].totalEpisodes = total;
            emit dataChanged(index(idx), index(idx));
        }
    }
    if (news && !grown.isEmpty()) emit newEpisodesFound(grown);
}

void Library::applyAiringTimes(const QList<QPair<QString, qint64>> &times) {
    const bool atomic = m_db.transaction();
    QSqlQuery store = prepared(m_db, "UPDATE shows SET next_at = ? WHERE link = ?");
    for (const auto &[link, at] : times) {
        store.addBindValue(at);
        store.addBindValue(link);
        runQuery(store, "Could not store an airing time:");
    }
    if (atomic && !m_db.commit()) {
        logError() << "Library" << "Could not commit airing times:" << m_db.lastError().text();
        m_db.rollback();
    }
}

QVariantList Library::airingSchedule() const {
    QSqlQuery query = prepared(m_db,
        "SELECT link, title, provider, total_episodes, next_at, newest_number, extras FROM shows "
        "WHERE library_type = ? AND (next_at > ? OR next_at <= ?) ORDER BY ABS(next_at)",
        {int(Watching), QDateTime::currentSecsSinceEpoch() - 3600, -QDate::currentDate().startOfDay().toSecsSinceEpoch()});
    QVariantList shows;
    if (!query.exec()) return shows;
    while (query.next()) {
        const qint64 at = query.value(4).toLongLong();
        // by the newest one's own number, since a count goes wrong with seasons and gaps
        const double newest = query.value(5).toDouble();
        const int episode = newest >= 0 ? int(newest) + 1 : query.value(6).toInt() >= 0 ? 0 : query.value(3).toInt() + 1;
        shows.append(QVariantMap{{"link", query.value(0)}, {"title", query.value(1)}, {"provider", query.value(2)},
                                 {"episode", episode}, {"guess", at < 0},
                                 {"at", QDateTime::fromSecsSinceEpoch(qAbs(at))}});
    }
    std::stable_sort(shows.begin(), shows.end(), [](const QVariant &a, const QVariant &b) {
        const auto rank = [](const QVariantMap &show) { return std::pair{show["at"].toDateTime().date(), show["guess"].toBool()}; };
        return rank(a.toMap()) < rank(b.toMap());
    });
    return shows;
}

void Library::persistEpisodeCounts(const QList<EpisodeCount> &counts) {
    if (!m_db.transaction()) {
        logError() << "Library" << "Could not open a transaction for episode counts:" << m_db.lastError().text();
        return;
    }
    // an unchanged count is not rewritten, since a refresh covers every show
    QSqlQuery update(m_db), listed(m_db);
    update.prepare(QStringLiteral("UPDATE shows SET total_episodes = ? WHERE link = ? AND total_episodes <> ?"));
    // a count without its list says nothing of extras or numbers
    listed.prepare(QStringLiteral("UPDATE shows SET (extras, newest_season, newest_number) = (?, ?, ?) WHERE link = ?"));
    bool changed = false;
    for (const EpisodeCount &count : counts) {
        if (count.extras >= 0) {
            for (const QVariant &bind : QVariantList{count.extras, count.newestSeason, double(count.newestNumber), count.link}) listed.addBindValue(bind);
            runQuery(listed, "Could not keep what a list says of its episodes:");
        }
        for (const QVariant &bind : QVariantList{count.total, count.link, count.total}) update.addBindValue(bind);
        if (runQuery(update, "Could not keep an episode count:")) changed |= update.numRowsAffected() > 0;
    }
    if (!m_db.commit()) {
        logError() << "Library" << "Could not commit episode counts:" << m_db.lastError().text();
        m_db.rollback();
        return;
    }
    if (changed) reloadHistory();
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

QSharedPointer<PlaylistItem> Library::episodeAt(const QString &showLink, int row) const {
    const auto list = m_lists.value(showLink).toStrongRef();
    return list ? list->at(row) : nullptr;
}

// marks follow episodes the site moves or gives a new link; all-new links keep their rows
void Library::restoreEpisodeProgress(const QSharedPointer<PlaylistItem> &playlist) {
    if (!playlist || playlist->link.isEmpty()) return;
    const QString show = playlist->link;
    m_lists.insert(show, playlist);
    // a folder's files keep their own progress, so its marks only follow them to their rows
    const bool folder = playlist->isLocalDir();
    if (!folder) emit progressRestoring(playlist);

    // to is the row now, -1 for one the list lacks, and as the link it goes by from here on
    struct Mark { QString link, number, title; int row; Progress progress; int to = -1; QString as; };
    QList<Mark> marks;
    auto query = prepared(m_db, QLatin1String("SELECT link, season, number, title, row, ") + QLatin1String(Store::kProgress)
                                    + QLatin1String(" FROM episodes WHERE show_link = ? ORDER BY row"), {show});
    if (!runQuery(query, "Failed to read a show's marks:")) return;
    while (query.next())
        marks.append({query.value(0).toString(), PlaylistItem::seasonNumber(query.value(1).toInt(), query.value(2).toFloat()),
                      query.value(3).toString(), query.value(4).toInt(), Progress::read(query, 5), -1, query.value(0).toString()});

    QHash<QString, QList<int>> rowsByLink, rowsNumbered;
    for (int i = 0; i < playlist->count(); ++i) {
        const auto item = playlist->at(i);
        if (!item->link.isEmpty()) rowsByLink[item->link].append(i);
        // as a backup from Mangayomi names a Bilibili episode
        if (const QString brief = item->link.section(QLatin1Char('&'), 0, 1); brief != item->link) rowsByLink[brief].append(i);
        if (const QString number = item->seasonNumber(); !number.isEmpty()) rowsNumbered[number].append(i);
    }
    QSet<int> taken;
    const auto place = [&](Mark &m, int row) {
        m.to = row;
        if (const auto item = playlist->at(row); item && !item->link.isEmpty()) m.as = item->link;
        taken.insert(row);
    };
    // of rows with one link, the one nearest to where it was
    for (Mark &m : marks)
        for (const int row : rowsByLink.value(m.link))
            if (m.to < 0 || std::abs(row - m.row) < std::abs(m.to - m.row)) place(m, row);
    const bool linked = std::any_of(marks.cbegin(), marks.cend(), [](const Mark &m) { return m.to >= 0; });
    const auto follows = [](const Mark &m) { return m.to >= 0 && m.row >= 0 && !isRowName(m.link) && m.as == m.link; };
    // where an episode went if it moved as the nearest linked mark did
    const auto shifted = [&](int row) {
        const Mark *near = nullptr;
        for (const Mark &n : std::as_const(marks))
            if (follows(n) && (!near || std::abs(n.row - row) < std::abs(near->row - row))) near = &n;
        return row + (near ? near->to - near->row : 0);
    };
    // numbers alone mislead in a list numbered by position, so linked neighbours must move alike
    const auto between = [&](const Mark &m) -> std::optional<int> {
        const Mark *below = nullptr, *above = nullptr;
        for (const Mark &n : std::as_const(marks)) {
            if (!follows(n)) continue;
            if (n.row < m.row && (!below || n.row > below->row)) below = &n;
            if (n.row > m.row && (!above || n.row < above->row)) above = &n;
        }
        if (!below || !above || below->to - below->row != above->to - above->row) return std::nullopt;
        return m.row + below->to - below->row;
    };
    for (Mark &m : marks) {
        if (m.to >= 0 || m.row < 0) continue;
        if (!linked) {
            if (playlist->at(m.row) && !taken.contains(m.row)) place(m, m.row);
        } else if (isRowName(m.link)) {
            for (const int row : {shifted(m.row), m.row})
                if (m.to < 0 && row >= 0 && playlist->at(row) && !taken.contains(row)) place(m, row);
        } else if (const QList<int> rows = rowsNumbered.value(m.number);
                   rows.size() == 1 && rows.constFirst() == between(m) && !taken.contains(rows.constFirst())) {
            place(m, rows.constFirst());
        }
    }

    const LibraryEntry before = knownEntry(show);
    const QString stood = firstValue(m_db, "SELECT place FROM shows WHERE link = ?", {show}).toString();
    QString stands = stood;
    bool ok = m_db.transaction(), moved = false;
    const auto run = [&](const QString &sql, const QVariantList &binds) {
        QSqlQuery step = prepared(m_db, sql, binds);
        ok = ok && runQuery(step, "Failed to move episode progress:");
        moved = moved || step.numRowsAffected() > 0;
    };
    for (const Mark &m : std::as_const(marks)) {
        // a list with none of the links tells nothing of one past its end
        if (!linked && m.to < 0) continue;
        const auto item = playlist->at(m.to);
        // one waiting for its episode keeps the row it waits for
        const int row = m.to < 0 && isRowName(m.link) ? m.row : m.to;
        if (m.as == m.link && row == m.row && (!item || (item->seasonNumber() == m.number && item->name == m.title))) continue;
        // the link that came is another mark's only where two marks were one episode's
        run(QStringLiteral("UPDATE OR IGNORE episodes SET link = ?, row = ? WHERE show_link = ? AND link = ?"), {m.as, row, show, m.link});
        if (item)
            run(QStringLiteral("UPDATE episodes SET season = ?, number = ?, title = ?, titled = ?, aired_at = ?, still = ? "
                               "WHERE show_link = ? AND link = ?"),
                {item->season, double(item->number), item->name, item->titled, item->airedAt, item->thumbnail, show, m.as});
        if (m.link == stood) stands = m.as;
    }
    // a place whose episode is gone moves to the nearest earlier mark still listed, else to none
    if (const auto gone = std::find_if(marks.cbegin(), marks.cend(), [&](const Mark &m) { return m.link == stood && m.to < 0; });
        linked && gone != marks.cend() && gone->row >= 0 && !isRowName(stood)) {
        stands.clear();
        int from = -1;
        for (const Mark &m : std::as_const(marks))
            if (m.to >= 0 && m.row < gone->row && m.row > from) {
                from = m.row;
                stands = m.as;
            }
    }
    if (stands != stood) run(QStringLiteral("UPDATE shows SET place = ? WHERE link = ?"), {stands, show});
    if (!ok || !m_db.commit()) m_db.rollback();
    else if (moved) emit marksChanged();

    for (const Mark &m : std::as_const(marks))
        if (const auto item = folder ? nullptr : playlist->at(m.to)) item->setMark(m.progress.mark());
    countPlace(show, *playlist);
    if (const LibraryEntry after = knownEntry(show); after.lastWatchedIndex != before.lastWatchedIndex || stands != stood) {
        refreshEntry(show);
        reloadHistory();
    }

    // downloads' rows and links follow the list as marks do, since folder plays count by them
    struct File { QString path, title, link, number; int row; };
    QList<File> files;
    auto saved = prepared(m_db, "SELECT path, title, episode_link, season, number, row "
                                "FROM finished_downloads WHERE show_link = ? AND (episode_link <> '' OR row >= 0)", {show});
    if (saved.exec())
        while (saved.next())
            files.append({saved.value(0).toString(), saved.value(1).toString(), saved.value(2).toString(),
                          PlaylistItem::seasonNumber(saved.value(3).toInt(), saved.value(4).toFloat()), saved.value(5).toInt()});
    const auto rowOf = [&](const File &f) {
        // a file with no link finished after its show moved here, and its row may have shifted since
        if (f.link.isEmpty()) {
            if (const auto item = playlist->at(f.row); item && item->seasonNumber() == f.number) return f.row;
            for (const auto &item : playlist->children())
                if (!f.number.isEmpty() && !item->extra && item->seasonNumber() == f.number) return item->row();
            return -1;
        }
        if (const QList<int> rows = rowsByLink.value(f.link); !rows.isEmpty())
            return rows.contains(f.row) ? f.row : rows.constFirst();
        for (const Mark &m : std::as_const(marks))
            if (m.link == f.link) return m.to;
        // a number alone may be the next episode's by now, in a list numbered by position
        const auto item = playlist->at(shifted(f.row));
        return item && item->seasonNumber() == f.number && f.title.endsWith(item->name) ? item->row() : -1;
    };
    bool relinked = false;
    for (const File &f : std::as_const(files)) {
        const int row = rowOf(f);
        const auto item = playlist->at(row);
        const QString link = item ? item->link : f.link;
        if (row == f.row && link == f.link) continue;
        auto update = prepared(m_db, "UPDATE finished_downloads SET row = ?, episode_link = ? WHERE path = ?",
                               {row, link, f.path});
        if (runQuery(update, "Failed to move a download's episode:") && link != f.link) relinked = true;
    }
    if (relinked) emit downloadsRelinked(show);
}

void Library::countPlace(const QString &show, const PlaylistItem &playlist) {
    const LibraryEntry known = knownEntry(show);
    if (!known.valid) return;
    // the total only rises, as from Details, or a dip would come back as new episodes
    const int count = playlist.placeCount(known.lastWatchedIndex, m_watchedFraction), total = qMax(known.totalEpisodes, playlist.episodeCount());
    if (count == known.placeCount && total == known.totalEpisodes) return;
    auto update = prepared(m_db, "UPDATE shows SET place_count = ?, total_episodes = ? WHERE link = ?", {count, total, show});
    if (!runQuery(update, "Failed to count the saved place:")) return;
    refreshEntry(show);
    reloadHistory();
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
    const auto idx = sourceModel()->index(sourceRow, 0, sourceParent);
    // words look through everything there is, whatever the other filters say
    if (!m_titleFilter.isEmpty()) {
        const QString title = Hans::fold(idx.data(Library::Role::Title).toString());
        if (m_useRegex) return m_titleRegex.isValid() && m_titleRegex.match(title).hasMatch();
        return title.contains(Hans::fold(m_titleFilter), m_caseSensitive ? Qt::CaseSensitive : Qt::CaseInsensitive);
    }
    return (m_typeFilter == 0 || idx.data(Library::Role::ShowType).toInt() == m_typeFilter)
           && (!m_hasUnwatchedEpisodesOnly || idx.data(Library::Role::UnwatchedEpisodes).toInt() != 0);
}
