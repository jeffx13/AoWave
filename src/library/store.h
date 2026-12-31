#pragma once
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QString>
#include <QVariantList>

namespace Store {

QSqlDatabase open(const QString &connectionName, QString *error = nullptr);

int version();
bool reads(int version);
// returns the problem, empty when it worked
QString update(QSqlDatabase &db, int from);
// by the columns both have, and the caller commits
QString copyTables(const QSqlDatabase &db, const QString &from, const QStringList &tables);

void prune(QSqlDatabase &db);

// rowid, since NOT IN over a NULL key matches nothing
inline constexpr char kPastLimit[] =
    "library_type < 0 AND last_played_at > 0 AND rowid NOT IN "
    "(SELECT rowid FROM shows WHERE last_played_at > 0 ORDER BY last_played_at DESC LIMIT ?) AND rowid NOT IN "
    "(SELECT rowid FROM shows WHERE last_played_at > 0 AND hidden = 0 ORDER BY last_played_at DESC LIMIT ?)";
inline constexpr char kUnreferenced[] =
    "library_type < 0 AND last_played_at = 0 AND link NOT IN (SELECT show_link FROM watch_time UNION SELECT show_link FROM notes "
    "UNION SELECT show_link FROM choices UNION SELECT show_link FROM photos UNION SELECT why FROM stickers)";
inline constexpr char kForgetPlay[] = "UPDATE shows SET last_played_at = 0, hidden = 0, place = '', place_count = -1 WHERE ";
inline constexpr char kEpisodeOfFile[] =
    " LEFT JOIN episodes e ON e.show_link = d.show_link AND CASE WHEN d.episode_link <> '' "
    "THEN e.link = d.episode_link ELSE d.row >= 0 AND e.row = d.row END ";

struct Progress {
    // the length a share stands on where the true one is unknown
    static constexpr qint64 kUnknown = -1'000'000;

    bool watched = false;
    qint64 position = 0, duration = 0;
    int uncounted = 0;

    // mark is PlaylistItem::mark, known a duration in ms that stays without seconds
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
