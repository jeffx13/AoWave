#include "library/store.h"
#include "app/settings.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QFile>
#include <QRegularExpression>
#include <QSqlError>
#include <QSqlQuery>
#include <algorithm>
#include <cmath>

#include "app/logger.h"

namespace {

constexpr auto kDbFileName = "store.db";

QString storePath()  { return Settings::dataDir() + QLatin1Char('/') + QLatin1String(kDbFileName); }

struct Schema {
    QStringList statements;
    int version = 0;
};

const Schema &schema() {
    static const Schema loaded = [] {
        Schema schema;
        QFile file(QStringLiteral(":/" MAIN_MODULE_URI "/src/library/store.sql"));
        if (!file.open(QIODevice::ReadOnly)) return schema;
        QString text = QString::fromUtf8(file.readAll());
        text.remove(QRegularExpression(QStringLiteral("--[^\n]*")));
        static const QRegularExpression end(QStringLiteral(";\\s*(?:\\n|$)"));
        for (const QString &statement : text.split(end))
            if (!statement.trimmed().isEmpty()) schema.statements << statement.trimmed();
        static const QRegularExpression version(QStringLiteral("PRAGMA user_version = (\\d+)"));
        schema.version = version.match(text).captured(1).toInt();
        return schema;
    }();
    return loaded;
}

// AoWave 1.0's
constexpr int kOldest = 9;

int firstInt(QSqlQuery &query, const QString &sql) {
    return query.exec(sql) && query.next() ? query.value(0).toInt() : -1;
}

bool runAll(QSqlQuery &query, const QStringList &statements) {
    return std::all_of(statements.cbegin(), statements.cend(), [&](const QString &sql) {
        if (query.exec(sql)) return true;
        logError() << "Library" << query.lastError().text() << "in" << sql;
        return false;
    });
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
        if (empty && runAll(query, wanted.statements) && query.exec(QStringLiteral("COMMIT"))) {
            version = wanted.version;
        } else {
            const QString failed = query.lastError().text();
            query.exec(QStringLiteral("ROLLBACK"));
            if (empty) return QStringLiteral("store.db could not be made (%1).").arg(failed);
        }
    }
    query.finish();
    if (version == wanted.version) return {};
    // a lock held past the busy timeout is no version
    if (version < 0) return QStringLiteral("store.db could not be read (%1).").arg(query.lastError().text());
    if (version > wanted.version)
        return QCoreApplication::translate("Library", "It was saved by a newer version of AoWave. Install the newest one to use it.");
    if (version < kOldest) return QStringLiteral("store.db is from before AoWave 1.0 (version %1).").arg(version);
    return Store::update(db, version);
}

}

QString Store::update(QSqlDatabase &db, int from) {
    const QString kept = QStringLiteral("%1.v%2.bak").arg(storePath()).arg(from);
    QFile::remove(kept);
    QSqlQuery query(db);
    const auto run = [&](const QString &sql, const QVariantList &binds = {}) {
        QSqlQuery step = Store::prepared(db, sql, binds);
        return step.exec() ? QString() : step.lastError().text();
    };
    QString problem = run(QStringLiteral("VACUUM INTO ?"), {kept});
    if (problem.isEmpty()) problem = run(QStringLiteral("ATTACH ? AS old"), {kept});
    if (!problem.isEmpty()) return problem;
    QStringList drops, tables;
    if (query.exec(QStringLiteral("SELECT type, name FROM main.sqlite_master WHERE type IN ('table', 'trigger') "
                                  "AND name NOT LIKE 'sqlite_%' ORDER BY type DESC")))
        while (query.next()) {
            drops << QStringLiteral("DROP %1 main.\"%2\"").arg(query.value(0).toString(), query.value(1).toString());
            if (query.value(0).toString() == QLatin1String("table")) tables << query.value(1).toString();
        }
    if (!query.exec(QStringLiteral("BEGIN IMMEDIATE")) || !runAll(query, drops) || !runAll(query, schema().statements))
        problem = query.lastError().text();
    if (problem.isEmpty()) problem = Store::copyTables(db, QStringLiteral("old"), tables);
    if (problem.isEmpty() && !query.exec(QStringLiteral("COMMIT"))) problem = query.lastError().text();
    if (!problem.isEmpty()) query.exec(QStringLiteral("ROLLBACK"));
    query.exec(QStringLiteral("DETACH old"));
    if (problem.isEmpty()) logInfo() << "Library" << "updated store.db from version" << from << "to" << schema().version;
    return problem;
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

int Store::version() { return schema().version; }

bool Store::reads(int version) { return version >= kOldest && version <= schema().version; }

QString Store::copyTables(const QSqlDatabase &db, const QString &from, const QStringList &tables) {
    QSqlQuery query(db);
    const auto columnsOf = [&query](const QString &store, const QString &table) {
        QStringList names;
        if (query.exec(QStringLiteral("PRAGMA %1.table_info(%2)").arg(store, table)))
            while (query.next()) names << query.value(1).toString();
        return names;
    };
    for (const QString &table : tables) {
        QStringList columns = columnsOf(QStringLiteral("main"), table);
        const QStringList theirs = columnsOf(from, table);
        query.finish();
        columns.removeIf([&](const QString &name) { return !theirs.contains(name); });
        if (columns.isEmpty()) continue;
        if (!query.exec(QStringLiteral("INSERT INTO main.%1 (%2) SELECT %2 FROM %3.%1").arg(table, columns.join(QLatin1Char(',')), from)))
            return query.lastError().text();
    }
    return {};
}

void Store::prune(QSqlDatabase &db) {
    if (!db.isOpen()) return;
    QSqlQuery query(db);

    if (const int limit = Settings::instance().historyLimit(); limit > 0) {
        QSqlQuery history = prepared(db, QLatin1String(kForgetPlay) + QLatin1String(kPastLimit), {limit, limit});
        if (history.exec() && history.numRowsAffected() > 0)
            logInfo() << "Library" << "dropped" << history.numRowsAffected() << "stale history row(s)";
    }
    if (query.exec(QStringLiteral("DELETE FROM files WHERE rowid NOT IN "
                                  "(SELECT rowid FROM files ORDER BY last_played_at DESC LIMIT 2000)"))
        && query.numRowsAffected() > 0)
        logInfo() << "Library" << "dropped" << query.numRowsAffected() << "stale file(s)";

    const qint64 monthAgo = QDateTime::currentSecsSinceEpoch() - 30 * 24 * 60 * 60;

    // a mark without a play has no time (0), so it is never old
    query.prepare(QStringLiteral(
        "DELETE FROM episodes WHERE last_played_at BETWEEN 1 AND ? AND show_link NOT IN "
        "(SELECT link FROM shows WHERE library_type >= 0 OR last_played_at > 0)"));
    query.addBindValue(monthAgo);
    if (query.exec() && query.numRowsAffected() > 0)
        logInfo() << "Library" << "dropped" << query.numRowsAffected() << "orphaned episode row(s)";

    query.prepare(QStringLiteral("DELETE FROM sync_outbox WHERE queued_at < ?"));
    query.addBindValue(monthAgo);
    if (query.exec() && query.numRowsAffected() > 0)
        logInfo() << "Library" << "dropped" << query.numRowsAffected() << "expired outbox row(s)";

    // a link picked by hand on Details lasts a while even if the show is never added or played
    query.prepare(QStringLiteral(
        "DELETE FROM tracker_links WHERE updated_at < ? AND show_link NOT IN "
        "(SELECT link FROM shows WHERE library_type >= 0 OR last_played_at > 0)"));
    query.addBindValue(monthAgo);
    query.exec();
    query.exec(QLatin1String("DELETE FROM shows WHERE ") + QLatin1String(kUnreferenced));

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

// the store rounds to a millisecond, which must not take a tick away
constexpr double kRounding = 1e-6;

Store::Progress Store::Progress::of(double mark, double seconds, qint64 known) {
    Progress progress;
    progress.uncounted = mark <= -2 ? 2 : mark < 0 ? 1 : 0;
    const double raw = progress.uncounted ? -progress.uncounted - mark : mark;
    const double fraction = std::isfinite(raw) ? std::clamp(raw, 0.0, 1.0) : 0.0;
    progress.duration = std::isfinite(seconds) && seconds > 0 ? qRound64(seconds * 1000) : known != 0 ? known : fraction > 0 ? kUnknown : 0;
    progress.position = qRound64(fraction * double(qAbs(progress.duration)));
    progress.watched = fraction >= Settings::instance().watchedFraction();
    return progress;
}

Store::Progress Store::Progress::read(const QSqlQuery &query, int at) {
    return {query.value(at).toBool(), query.value(at + 1).toLongLong(), query.value(at + 2).toLongLong(), query.value(at + 3).toInt()};
}

double Store::Progress::fraction() const {
    const double part = duration != 0 ? std::clamp(double(position) / double(qAbs(duration)), 0.0, 1.0) : 0.0;
    return watched && part + kRounding < Settings::instance().watchedFraction() ? 1.0 : part;
}

QSqlQuery Store::prepared(const QSqlDatabase &db, const QString &sql, const QVariantList &binds) {
    QSqlQuery query(db);
    query.prepare(sql);
    for (const QVariant &bind : binds) query.addBindValue(bind);
    return query;
}
