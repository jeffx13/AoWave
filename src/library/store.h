#pragma once
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QString>
#include <QVariantList>

namespace Store {

// the database is closed if it cannot be used; error then says why
QSqlDatabase open(const QString &connectionName, QString *error = nullptr);

int version();
// a store or a saved copy this build can take over
bool reads(int version);
// carries an open older store over and leaves it beside the new one; the problem, empty when it worked
QString update(QSqlDatabase &db, int from);
// the rows of an attached database's tables, by the columns both have; the caller commits
QString copyTables(const QSqlDatabase &db, const QString &from, const QStringList &tables);

void prune(QSqlDatabase &db);

// keeps library rows for Last played; rowid, since NOT IN over a NULL key matches nothing
inline constexpr char kPastLimit[] =
    "library_type < 0 AND last_played_at > 0 AND rowid NOT IN "
    "(SELECT rowid FROM shows WHERE last_played_at > 0 ORDER BY last_played_at DESC LIMIT ?) AND rowid NOT IN "
    "(SELECT rowid FROM shows WHERE last_played_at > 0 AND hidden = 0 ORDER BY last_played_at DESC LIMIT ?)";
// in no list and never played, and nothing kept needs its name
inline constexpr char kUnreferenced[] =
    "library_type < 0 AND last_played_at = 0 AND link NOT IN (SELECT show_link FROM watch_time UNION SELECT show_link FROM notes "
    "UNION SELECT show_link FROM choices UNION SELECT show_link FROM photos UNION SELECT why FROM stickers)";
// out of History for good
inline constexpr char kForgetPlay[] = "UPDATE shows SET last_played_at = 0, hidden = 0, place = '', place_count = -1 WHERE ";
// a finished download d's episode e, by its row only where the file has no link
inline constexpr char kEpisodeOfFile[] =
    " LEFT JOIN episodes e ON e.show_link = d.show_link AND CASE WHEN d.episode_link <> '' "
    "THEN e.link = d.episode_link ELSE d.row >= 0 AND e.row = d.row END ";

// how far an episode or a file was watched, in the columns both tables have
struct Progress {
    // the length a share stands on where the true one is unknown
    static constexpr qint64 kUnknown = -1'000'000;

    bool watched = false;
    qint64 position = 0, duration = 0;
    int uncounted = 0;

    // mark is PlaylistItem::mark; without seconds the known duration (ms) stays
    static Progress of(double mark, double seconds, qint64 known);
    static Progress read(const QSqlQuery &query, int at);
    double fraction() const;
    double mark() const { return uncounted ? -uncounted - fraction() : fraction(); }
    double seconds() const { return duration > 0 ? double(duration) / 1000.0 : 0; }
    QVariantList binds() const { return {watched, position, duration, uncounted}; }
};
inline constexpr char kProgress[] = "watched, position, duration, uncounted";
inline constexpr char kEpisodeProgress[] = "e.watched, e.position, e.duration, e.uncounted";

QSqlQuery prepared(const QSqlDatabase &db, const QString &sql, const QVariantList &binds = {});

}
