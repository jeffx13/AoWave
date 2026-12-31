#pragma once
#include <QHash>
#include <QMap>
#include <QObject>
#include <QSqlDatabase>
#include <QVariantList>
#include <functional>
#include "app/settings.h"

namespace Choice {
inline constexpr char Tracks[]     = "tracks";
inline constexpr char Skips[]      = "skips";       // the opening and ending set by hand
inline constexpr char SkipShow[]   = "skipShow";    // the MyAnimeList entry AniSkip is asked about
inline constexpr char SkipSearch[] = "skipSearch";
inline constexpr char SkipOffset[] = "skipOffset";
inline constexpr char Reversed[]   = "reversed";
inline constexpr char NoRewatch[]  = "noRewatch";   // an offer to count one went by
// the subtitles added to one episode, which were on when it was last watched
inline QString episodeSubtitles(const QString &episodeLink) { return Config::linkKey("subtitles/", episodeLink); }
}

// what was picked for one show, in the library's store; without one it lasts while the app runs
class Choices : public QObject
{
    Q_OBJECT
public:
    static Choices &instance();
    void open(const QSqlDatabase &db);
    void close() { m_db = {}; }

    QVariant of(const QString &show, const QString &what) const;
    // an empty value drops it
    void set(const QString &show, const QString &what, const QVariant &value);

    struct Show {
        QString link;
        QStringList kinds;
        qint64 changedAt = 0;
    };
    QList<Show> all() const;
    QVariantList take(const QStringList &shows);
    void restore(const QVariantList &rows);
    // the old list's season and order stay behind; tracks is what Tracks becomes
    void move(const QString &from, const QString &to, const QString &tracks);

    // names the show of a link, set by StoredData
    std::function<QString(const QString &link)> titleOf;

signals:
    void changed();

private:
    struct Value { QVariant value; qint64 changedAt = 0; };
    void run(const QString &sql, const QVariantList &binds);
    void write(const QString &show, const QString &what, const Value &value);

    QSqlDatabase m_db;
    QHash<QString, QMap<QString, Value>> m_kept;
    // picked while keeping them is off
    QHash<QString, QVariantMap> m_unkept;
};
