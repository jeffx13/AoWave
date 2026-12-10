#include "library/store.h"
#include "app/settings.h"

#include <QDateTime>
#include <QFile>
#include <QRegularExpression>
#include <QSqlError>
#include <QSqlQuery>

#include "app/logger.h"

namespace {

constexpr auto kDbFileName = "store.db";

QString storePath()  { return Settings::dataDir() + QLatin1Char('/') + QLatin1String(kDbFileName); }

struct Schema {
    QStringList statements;
    int version = 0;
};

// dev/tools/migrate-store.py reads the same file, so both split it the same way
const Schema &schema() {
    static const Schema loaded = [] {
        Schema schema;
        QFile file(QStringLiteral(":/" MAIN_MODULE_URI "/src/library/store.sql"));
        if (!file.open(QIODevice::ReadOnly)) return schema;
        QString text = QString::fromUtf8(file.readAll());
        text.remove(QRegularExpression(QStringLiteral("--[^\n]*")));
        for (const QString &statement : text.split(QLatin1Char(';')))
            if (!statement.trimmed().isEmpty()) schema.statements << statement.trimmed();
        static const QRegularExpression version(QStringLiteral("PRAGMA user_version = (\\d+)"));
        schema.version = version.match(text).captured(1).toInt();
        return schema;
    }();
    return loaded;
}

int firstInt(QSqlQuery &query, const QString &sql) {
    return query.exec(sql) && query.next() ? query.value(0).toInt() : -1;
}

// an empty store gets the schema under a write lock, as another connection may be making it
QString prepareSchema(QSqlDatabase &db) {
    const Schema &wanted = schema();
    if (wanted.version <= 0) return QStringLiteral("store.sql is missing from the build");
    QSqlQuery query(db);
    int version = firstInt(query, QStringLiteral("PRAGMA user_version"));
    if (version == 0 && !query.exec(QStringLiteral("BEGIN IMMEDIATE"))) version = -1;
    if (version == 0) {
        version = firstInt(query, QStringLiteral("PRAGMA user_version"));
        const bool empty = version == 0 && firstInt(query, QStringLiteral("SELECT COUNT(*) FROM sqlite_master")) == 0;
        const bool made = empty && std::all_of(wanted.statements.cbegin(), wanted.statements.cend(), [&](const QString &sql) {
                              if (query.exec(sql)) return true;
                              logError() << "Library" << query.lastError().text() << "in" << sql;
                              return false;
                          });
        if (made && query.exec(QStringLiteral("COMMIT"))) {
            version = wanted.version;
        } else {
            const QString failed = query.lastError().text();
            query.exec(QStringLiteral("ROLLBACK"));
            // an empty store that could not be made is no older schema for the migration script
            if (empty) return QStringLiteral("store.db could not be made (%1).").arg(failed);
        }
    }
    if (version == wanted.version) return {};
    // a lock held past the busy timeout (a migration still running, say) is no version
    if (version < 0) return QStringLiteral("store.db could not be read (%1).").arg(query.lastError().text());
    return QStringLiteral("store.db is at schema version %1 and this build reads %2. Close AoWave and run "
                          "dev/tools/migrate-store.py on its data folder.").arg(version).arg(wanted.version);
}

}

QSqlDatabase Store::open(const QString &connectionName, QString *error) {
    QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connectionName);
    db.setDatabaseName(storePath());
    QString problem;
    if (db.open()) {
        QSqlQuery pragma(db);
        pragma.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
        pragma.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
        // what is deleted leaves nothing behind in the file
        pragma.exec(QStringLiteral("PRAGMA secure_delete=ON"));
        problem = prepareSchema(db);
        if (!problem.isEmpty()) db.close();
    } else {
        problem = db.lastError().text();
    }
    if (!problem.isEmpty()) logError() << "Library" << "could not open store.db:" << problem;
    if (error) *error = problem;
    return db;
}

void Store::prune(QSqlDatabase &db) {
    if (!db.isOpen()) return;
    QSqlQuery query(db);

    if (const int limit = Settings::instance().historyLimit(); limit > 0) {
        QSqlQuery history = prepared(db, QLatin1String("DELETE ") + QLatin1String(kHistoryPastLimit), {limit, limit});
        if (history.exec() && history.numRowsAffected() > 0)
            logInfo() << "Library" << "dropped" << history.numRowsAffected() << "stale history row(s)";
    }
    if (query.exec(QStringLiteral("DELETE FROM local_progress WHERE rowid NOT IN "
                                  "(SELECT rowid FROM local_progress ORDER BY last_played_at DESC LIMIT 2000)"))
        && query.numRowsAffected() > 0)
        logInfo() << "Library" << "dropped" << query.numRowsAffected() << "stale local_progress row(s)";

    const qint64 monthAgo = QDateTime::currentSecsSinceEpoch() - 30 * 24 * 60 * 60;

    // a mark without a play has no time (0), so it is never old
    query.prepare(QStringLiteral(
        "DELETE FROM episode_progress WHERE last_played_at BETWEEN 1 AND ? AND show_link NOT IN "
        "(SELECT link FROM shows UNION SELECT link FROM history)"));
    query.addBindValue(monthAgo);
    if (query.exec() && query.numRowsAffected() > 0)
        logInfo() << "Library" << "dropped" << query.numRowsAffected() << "orphaned episode row(s)";

    query.prepare(QStringLiteral("DELETE FROM sync_outbox WHERE queued_at < ?"));
    query.addBindValue(monthAgo);
    if (query.exec() && query.numRowsAffected() > 0)
        logInfo() << "Library" << "dropped" << query.numRowsAffected() << "expired outbox row(s)";

    query.exec(QStringLiteral("DELETE FROM airing WHERE link NOT IN (SELECT link FROM shows)"));
    // a link picked by hand on Details lasts a while even if the show is never added or played
    query.prepare(QStringLiteral(
        "DELETE FROM tracker_links WHERE updated_at < ? AND show_link NOT IN "
        "(SELECT link FROM shows UNION SELECT link FROM history)"));
    query.addBindValue(monthAgo);
    query.exec();

    const auto pages = [&](const char *name) {
        QSqlQuery count(db);
        return count.exec(QStringLiteral("PRAGMA %1").arg(QLatin1String(name))) && count.next()
                   ? count.value(0).toInt() : 0;
    };
    const int freePages = pages("freelist_count");
    if (freePages > 256 && freePages * 2 > pages("page_count")) {
        QSqlQuery vacuum(db);
        if (vacuum.exec(QStringLiteral("VACUUM"))) logInfo() << "Library" << "compacted the database";
    }
}

QSqlQuery Store::prepared(const QSqlDatabase &db, const QString &sql, const QVariantList &binds) {
    QSqlQuery query(db);
    query.prepare(sql);
    for (const QVariant &bind : binds) query.addBindValue(bind);
    return query;
}
