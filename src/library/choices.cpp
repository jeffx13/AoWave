#include "library/choices.h"
#include "library/store.h"
#include "app/logger.h"
#include <QDateTime>
#include <QSqlError>

Choices &Choices::instance() {
    static Choices choices;
    return choices;
}

void Choices::open(const QSqlDatabase &db) {
    m_db = db;
    m_kept.clear();
    if (!m_db.isOpen()) return;
    QSqlQuery query(m_db);
    if (!query.exec(QStringLiteral("SELECT show_link, name, value, changed_at FROM choices"))) return;
    while (query.next())
        m_kept[query.value(0).toString()].insert(query.value(1).toString(), {query.value(2), query.value(3).toLongLong()});
    emit changed();
}

QVariant Choices::of(const QString &show, const QString &what) const {
    const QVariantMap unkept = m_unkept.value(show);
    if (const auto at = unkept.constFind(what); at != unkept.cend()) return *at;
    return m_kept.value(show).value(what).value;
}

void Choices::run(const QString &sql, const QVariantList &binds) {
    if (!m_db.isOpen()) return;
    QSqlQuery query = Store::prepared(m_db, sql, binds);
    if (!query.exec()) logError() << "Library" << "Could not save a choice:" << query.lastError().text();
}

void Choices::write(const QString &show, const QString &what, const Value &value) {
    m_kept[show].insert(what, value);
    // a show in no list and never played keeps a name to list it by
    run(QStringLiteral("INSERT OR IGNORE INTO shows (link, title) VALUES (?, ?)"), {show, titleOf ? titleOf(show) : QString()});
    run(QStringLiteral("INSERT OR REPLACE INTO choices (show_link, name, value, changed_at) VALUES (?, ?, ?, ?)"),
        {show, what, value.value.toString(), value.changedAt});
}

void Choices::set(const QString &show, const QString &what, const QVariant &value) {
    if (show.isEmpty()) return;
    const bool none = value.toString().isEmpty();
    if (!none && !Settings::instance().keepChoices()) {
        m_unkept[show].insert(what, value);
        return;
    }
    if (const auto unkept = m_unkept.find(show); unkept != m_unkept.end()) unkept->remove(what);
    const QVariant now = m_kept.value(show).value(what).value;
    if (none ? !now.isValid() : now.isValid() && now.toString() == value.toString()) return;
    if (!none) {
        write(show, what, {value, QDateTime::currentMSecsSinceEpoch()});
    } else {
        QMap<QString, Value> &kept = m_kept[show];
        kept.remove(what);
        if (kept.isEmpty()) m_kept.remove(show);
        run(QStringLiteral("DELETE FROM choices WHERE show_link = ? AND name = ?"), {show, what});
    }
    emit changed();
}

QList<Choices::Show> Choices::all() const {
    QList<Show> shows;
    for (auto it = m_kept.cbegin(); it != m_kept.cend(); ++it) {
        Show show{it.key(), {}, 0};
        for (auto one = it->cbegin(); one != it->cend(); ++one) {
            // the kind alone, without the episode it is for
            if (const QString kind = one.key().section(QLatin1Char('/'), 0, 0); !show.kinds.contains(kind)) show.kinds << kind;
            show.changedAt = qMax(show.changedAt, one->changedAt);
        }
        if (!show.kinds.isEmpty()) shows << show;
    }
    return shows;
}

QVariantList Choices::take(const QStringList &shows) {
    QVariantList rows;
    for (const QString &show : shows) {
        m_unkept.remove(show);
        const QMap<QString, Value> kept = m_kept.take(show);
        for (auto it = kept.cbegin(); it != kept.cend(); ++it)
            rows << QVariantMap{{"show", show}, {"name", it.key()}, {"value", it->value}, {"at", it->changedAt}};
        run(QStringLiteral("DELETE FROM choices WHERE show_link = ?"), {show});
    }
    if (!rows.isEmpty()) emit changed();
    return rows;
}

void Choices::restore(const QVariantList &rows) {
    for (const QVariant &one : rows) {
        const QVariantMap row = one.toMap();
        const QString show = row.value(QStringLiteral("show")).toString(), name = row.value(QStringLiteral("name")).toString();
        if (!m_kept.value(show).contains(name)) write(show, name, {row.value(QStringLiteral("value")), row.value(QStringLiteral("at")).toLongLong()});
    }
    if (!rows.isEmpty()) emit changed();
}

void Choices::move(const QString &from, const QString &to, const QString &tracks) {
    if (from == to) return;
    const auto follows = [&](const QString &what) {
        return what != QLatin1String(Choice::Reversed) && !what.startsWith(QLatin1String("subtitles/"))
               && (what != QLatin1String(Choice::Tracks) || !tracks.isEmpty());
    };
    const auto becomes = [&](const QString &what, const QVariant &value) { return what == QLatin1String(Choice::Tracks) ? QVariant(tracks) : value; };
    const QVariantMap unkept = m_unkept.value(from);
    const QVariantList rows = take({from});
    for (auto it = unkept.cbegin(); it != unkept.cend(); ++it)
        if (follows(it.key())) m_unkept[to].insert(it.key(), becomes(it.key(), it.value()));
    for (const QVariant &one : rows) {
        const QVariantMap row = one.toMap();
        const QString what = row.value(QStringLiteral("name")).toString();
        if (follows(what)) write(to, what, {becomes(what, row.value(QStringLiteral("value"))), row.value(QStringLiteral("at")).toLongLong()});
    }
    if (!rows.isEmpty()) emit changed();
}
