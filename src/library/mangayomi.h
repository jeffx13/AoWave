#pragma once
#include <QJsonObject>
#include <QList>
#include <QString>
#include <QStringList>

class Library;

namespace Mangayomi {

// the five lists' categories, in Library::LibraryType's order
const QStringList &lists();

struct Extension { QString provider, name, lang; };
const Extension *byProvider(const QString &provider);
const Extension *byName(const QString &name);

// the extensions drop AnimePahe's leading slash and keep two of Bilibili's four fields
QString episodeUrl(const QString &provider, const QString &link);
QString episodeName(double number, const QString &title);
// -1 for a name that is not only a number's
double episodeNumber(const QString &name);

// fraction is -1 without a length, touched once that device marked or played it
struct EpisodeState { bool read = false; double fraction = -1; double seconds = 0; bool touched = false; };
EpisodeState stateOf(const QJsonObject &chapter);

// empty for anything but a web address
QString coverOf(const QJsonObject &manga);

struct Backup {
    struct Moved { QString link, provider; int list; bool known; };
    QString problem;
    int shows = 0;
    int others = 0;
    // listed ones that are new or stand elsewhere, whose episodes are to be counted
    QList<Moved> moved;
};
Backup writeBackup(const Library &library, const QString &path);
Backup readBackup(Library &library, const QString &path);

}
