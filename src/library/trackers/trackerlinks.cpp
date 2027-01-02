#include "library/trackers/trackerlinks.h"
#include "app/logger.h"
#include "library/choices.h"
#include "app/mainwindow.h"
#include "app/settings.h"
#include <QCoreApplication>
#include <QPointer>
#include <QScopeGuard>
#include <algorithm>
#include <memory>

namespace {
const QString kAniList = QStringLiteral("AniList"), kMal = QStringLiteral("MyAnimeList");

bool eastern(const QString &text) {
    return std::ranges::any_of(text, [](QChar c) {
        return c.script() == QChar::Script_Han || c.script() == QChar::Script_Hiragana || c.script() == QChar::Script_Katakana
               || c.script() == QChar::Script_Hangul;
    });
}

// only what is entered or found, not what is read from the site
bool sameLinks(const QList<Library::TrackerRow> &a, const QList<Library::TrackerRow> &b) {
    return std::ranges::equal(a, b, [](const auto &one, const auto &other) { return one.remoteId == other.remoteId && one.begins == other.begins; });
}

bool has(const QList<Library::TrackerRow> &rows, const QString &remoteId) {
    return std::ranges::find(rows, remoteId, &Library::TrackerRow::remoteId) != rows.end();
}

bool isAgain(const Tracker::Season &season) {
    static const QRegularExpression again(QStringLiteral(R"(重[制製]版|\bremaster|\bremake\b|\brecap\b|总集篇|總集篇|総集編)"),
                                          QRegularExpression::CaseInsensitiveOption);
    return std::ranges::any_of(season.names, [](const QString &name) { return name.contains(again); });
}

// a later season whose site numbers on from the one before, 13 to 15 for the entry's 1 to 3
bool numberedOn(const Library::TrackerRow &row, int first) {
    return first > 1 && TrackerList::seasonIn(row.title) >= 2 && (row.total == 0 || row.total < first);
}
}

TrackerLinks::TrackerLinks(Library &library, TrackerList &trackers, QObject *parent)
    : QObject(parent), m_library(library), m_trackers(trackers) {
    const auto note = [this](const QString &service, const QString &show, const QVariantMap &map) {
        const Tracker::Entry entry = TrackerList::fromMap(map);
        Rows rows = m_library.trackerRows(show, service);
        const auto row = std::ranges::find(rows, entry.remoteId, &Row::remoteId);
        if (row == rows.end()) return;
        const Row was = *row;
        const Row now = rowOf(entry, showOf(show), row->begins);
        row->title = now.title;
        row->status = entry.status;
        row->score = entry.score;
        row->progress = entry.progress;
        row->total = entry.total;
        row->readAt = now.readAt;
        if (service == kAniList && !entry.malId.isEmpty()) row->malId = entry.malId;
        m_library.setTrackerRows(show, service, rows);
        if (row->malId != was.malId || was.title.isEmpty()) follow(show);
        emit changed(show);
    };
    connect(&m_trackers, &TrackerList::entryLoaded, this, [this, note](const QString &service, const QString &show, const QVariantMap &entry) {
        if (entry.value("valid").toBool()) note(service, show, entry);
        emit entryLoaded(service, show, entry);
    });
    connect(&m_trackers, &TrackerList::pushFinished, this,
            [this, note](const QString &service, const QString &show, bool ok, const QString &error, const QVariantMap &entry, bool automatic) {
                if (ok) note(service, show, entry);
                emit pushFinished(service, show, ok, error, entry, automatic);
            });
    connect(&m_trackers, &TrackerList::seenAgain, this, [this](const QString &service, const QString &show, const QString &remoteId) {
        const Rows rows = m_library.trackerRows(show, service);
        const auto row = std::ranges::find(rows, remoteId, &Row::remoteId);
        if (row == rows.end() || m_seenAgain.contains(show) || !Choices::instance().of(show, Choice::NoRewatch).isNull()) return;
        m_seenAgain.insert(show, row->begins);
        emit seenAgain(show, showOf(show).title);
    });
    // no answer comes back any more, but what is sent still goes out
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] {
        m_quitting = true;
        for (const Waiting &one : std::exchange(m_waiting, {})) send(one.show, one.service, one.episode);
    });
}

int TrackerLinks::placeOf(const Rows &rows, int episode) {
    int at = rows.isEmpty() ? -1 : 0;
    for (int i = 0; i < rows.size(); ++i)
        if (rows.at(i).begins <= episode) at = i;
    return at;
}

QVariantList TrackerLinks::rows(const QString &show, const QString &service) const {
    const Rows rows = m_library.trackerRows(show, service);
    const Show known = showOf(show);
    const int now = placeOf(rows, known.watched.through);
    QVariantList out;
    for (int i = 0; i < rows.size(); ++i) {
        const Row &row = rows.at(i);
        const auto [name, season] = beside(rows.first().title, row.title);
        const int to = i + 1 < rows.size() && (row.ends() == 0 || rows.at(i + 1).begins <= row.ends()) ? rows.at(i + 1).begins - 1 : row.ends();
        // the first is season one where the next is a second
        const bool first = i == 0 && rows.size() > 1 && season == 0 && beside(row.title, rows.at(1).title).second == 2;
        out.append(QVariantMap{{"valid", true}, {"remoteId", row.remoteId}, {"title", row.title}, {"name", i == 0 ? row.title : name},
                               {"season", first ? 1 : season}, {"from", row.begins}, {"to", to}, {"status", row.status}, {"progress", row.progress},
                               {"total", row.total}, {"score", row.score}, {"malId", row.malId}, {"read", row.readAt > 0}, {"now", i == now},
                               {"count", int(rows.size())}});
    }
    return out;
}

QVariantMap TrackerLinks::entry(const QString &show, const QString &service) const {
    for (const QVariant &row : rows(show, service))
        if (row.toMap().value("now").toBool()) return row.toMap();
    return {{"valid", false}};
}

int TrackerLinks::missing(const QString &show, const QString &service) const {
    const Rows rows = m_library.trackerRows(show, service);
    return rows.isEmpty() || rows.last().ends() == 0 ? 0 : qMax(0, showOf(show).last - rows.last().ends());
}

int TrackerLinks::numberIn(const QString &show, const QVariantMap &entry, const QString &service) const {
    const Rows rows = m_library.trackerRows(show, service);
    const auto row = std::ranges::find(rows, entry.value("remoteId").toString(), &Row::remoteId);
    Tracker::Place place = showOf(show).watched;
    if (place.through < 1 || row == rows.end() || row->begins > place.through) return 0;
    place.begins = row->begins;
    const int number = Tracker::numberIn(TrackerList::fromMap(entry), place);
    return row + 1 != rows.end() && (row + 1)->begins <= place.through && row->total > 0 ? qMin(number, row->total) : number;
}

QString TrackerLinks::titleFor(const QString &show, const QString &title, const QString &original) {
    return original.isEmpty() || !(eastern(show) || title.isEmpty()) ? title : original;
}

TrackerLinks::Row TrackerLinks::rowOf(const Tracker::Entry &entry, const Show &show, int begins) {
    Row row;
    row.remoteId = entry.remoteId;
    row.title = titleFor(show.title, entry.title, entry.original);
    row.status = entry.status;
    row.begins = begins;
    row.progress = entry.progress;
    row.total = entry.total;
    row.score = entry.score;
    row.malId = entry.malId;
    row.readAt = QDateTime::currentSecsSinceEpoch();
    return row;
}

std::pair<QString, int> TrackerLinks::beside(const QString &first, const QString &whole) {
    static const QRegularExpression joint(QStringLiteral(R"(^(?:[^\p{L}\p{N}]|之)+)"), QRegularExpression::UseUnicodePropertiesOption);
    const int season = TrackerList::seasonIn(whole);
    if (first == whole || !whole.startsWith(first, Qt::CaseInsensitive)) return {whole, season};
    const QString rest = whole.mid(first.size()).remove(joint).trimmed();
    return {rest.isEmpty() ? whole : rest, season};
}

QList<TrackerLinks::Placed> TrackerLinks::lineUp(const QList<Tracker::Season> &series, const Row &linked, const Show &show) {
    // sites number along what came weekly, and count specials only after the last season
    QList<qsizetype> counted;
    qsizetype lastSeason = -1;
    for (qsizetype i = 0; i < series.size(); ++i)
        if (series.at(i).counts && !series.at(i).special && !isAgain(series.at(i))) lastSeason = i;
    for (qsizetype i = 0; i < series.size(); ++i)
        if (series.at(i).counts && !isAgain(series.at(i)) && (!series.at(i).special || i > lastSeason)) counted << i;
    const auto here = std::ranges::find_if(counted, [&](qsizetype i) { return series.at(i).id == linked.remoteId; });
    if (here == counted.end() || show.last < 1) return {};

    const auto from = [&](QList<qsizetype>::const_iterator start, int begins) -> QList<Placed> {
        QList<Placed> placed;
        int next = begins;
        for (auto it = start; it != counted.cend() && next <= show.last; ++it) {
            const Tracker::Season &season = series.at(*it);
            if (season.announced) return {};
            placed.append({*it, next});
            next = season.episodes > 0 ? next + season.episodes : show.last + 1;
        }
        if (placed.isEmpty() || next <= show.last) return {};
        // a running one has no more than came out, but for a few ahead
        const Tracker::Season &last = series.at(placed.last().at);
        if (!last.running && next - 1 != show.last) return {};
        if (last.aired > 0 && show.last - placed.last().begins + 1 > last.aired + 4) return {};
        for (const int first : show.starts)
            if (first >= begins && std::ranges::none_of(placed, [first](const Placed &one) { return one.begins == first; })) return {};
        qsizetype skipped = placed.size() - 1;
        while (skipped > 0 && placed.at(skipped).begins > show.first) --skipped;
        placed.remove(0, skipped);
        return std::ranges::any_of(placed, [here](const Placed &one) { return one.at == *here; }) ? placed : QList<Placed>{};
    };
    const auto own = from(here, linked.begins), whole = from(counted.cbegin(), 1);
    // numbers that begin later than one count the seasons before, which have pages of their own
    return show.first > 1 ? (whole.isEmpty() ? own : whole) : own.isEmpty() ? whole : own;
}

TrackerLinks::Before TrackerLinks::stateOf(const QString &show, const QString &service) const {
    Before before{show, service, m_library.trackerRows(show, service), m_library.trackerUnlinked(show, service), {}, {}};
    if (service == kAniList && follows(show, kMal)) before.along = m_library.trackerRows(show, kMal);
    return before;
}

int TrackerLinks::remember(const QString &show, const QString &service, bool alone) {
    Before before = stateOf(show, service);
    if (alone)
        for (Row &row : before.rows) row.alone = true;
    m_before.insert(++m_changes, {before});
    return m_changes;
}

void TrackerLinks::restore(const Before &before) {
    letGo(before.show, before.service);
    if (before.along && (follows(before.show, kMal) || sameLinks(m_library.trackerRows(before.show, kMal), *before.along)))
        m_library.setTrackerRows(before.show, kMal, *before.along);
    m_library.setTrackerRows(before.show, before.service, before.rows, before.unlinked);
    emit changed(before.show);
}

void TrackerLinks::undo(int change) {
    for (const Before &before : m_before.take(change)) restore(before);
}

void TrackerLinks::letGo(const QString &show, const QString &service) {
    if (m_picked.remove(key(show, service))) emit busyChanged(show);
}

void TrackerLinks::store(const QString &show, const QString &service, const Rows &rows, bool unlinked) {
    m_tried.remove(key(show, service));
    m_library.setTrackerRows(show, service, rows, unlinked);
    if (service == kAniList) follow(show);
    emit changed(show);
}

bool TrackerLinks::follows(const QString &show, const QString &service) const {
    const Tracker *aniList = TrackerList::byName(kAniList), *mal = TrackerList::byName(kMal);
    if (service != kMal || !aniList || !aniList->isAuthenticated() || !mal || !mal->isAuthenticated()) return false;
    const Rows rows = m_library.trackerRows(show, kMal);
    return !m_library.trackerUnlinked(show, kMal) && std::ranges::all_of(rows, [](const Row &row) { return row.via == kAniList; });
}

void TrackerLinks::follow(const QString &show) {
    if (!follows(show, kMal)) return;
    const Rows were = m_library.trackerRows(show, kMal);
    Rows rows;
    for (const Row &source : m_library.trackerRows(show, kAniList)) {
        if (source.title.isEmpty()) return;
        if (source.malId.isEmpty() || has(rows, source.malId)) continue;
        const auto known = std::ranges::find(were, source.malId, &Row::remoteId);
        Row row = known != were.end() ? *known : Row{};
        if (known == were.end()) {
            row.remoteId = source.malId;
            row.title = source.title;
            row.total = source.total;
            row.via = kAniList;
        }
        row.begins = source.begins;
        rows << row;
    }
    if (rows == were) return;
    m_library.setTrackerRows(show, kMal, rows);
    for (const Row &row : std::as_const(rows))
        if (row.readAt == 0) m_trackers.load(kMal, show, row.remoteId);
}

void TrackerLinks::pick(const QString &service, const QString &show, const QString &remoteId,
                        std::function<bool(const Tracker::Entry &)> take) {
    Tracker *tracker = TrackerList::byName(service);
    if (!tracker) return;
    const QString at = key(show, service);
    m_picked.insert(at, remoteId);
    emit busyChanged(show);
    m_trackers.run(false, [=, this, list = &m_trackers, self = QPointer(this)](const CancelToken &cancel) {
        Client client(cancel, false);
        const Tracker::Entry entry = tracker->entryFor(&client, remoteId);
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(list, [=, this] {
            if (!self || m_picked.value(at) != remoteId) return;
            m_picked.remove(at);
            emit busyChanged(show);
            const bool linked = entry.valid && take(entry);
            emit entryLoaded(service, show, TrackerList::toMap(entry));
            if (linked) settle(show);
            sendWaiting(show);
        }, Qt::QueuedConnection);
    });
}

void TrackerLinks::link(const QString &service, const QString &show, const QString &remoteId, const QString &instead) {
    pick(service, show, remoteId, [=, this](const Tracker::Entry &entry) {
        const Show known = showOf(show);
        Rows rows = m_library.trackerRows(show, service);
        const auto old = std::ranges::find(rows, instead, &Row::remoteId);
        Row row = rowOf(entry, known, 1);
        if (rows.size() > 1 && old != rows.end()) {
            if (remoteId != instead && has(rows, remoteId)) return false;
            row.begins = old->begins;
            *old = row;
        } else {
            // of a season listed on from others that are not here, 13 to 24 of 12
            if (numberedOn(row, known.first) || (entry.total > 0 && known.last > entry.total && known.last - known.first < entry.total))
                row.begins = known.first;
            rows = {row};
        }
        const int change = remember(show, service);
        store(show, service, rows);
        emit told(tr("Linked to “%1” on %2.").arg(row.title, service), change);
        return true;
    });
}

void TrackerLinks::add(const QString &service, const QString &show, const QString &remoteId) {
    pick(service, show, remoteId, [=, this](const Tracker::Entry &entry) {
        Rows rows = m_library.trackerRows(show, service);
        if (has(rows, remoteId)) return false;
        const int change = remember(show, service);
        const Show known = showOf(show);
        const Row last = rows.isEmpty() ? Row{} : rows.last();
        for (Row &row : rows) row.alone = false;
        rows << rowOf(entry, known, rows.isEmpty() ? 1 : last.ends() > 0 ? last.ends() + 1 : qMax(last.begins + 1, known.watched.through));
        store(show, service, rows);
        emit told(tr("Linked to “%1” on %2.").arg(rows.last().title, service), change);
        return false;
    });
}

void TrackerLinks::remove(const QString &service, const QString &show, const QString &remoteId) {
    Rows rows = m_library.trackerRows(show, service);
    const auto row = std::ranges::find(rows, remoteId, &Row::remoteId);
    if (row == rows.end()) return;
    if (rows.size() == 1) return unlink(service, show);
    const int change = remember(show, service);
    const QString title = row->title;
    rows.erase(row);
    // or it would be linked again as the next one, or as AniList has it
    for (Row &one : rows) {
        one.alone = true;
        one.via.clear();
    }
    store(show, service, rows);
    emit told(tr("Took “%1” off %2.").arg(title, service), change);
}

void TrackerLinks::unlink(const QString &service, const QString &show) {
    const int change = remember(show, service);
    letGo(show, service);
    const bool both = service == kAniList && follows(show, kMal) && !m_library.trackerRows(show, kMal).isEmpty();
    if (both) m_library.setTrackerRows(show, kMal, {});
    m_library.setTrackerRows(show, service, {}, true);
    emit changed(show);
    emit told(both ? tr("Unlinked %1 and %2.").arg(service, kMal) : tr("Unlinked %1.").arg(service), change);
}

int TrackerLinks::takeOff(const QString &service, const QString &remoteId) {
    QList<Before> taken;
    for (const QString &show : m_library.linkedTo(service, remoteId)) {
        Before before = stateOf(show, service);
        Rows rows = before.rows;
        const auto row = std::ranges::find(rows, remoteId, &Row::remoteId);
        before.gone = *row;
        rows.erase(row);
        for (Row &one : rows) {
            one.alone = true;
            one.via.clear();
        }
        // MyAnimeList keeps its entry, so its link must not go with AniList's at its next sign-in either
        if (Rows own = service == kAniList ? m_library.trackerRows(show, kMal) : Rows{}; std::ranges::any_of(own, [&](const Row &one) { return one.via == service; })) {
            before.along = own;
            for (Row &one : own) one.via.clear();
            m_library.setTrackerRows(show, kMal, own);
        }
        letGo(show, service);
        store(show, service, rows, rows.isEmpty());
        taken << before;
    }
    m_before.insert(++m_changes, taken);
    return m_changes;
}

void TrackerLinks::erase(int change) {
    const QList<Before> taken = m_before.value(change);
    if (taken.isEmpty()) return;
    const QString service = taken.first().service;
    const Row gone = taken.first().gone;
    // linked again meanwhile, so it is wanted
    if (!m_library.linkedTo(service, gone.remoteId).isEmpty()) return;
    m_trackers.remove(service, gone.remoteId, [=, this, self = QPointer(this)](const QString &error) {
        if (!self || error.isEmpty()) return;
        for (const Before &before : m_before.take(change)) {
            Rows left = before.rows;
            left.removeIf([&](const Row &row) { return row.remoteId == gone.remoteId; });
            if (sameLinks(m_library.trackerRows(before.show, service), left) && m_library.trackerUnlinked(before.show, service) == left.isEmpty())
                restore(before);
        }
        MainWindow::instance().reportWarning(error, tr("Could not remove “%1” from %2").arg(gone.title, service));
    });
}

void TrackerLinks::setBegins(const QString &service, const QString &show, const QString &remoteId, int episode) {
    Rows rows = m_library.trackerRows(show, service);
    const auto row = std::ranges::find(rows, remoteId, &Row::remoteId);
    if (row == rows.end() || row->begins == episode) return;
    const int change = remember(show, service), by = episode - row->begins;
    const QString title = row->title;
    for (auto it = row; it != rows.end(); ++it) it->begins += by;
    for (Row &one : rows) one.via.clear();
    std::ranges::stable_sort(rows, {}, &Row::begins);
    store(show, service, rows);
    emit told(tr("“%1” begins at episode %2 now.").arg(title).arg(episode), change);
}

TrackerLinks::Rows TrackerLinks::toComplete(const QString &show, const QString &service) const {
    const Tracker *tracker = TrackerList::byName(service);
    if (!tracker) return {};
    const Rows rows = m_library.trackerRows(show, service);
    const QStringList vocabulary = tracker->statusVocabulary();
    const QStringList settled{vocabulary.value(2), vocabulary.value(3), vocabulary.value(5, vocabulary.value(2))};
    Rows open;
    for (int i = 0, now = placeOf(rows, showOf(show).watched.through); i < now; ++i)
        if (const Row &row = rows.at(i); row.readAt > 0 && row.total > 0 && !settled.contains(row.status)) open << row;
    return open;
}

int TrackerLinks::unfinished(const QString &show, const QString &service) const {
    return int(toComplete(show, service).size());
}

void TrackerLinks::complete(const QString &show, const QString &service) {
    for (const Row &row : toComplete(show, service))
        m_trackers.pushEntry(service, show, {{"remoteId", row.remoteId}, {"onList", true},
                                             {"status", TrackerList::byName(service)->statusVocabulary().at(2)}, {"progress", row.total}, {"atLeast", true}});
}

void TrackerLinks::sync(const QString &service, const QString &show, const QString &remoteId) {
    const Rows rows = m_library.trackerRows(show, service);
    const auto row = std::ranges::find(rows, remoteId, &Row::remoteId);
    Tracker::Place place = showOf(show).watched;
    if (row == rows.end() || place.through < row->begins) return;
    if (row + 1 != rows.end() && (row + 1)->begins <= place.through) place = {(row + 1)->begins - 1};
    place.begins = row->begins;
    m_trackers.sendEpisode({service, show, remoteId, place, {}});
}

void TrackerLinks::replay(const QString &show) {
    if (!m_seenAgain.contains(show)) return;
    Tracker::Place place{m_seenAgain.take(show)};
    for (const QString &service : m_trackers.authenticatedNames()) {
        const Rows rows = m_library.trackerRows(show, service);
        const int at = placeOf(rows, place.through);
        if (at < 0) continue;
        place.begins = rows.at(at).begins;
        m_trackers.replay({service, show, rows.at(at).remoteId, place, {}});
    }
}

void TrackerLinks::letBe(const QString &show) {
    if (m_seenAgain.remove(show)) Choices::instance().set(show, Choice::NoRewatch, true);
}

void TrackerLinks::push(const QString &show, const Tracker::Place &episode) {
    if (episode.through <= 0 || show.isEmpty() || !Settings::instance().trackerAutoPush()) return;
    Show known = showOf(show);
    known.last = qMax(known.last, episode.through);
    known.watched = episode;
    if (!m_quitting) settle(known);
    for (const QString &service : m_trackers.authenticatedNames()) m_waiting.append({show, service, episode});
    sendWaiting(show);
}

void TrackerLinks::sendWaiting(const QString &show) {
    QList<Waiting> ready;
    m_waiting.removeIf([&](const Waiting &one) {
        // MyAnimeList's entries come with AniList's
        if (one.show != show || (!m_quitting && (busy(show, one.service) || (follows(show, one.service) && busy(show, kAniList))))) return false;
        ready << one;
        return true;
    });
    for (const Waiting &one : std::as_const(ready)) send(show, one.service, one.episode);
}

void TrackerLinks::send(const QString &show, const QString &service, const Tracker::Place &episode) {
    const Rows rows = m_library.trackerRows(show, service);
    const int at = placeOf(rows, episode.through);
    if (at < 0) return;
    const QString remoteId = rows.at(at).remoteId;
    Tracker::Place place = episode;
    place.begins = rows.at(at).begins;
    m_trackers.sendEpisode({service, show, remoteId, place, [=, this] {
        return has(m_library.trackerRows(show, service), remoteId) && !(isUnmarked && isUnmarked(show, episode.through));
    }});
}

void TrackerLinks::settle(const QString &show) { settle(showOf(show)); }

TrackerLinks::Pick TrackerLinks::choose(const TrackerList &list, const Show &show, const QVariantList &results) {
    const auto at = [&](int row, const char *key) { return results.at(row).toMap().value(QLatin1String(key)); };
    const auto isFilm = [&](int row) { return at(row, "film").typeId() == QMetaType::Bool && at(row, "film").toBool(); };
    const auto fits = [&](int row) {
        if (at(row, "film").typeId() != QMetaType::Bool) return true;
        if (!isFilm(row)) return !show.film;
        // one of another year is a remake, or only has the same name
        const int year = at(row, "year").toInt();
        return !show.series && (show.film || show.last == 1) && (show.year == 0 || year == 0 || qAbs(year - show.year) <= 1);
    };
    QList<int> same = list.sameTitle(list.searchTitle(show.title), results);
    same.removeIf([&](int row) { return !fits(row); });
    const auto prefer = [&](const auto &wanted) {
        QList<int> kept = same;
        kept.removeIf([&](int row) { return !wanted(row); });
        if (!kept.isEmpty()) same = kept;
    };
    if (!show.film) prefer([&](int row) { return !isFilm(row); });
    if (show.year > 0) prefer([&](int row) { return at(row, "year").toInt() == show.year; });
    // a series with one episode out looks like a film
    if (!same.isEmpty()) return {same.first(), same.size() == 1 && (show.film || show.year > 0 || !isFilm(same.first()))};
    for (int row = 0; row < results.size(); ++row)
        if (fits(row)) return {row, false};
    return {results.isEmpty() ? -1 : 0, false};
}

QVariantMap TrackerLinks::choose(const QString &show, const QVariantList &results) const {
    const Pick pick = choose(m_trackers, showOf(show), results);
    return {{"at", pick.at}, {"sure", pick.sure}};
}

void TrackerLinks::settle(const Show &show) {
    follow(show.link);
    struct Job { Tracker *tracker; Rows rows; Rows found; bool answered = false; };
    auto jobs = std::make_shared<QList<Job>>();
    for (const QString &service : m_trackers.authenticatedNames()) {
        Tracker *tracker = TrackerList::byName(service);
        if (show.title.isEmpty() || busy(show.link, service) || m_library.trackerUnlinked(show.link, service)
            || follows(show.link, service) || m_tried.value(key(show.link, service), -1) == show.last) continue;
        const Rows rows = m_library.trackerRows(show.link, service);
        const int upTo = rows.size() > 1 ? show.watched.through : show.last;
        const bool more = !rows.isEmpty() && tracker->hasSeasons() && rows.last().ends() > 0 && upTo > rows.last().ends()
                          && std::ranges::none_of(rows, &Row::alone);
        if (rows.isEmpty() || more || rows.last().title.isEmpty()) jobs->append({tracker, rows, {}});
    }
    if (jobs->isEmpty()) return;
    for (const Job &job : std::as_const(*jobs)) m_busy.insert(key(show.link, job.tracker->name()));
    emit busyChanged(show.link);
    // the list outlives this object and waits for its runs
    m_trackers.run(false, [=, this, list = &m_trackers, self = QPointer(this)](const CancelToken &cancel) {
        for (Job &job : *jobs) {
            Client client(cancel, false);
            job.found = job.rows;
            if (job.found.isEmpty()) {
                QString id = show.tmdb.isEmpty() ? QString() : job.tracker->byTmdb(&client, show.tmdb);
                if (id.isEmpty()) {
                    QVariantList results;
                    for (const Tracker::Result &result : job.tracker->search(&client, TrackerList::plain(list->searchTitle(show.title))))
                        results.append(TrackerList::toMap(result));
                    if (const Pick pick = choose(*list, show, results); pick.sure) id = results.at(pick.at).toMap().value("remoteId").toString();
                }
                if (!id.isEmpty()) {
                    const auto entry = job.tracker->entryFor(&client, id);
                    if (entry.valid) job.found = {rowOf(entry, show, 1)};
                    if (entry.valid && numberedOn(job.found.first(), show.first)) job.found.first().begins = show.first;
                }
            } else if (Row &last = job.found.last(); last.title.isEmpty()) {
                if (const auto entry = job.tracker->entryFor(&client, last.remoteId); entry.valid) {
                    const Row was = std::exchange(last, rowOf(entry, show, last.begins));
                    last.via = was.via;
                    last.alone = was.alone;
                    if (job.found.size() == 1 && was.begins == 1 && numberedOn(last, show.first)) last.begins = show.first;
                }
            }
            if (cancel.isCancelled()) return;
            job.answered = client.lastError().isEmpty();
            if (job.found.isEmpty() || job.found.last().alone || !job.tracker->hasSeasons() || job.found.last().ends() == 0) continue;
            if ((job.rows.size() > 1 ? show.watched.through : show.last) <= job.found.last().ends()) continue;
            const auto series = job.tracker->seasonsWith(&client, job.found.last().remoteId);
            job.answered = job.answered && !series.isEmpty();
            auto placed = lineUp(series, job.found.last(), show);
            if (const Row &last = job.found.last(); job.found.size() > 1) {
                const auto here = std::ranges::find_if(placed, [&](const Placed &one) { return series.at(one.at).id == last.remoteId; });
                if (here == placed.end() || here->begins != last.begins) placed.clear();
                else placed.erase(placed.begin(), here);
            }
            if (cancel.isCancelled()) return;
            Rows lined;
            for (const Placed &one : placed) {
                const Tracker::Season &season = series.at(one.at);
                const auto known = std::ranges::find(job.found, season.id, &Row::remoteId);
                Row row = known != job.found.end() ? *known : Row{};
                if (known == job.found.end()) {
                    row.remoteId = season.id;
                    row.status = season.status;
                    row.progress = season.progress;
                    row.score = season.score;
                    row.total = season.episodes;
                    row.readAt = season.read ? QDateTime::currentSecsSinceEpoch() : 0;
                }
                if (row.title.isEmpty()) row.title = titleFor(show.title, season.title, season.original);
                if (row.malId.isEmpty()) row.malId = season.malId;
                row.begins = one.begins;
                lined << row;
            }
            if (!lined.isEmpty()) job.found = job.found.mid(0, job.found.size() - 1) + lined;
            else if (Row &only = job.found.last(); job.found.size() == 1 && show.first > 1 && show.last - show.first < only.total) only.begins = show.first;
        }
        QMetaObject::invokeMethod(list, [=, this] {
            if (!self) return;
            bool again = false;
            for (Job &job : *jobs) {
                const QString service = job.tracker->name(), at = key(show.link, service);
                m_busy.remove(at);
                if (job.answered && sameLinks(job.found, job.rows)) m_tried.insert(at, show.last);
                const Rows now = m_library.trackerRows(show.link, service);
                again |= !sameLinks(now, job.rows);
                if (job.found == job.rows || !sameLinks(now, job.rows) || m_library.trackerUnlinked(show.link, service)) continue;
                for (Row &row : job.found)
                    if (const auto read = std::ranges::find(now, row.remoteId, &Row::remoteId); read != now.end() && !read->title.isEmpty()) {
                        const int begins = std::exchange(row, *read).begins;
                        row.begins = begins;
                    }
                if (sameLinks(job.found, job.rows)) {
                    store(show.link, service, job.found);
                    continue;
                }
                const Rows first = job.rows.isEmpty() ? job.found.mid(0, 1) : now;
                if (job.found.size() <= first.size()) {
                    store(show.link, service, job.found);
                    logInfo() << "Sync" << service + QLatin1Char(':') << "linked" << show.title << "to" << job.found.first().remoteId;
                    continue;
                }
                if (first != job.rows) store(show.link, service, first);
                const int change = remember(show.link, service, true);
                store(show.link, service, job.found);
                logInfo() << "Sync" << service + QLatin1Char(':') << "linked" << show.title << "to" << job.found.size() << "entries";
                for (const Row &row : job.found) if (row.readAt == 0) m_trackers.load(service, show.link, row.remoteId);
                const QString where = service == kAniList && follows(show.link, kMal) ? tr("%1 and %2").arg(service, kMal) : service;
                emit told(job.found.size() - first.size() == 1 && first.size() > 1 ? tr("Linked to “%1” on %2.").arg(job.found.last().title, where)
                                                                                   : tr("Linked %1 seasons on %2.").arg(job.found.size()).arg(where), change);
            }
            emit busyChanged(show.link);
            emit changed(show.link);
            if (again) settle(show);
            sendWaiting(show.link);
        }, Qt::QueuedConnection);
    });
}

void TrackerLinks::moved(const Show &known) {
    for (const QString &service : m_trackers.names()) {
        const Rows rows = m_library.trackerRows(known.link, service);
        if (rows.size() < 2 || known.last == 0 || known.last >= rows.last().begins || follows(known.link, service)) continue;
        const int season = TrackerList::seasonIn(known.title);
        if (season < 2 && rows.first().ends() > 0 && known.last > rows.first().ends()) continue;
        QVariantList titles;
        for (const Row &row : rows) titles.append(QVariantMap{{"title", row.title}});
        QList<int> which = m_trackers.sameTitle(m_trackers.searchTitle(known.title), titles);
        if (which.size() != 1 && season > 1) {
            which.clear();
            for (int i = 0; i < rows.size(); ++i)
                if (beside(rows.first().title, rows.at(i).title).second == season) which << i;
        }
        Rows left;
        if (which.size() == 1) {
            left << rows.at(which.first());
            left.last().begins = 1;
        }
        m_library.setTrackerRows(known.link, service, left);
    }
    follow(known.link);
    emit changed(known.link);
}
