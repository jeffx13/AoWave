#pragma once
#include <QJsonObject>
#include <QList>
#include <QString>
#include <QStringList>

class Library;

// what AoWave and Mangayomi call the same things (dev/sync.md), and Mangayomi's backup file
namespace Mangayomi {

// the five lists' categories, in Library::LibraryType's order
const QStringList &lists();

struct Extension { QString provider, name, lang; };
// null for a site only one of the two has
const Extension *byProvider(const QString &provider);
const Extension *byName(const QString &name);

// the extensions drop AnimePahe's leading slash and keep two of Bilibili's four fields
QString episodeUrl(const QString &provider, const QString &link);
QString episodeName(double number, const QString &title);

// fraction is -1 without a length; touched if that device ever marked, unmarked or played it
struct EpisodeState { bool read = false; double fraction = -1; double seconds = 0; bool touched = false; };
EpisodeState stateOf(const QJsonObject &chapter);

struct Backup {
    struct Added { QString link, provider; int list; };
    QString problem;
    int shows = 0;
    // anime of sites AoWave lacks
    int others = 0;
    QList<Added> added;
};
Backup writeBackup(const Library &library, const QString &path);
// a show here stays in its list, an episode keeps the higher mark and the later play the place
Backup readBackup(Library &library, const QString &path);

}
