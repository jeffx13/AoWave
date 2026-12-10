#pragma once
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QString>
#include <QVariantList>

namespace Store {

// the database is closed if it cannot be used; error then says why
QSqlDatabase open(const QString &connectionName, QString *error = nullptr);

void prune(QSqlDatabase &db);

// a library show's row stays for its Last played, and the limit counts the rows History shows;
// rowid, since NOT IN over a NULL key matches nothing
inline constexpr char kHistoryPastLimit[] =
    "FROM history WHERE link NOT IN (SELECT link FROM shows) AND rowid NOT IN "
    "(SELECT rowid FROM history ORDER BY last_played_at DESC LIMIT ?) AND rowid NOT IN "
    "(SELECT rowid FROM history WHERE hidden = 0 ORDER BY last_played_at DESC LIMIT ?)";

QSqlQuery prepared(const QSqlDatabase &db, const QString &sql, const QVariantList &binds = {});

}
