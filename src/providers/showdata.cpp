#include "providers/showdata.h"
#include "providers/provider.h"
#include <QCollator>
#include <QRegularExpression>
#include <QTimeZone>
#include <QtGlobal>
#include <cmath>
#include <algorithm>

// a count in digits, or in Chinese up to the hundreds (十二, 一百零二)
static int countOf(const QString &text) {
    bool ok = false;
    if (const int n = text.toInt(&ok); ok) return n;
    static const QString digits = QStringLiteral("零一二三四五六七八九");
    int total = 0, current = 0;
    for (const QChar c : text) {
        if (const int digit = c == u'两' ? 2 : c == u'〇' ? 0 : int(digits.indexOf(c)); digit >= 0) {
            current = digit;
        } else if (c == u'十' || c == u'百') {
            total += qMax(current, 1) * (c == u'十' ? 10 : 100);
            current = 0;
        } else {
            return -1;
        }
    }
    return total + current;
}

// an issue (第3期, 第三期, the pilot) and its part, bracketed or spaced (第3期 上, 第3期（下）, 第3期上篇)
#define ISSUE_PART R"((?:第\s*(\d+|[零〇一二两三四五六七八九十百]+)\s*期|先导片?)\s*[(（]?\s*([上中下])?\s*[)）]?)"

VarietyTitle VarietyTitle::parse(const QString &title, bool varietyList) {
    VarietyTitle v;
    QString rest = title.simplified();
    // 20261128, 2026-11-28, 2026.11.28, 2026/11/28 or 2026年11月28日, not touching other digits
    static const QRegularExpression day(
        QStringLiteral(R"((?<!\d)(\d{4})(?:(\d\d)(\d\d)|[-./年](\d{1,2})[-./月](\d{1,2})[日号號]?)(?!\d))"));
    for (auto it = day.globalMatch(rest); it.hasNext();) {
        const auto m = it.next();
        const bool joined = m.capturedLength(2) > 0;
        const QDate date(m.captured(1).toInt(), m.captured(joined ? 2 : 4).toInt(), m.captured(joined ? 3 : 5).toInt());
        if (!date.isValid() || date.year() < 1990 || date.year() > 2099) continue;
        v.date = date;
        rest.remove(m.capturedStart(), m.capturedLength());
        break;
    }
    // 11月28日 names its day but not its year, so it gives a label and no air date
    QString monthDay;
    static const QRegularExpression yearless(QStringLiteral(R"((?<!\d)(\d{1,2})月(\d{1,2})[日号號](?!\d))"));
    if (const auto m = yearless.match(rest);
        !v.date.isValid() && m.hasMatch() && QDate(2000, m.captured(1).toInt(), m.captured(2).toInt()).isValid()) {
        monthDay = QStringLiteral("%1%2").arg(m.captured(1).toInt(), 2, 10, QLatin1Char('0'))
                                         .arg(m.captured(2).toInt(), 2, 10, QLatin1Char('0'));
        rest.remove(m.capturedStart(), m.capturedLength());
    }
    static const QRegularExpression edges(QStringLiteral(R"(^[\s\-_:：·.]+|[\s\-_:：·.]+$)"));
    static const QRegularExpression wrapped(QStringLiteral(R"(^[(（\[【](.*)[)）\]】]$)"));
    rest.remove(edges);
    if (const auto inner = wrapped.match(rest); inner.hasMatch()) rest = inner.captured(1).trimmed();

    static const QRegularExpression ordinary(
        QStringLiteral(R"(^\d+(\.\d+)?$|第\s*(?:\d+|[零〇一二两三四五六七八九十百]+)\s*[集话話回](?!顾))"));
    static const QRegularExpression dateOnly(QStringLiteral(R"(^第?期?\s*[(（]?\s*([上中下])?\s*[)）]?\s*篇?$)"));
    static const QRegularExpression main(QStringLiteral("^" ISSUE_PART R"(\s*篇?$)"));
    static const QRegularExpression issue(QStringLiteral(ISSUE_PART));
    if (ordinary.match(rest).hasMatch()) return {};
    const bool dated = v.date.isValid() || !monthDay.isEmpty();
    if (const auto only = dateOnly.match(rest); dated && only.hasMatch()) {
        v.part = only.captured(1);
        v.label = (v.date.isValid() ? v.date.toString(QStringLiteral("MMdd")) : monthDay) + QStringLiteral("期") + v.part;
    } else if (const auto issued = main.match(rest); issued.hasMatch()) {
        v.issue = issued.captured(1).isEmpty() ? 0 : countOf(issued.captured(1));
        v.part = issued.captured(2);
        v.label = rest;
    } else if (const auto of = issue.match(rest); dated || varietyList || of.hasMatch()) {
        // an extra keeps the issue it belongs to (第1期上·嘉宾访谈, 加更第1期), so it can follow it
        v.extra = true;
        if (of.hasMatch()) {
            v.issue = of.captured(1).isEmpty() ? 0 : countOf(of.captured(1));
            v.part = of.captured(2);
        }
        v.label = rest;
    } else {
        return {};
    }
    v.variety = true;
    return v;
}

void ShowData::setPlaylist(QSharedPointer<PlaylistItem> playlist) {
    m_playlist = std::move(playlist);
}

void ShowData::addFact(const char *key, const QString &value) {
    if (const QString text = value.simplified(); !text.isEmpty()) facts.emplaceBack(QLatin1String(key), text);
}

void ShowData::addCount(const char *key, qint64 count) {
    if (count > 0) counts.emplaceBack(QLatin1String(key), count);
}

// sites word it freely ("Finished Airing", "更新至20集/全40集"), so the first rule that matches wins
int ShowData::ended() const {
    // a published video holds all its parts
    if (type == Movie || type == Video || siteEnded) return 1;
    constexpr auto anyCase = QRegularExpression::CaseInsensitiveOption;
    static const std::pair<QRegularExpression, int> rules[] = {
        {QRegularExpression(QStringLiteral(R"(not[ _]yet|upcoming|未完结|未完結)"), anyCase), 0},
        {QRegularExpression(QStringLiteral(R"(finish|complete|\bended\b|cancel|\breleased\b|完结|完結|结局|結局)"), anyCase), 1},
        {QRegularExpression(QStringLiteral(R"(更新至|更新到)")), 0},
        {QRegularExpression(QStringLiteral(R"(全\s*\d+\s*[集话話期]|\d+\s*[集话話期]\s*[全完])")), 1},
        {QRegularExpression(QStringLiteral(R"(airing|releasing|returning|ongoing|hiatus|production|更新|连载|連載|每周|每週)"),
                            anyCase), 0},
    };
    const QString said = status + QLatin1Char(' ') + updateTime;
    // updated to the last of all of them
    static const QRegularExpression upToAll(QStringLiteral(R"((?:更新至|更新到)\s*(\d+)\s*[集话話期].*全\s*(\d+)\s*[集话話期])"));
    if (const auto m = upToAll.match(said); m.hasMatch() && m.captured(1).toInt() >= m.captured(2).toInt()) return 1;
    for (const auto &[pattern, value] : rules)
        if (pattern.match(said).hasMatch()) return value;
    return -1;
}

int ShowData::WatchState::lastWatchedRow(const PlaylistItem &list) const {
    if (lastWatchedLink.isEmpty()) return lastWatchedIndex;
    // the saved row first, since two rows can share a link
    if (const auto item = list.at(lastWatchedIndex); item && item->link == lastWatchedLink) return lastWatchedIndex;
    const int row = list.indexOf(lastWatchedLink);
    return row >= 0 ? row : lastWatchedIndex;
}

void ShowData::addEpisode(int seasonNumber, float number, const QString &episodeLink, const QString &name,
                          bool preview) {
    if (!m_playlist)
        m_playlist = QSharedPointer<PlaylistItem>::create(title, provider, link);
    m_playlist->emplaceBack(seasonNumber, number, episodeLink, name, false, preview);
}

void ShowData::addNumberedEpisode(int seasonNumber, const QString &episodeLink, const QString &label) {
    if (const VarietyTitle variety = VarietyTitle::parse(label, hasVarietyEpisodes()); variety.variety) {
        addVarietyEpisode(seasonNumber, episodeLink, variety);
        return;
    }
    QString digits = label;
    if (label.startsWith(QStringLiteral("第"))) {
        static const QRegularExpression first(QStringLiteral(R"(\d+)"));
        if (const auto match = first.match(label); match.hasMatch()) digits = match.captured(0);
    }
    bool ok = false;
    const float number = digits.toFloat(&ok);
    // a date or an id, never an episode number
    if (ok && number < 100000) addEpisode(seasonNumber, number, episodeLink, {});
    else addEpisode(seasonNumber, -1, episodeLink, label);
}

static bool sameDay(qint64 a, qint64 b) {
    return QDateTime::fromSecsSinceEpoch(a, QTimeZone::UTC).date() == QDateTime::fromSecsSinceEpoch(b, QTimeZone::UTC).date();
}

// 第3期上 and 第3期下 share their number
static QString partOf(const QString &name) {
    static const QRegularExpression part(QStringLiteral("^" ISSUE_PART));
    return part.match(name).captured(2);
}

int PlaylistItem::matchingRow(int placeNumber, qint64 placeAired, const QString &placeName) const {
    const QString part = partOf(placeName);
    int found = -1, best = 0, byPlace = -1, mains = 0;
    for (int i = 0; i < count(); ++i) {
        const PlaylistItem &row = *m_children.at(i);
        if (row.extra || row.preview) continue;
        if (++mains <= placeNumber) byPlace = i;
        const bool sameNumber = int(row.number) == placeNumber;
        const int score = (placeAired > 0 && row.titled && row.airedAt > 0 && sameDay(row.airedAt, placeAired) ? 4 : 0)
                          + (sameNumber ? 2 : 0) + (sameNumber && partOf(row.name) == part ? 1 : 0);
        if (score > best) {
            best = score;
            found = i;
        }
    }
    return found >= 0 ? found : qMax(byPlace, 0);
}

QSharedPointer<PlaylistItem> ShowData::addVarietyEpisode(int seasonNumber, const QString &episodeLink,
                                                         const VarietyTitle &variety, const QString &more) {
    const QString name = more.isEmpty() ? variety.label : variety.label + QLatin1Char(' ') + more;
    addEpisode(seasonNumber, variety.extra ? -1 : float(variety.issue), episodeLink, name);
    const auto item = m_playlist->last();
    item->titled = true;
    item->extra = variety.extra;
    item->displayName = name;
    // noon UTC, so every time zone shows that day
    if (variety.date.isValid()) item->airedAt = QDateTime(variety.date, QTime(12, 0), QTimeZone::UTC).toSecsSinceEpoch();
    m_variety.insert(item.data(), variety);
    return item;
}

bool ShowData::hasVarietyEpisodes() const {
    return m_playlist && std::any_of(m_playlist->children().cbegin(), m_playlist->children().cend(),
                                     [](const QSharedPointer<PlaylistItem> &row) { return row->titled; });
}

void ShowData::orderVarietyEpisodes() {
    const auto read = std::exchange(m_variety, {});
    if (!m_playlist || read.isEmpty()) return;
    const auto &rows = m_playlist->children();
    // the last main of the extra's issue and part, else of its issue, else of its day
    const auto anchorOf = [&](const VarietyTitle &extra) {
        int byPart = -1, byIssue = -1, byDay = -1;
        for (int i = 0; i < rows.size(); ++i) {
            const auto main = read.constFind(rows[i].data());
            if (main == read.cend() || main->extra) continue;
            if (extra.issue >= 0 && main->issue == extra.issue) {
                byIssue = i;
                if (!extra.part.isEmpty() && main->part == extra.part) byPart = i;
            }
            if (extra.date.isValid() && main->date == extra.date) byDay = i;
        }
        return byPart >= 0 ? byPart : byIssue >= 0 ? byIssue : byDay;
    };
    QList<int> anchors(rows.size(), -1);
    QHash<int, QList<int>> following;
    for (int i = 0; i < rows.size(); ++i)
        if (const auto extra = read.constFind(rows[i].data()); extra != read.cend() && extra->extra)
            if (const int anchor = anchorOf(*extra); anchor >= 0) {
                anchors[i] = anchor;
                following[anchor] << i;
            }
    // mains and the rest keep the site's order, each main followed by its extras in theirs
    QList<QSharedPointer<PlaylistItem>> ordered;
    ordered.reserve(rows.size());
    for (int i = 0; i < rows.size(); ++i) {
        if (anchors[i] >= 0) continue;
        ordered << rows[i];
        for (const int extra : following.value(i)) ordered << rows[extra];
    }
    m_playlist->reorder(std::move(ordered));
}

PlaylistItem::PlaylistItem(const QString& name, Provider* provider, const QString &link)
    : name(name), link(link), type(List), m_provider(provider) {}

PlaylistItem::PlaylistItem(int seasonNumber, float number, const QString &link, const QString &name,
                           QSharedPointer<PlaylistItem> parent, bool isLocal, bool preview)
    : name(name), link(link), season(seasonNumber), number(number),
    type(isLocal ? Local : Online), preview(preview), m_parent(parent)
{
    if (number > -1) {
        bool isInt = floorf(number) == number;
        QString seasonStr = seasonNumber != 0 ? QString("S%1").arg(seasonNumber, 2, 10, QChar('0')) : "";
        displayName = seasonStr
                      + (isInt ? QString("E%1").arg(int(number), 2, 10, QChar('0'))
                               : QString::number(number, 'f', 1));
        if (!name.isEmpty())
            displayName += QString("\n%1").arg(name);
    } else {
        displayName = name.isEmpty() ? QObject::tr("Unnamed episode") : name;
    }
}

PlaylistItem::~PlaylistItem() {
    clear();
}

void PlaylistItem::emplaceBack(int seasonNumber, float episodeNumber, const QString &episodeLink, const QString &episodeName,
                               bool isLocal, bool isPreview) {
    m_children.push_back(QSharedPointer<PlaylistItem>::create(seasonNumber, episodeNumber, episodeLink, episodeName,
                                                              sharedFromThis(), isLocal, isPreview));
    updateRowIndices(m_children.size() - 1);
}

void PlaylistItem::append(QSharedPointer<PlaylistItem> value) {
    if (!value) return;
    value->m_parent = sharedFromThis();
    m_children.push_back(value);
    updateRowIndices(m_children.size() - 1);
}

void PlaylistItem::insert(int index, QSharedPointer<PlaylistItem> value) {
    if (!value) return;
    if (index >= 0 && index <= count()) {
        value->m_parent = sharedFromThis();
        m_children.insert(index, value);
        if (m_currentIndex >= index) ++m_currentIndex;
        updateRowIndices(index);
    }
}

void PlaylistItem::move(int from, int to) {
    if (!isValidIndex(from) || !isValidIndex(to) || from == to) return;
    if (m_currentIndex == from)                                  m_currentIndex = to;
    else if (from < m_currentIndex && m_currentIndex <= to)      --m_currentIndex;
    else if (to <= m_currentIndex && m_currentIndex < from)      ++m_currentIndex;
    m_children.move(from, to);
    updateRowIndices(qMin(from, to));
}

void PlaylistItem::reorder(QList<QSharedPointer<PlaylistItem>> rows) {
    if (rows.size() != m_children.size()) return;
    const auto current = currentItem();
    m_children = std::move(rows);
    updateRowIndices();
    m_currentIndex = current ? indexOf(current) : -1;
}

void PlaylistItem::removeAt(int index) {
    if (!isValidIndex(index)) return;
    if (index == m_currentIndex)       m_currentIndex = -1;
    else if (index < m_currentIndex)   m_currentIndex--;
    m_children[index]->m_parent.clear();
    m_children[index]->m_row = -1;
    m_children.removeAt(index);
    updateRowIndices(index);
}

void PlaylistItem::removeOne(const QSharedPointer<PlaylistItem> &value) {
    if (value) removeAt(indexOf(value));
}

void PlaylistItem::clear() {
    for (const auto &child : std::as_const(m_children)) {
        child->m_parent.clear();
        child->m_row = -1;
    }
    m_children.clear();
}

void PlaylistItem::sort() {
    if (m_children.isEmpty()) return;
    auto current = currentItem();
    // folder names as Explorer orders them: Season 2 before Season 10
    QCollator names;
    names.setNumericMode(true);
    names.setCaseSensitivity(Qt::CaseInsensitive);
    std::stable_sort(m_children.begin(), m_children.end(),
                     [&names](const QSharedPointer<PlaylistItem>& a, const QSharedPointer<PlaylistItem>& b) {
                         if (a->isList() && !b->isList()) return true;
                         if (!a->isList() && b->isList()) return false;
                         if (!a->isList() && !b->isList()) {
                             if (a->season == b->season) return a->number < b->number;
                             return a->season < b->season;
                         }
                         return names.compare(a->name, b->name) < 0;
                     });
    if (current)
        setCurrentIndex(indexOf(current));
    updateRowIndices(0);
}

int PlaylistItem::indexOf(const QString &childLink) const {
    for (int i = 0; i < m_children.size(); ++i)
        if (m_children[i]->link == childLink) return i;
    return -1;
}

// trailers stay out of the order and the counts
static bool counts(const PlaylistItem &row) { return !row.preview; }

int PlaylistItem::episodeCount() const {
    return int(std::count_if(m_children.cbegin(), m_children.cend(), [](const auto &row) { return counts(*row); }));
}

// a main episode before the place is watched by it, anything else by its own progress
bool PlaylistItem::isWatched(int row, int place, double watched) const {
    const auto item = at(row);
    return item && (item->progress() >= watched || (row < place && !item->extra));
}

bool PlaylistItem::allWatched(double watched) const {
    const int place = placeIndex();
    for (int i = 0; i < count(); ++i)
        if (counts(*m_children[i]) && !isWatched(i, place, watched)) return false;
    return true;
}

int PlaylistItem::placeCount(int place, double watched) const {
    int n = 0;
    for (int i = 0; i < count(); ++i)
        if (counts(*m_children[i]) && (i == place || isWatched(i, place, watched))) ++n;
    return n;
}

bool PlaylistItem::isValidIndex(int index) const {
    return index >= 0 && index < m_children.size();
}

bool PlaylistItem::setCurrentIndex(int index) {
    if (index != -1 && !isValidIndex(index)) return false;
    if (index != m_currentIndex) m_keptPlace.clear();
    m_currentIndex = index;
    return true;
}

void PlaylistItem::keepPlace(int row) {
    m_keptPlace = at(row);
}

QSharedPointer<PlaylistItem> PlaylistItem::resumeItem(double watched) {
    const auto pick = queued.toStrongRef();
    queued.clear();
    if (pick && pick->parent().data() == this) return pick;
    return at(resumeIndex(watched));
}

int PlaylistItem::placeIndex() const {
    int row = m_currentIndex;
    if (const auto kept = m_keptPlace.toStrongRef(); kept && kept->parent().data() == this) row = kept->row();
    while (isValidIndex(row) && (m_children[row]->preview || m_children[row]->extra)) --row;
    return isValidIndex(row) ? row : -1;
}

int PlaylistItem::resumeIndex(double watched) const {
    int row = placeIndex();
    if (row < 0) {
        row = 0;
        for (int i = 0; i < count(); ++i)
            if (counts(*m_children[i]) && !m_children[i]->isList()) { row = i; break; }
    }
    return continueFrom(row, watched);
}

// the row until watched, the next unwatched, a skipped extra, else (a rewatch) the next main
int PlaylistItem::continueFrom(int row, double watched) const {
    const auto here = at(row);
    if (!here || here->progress() < watched) return row;
    if (const int next = nextUnwatched(row, watched); next >= 0) return next;
    for (int i = 0; i < row; ++i)
        if (const PlaylistItem &before = *m_children[i]; before.extra && before.progress() < watched) return i;
    for (int next = row + 1; next < count(); ++next)
        if (counts(*m_children[next]) && !m_children[next]->extra) return next;
    return row;
}

int PlaylistItem::nextUnwatched(int row, double watched) const {
    for (int next = row + 1; next < count(); ++next)
        if (counts(*m_children[next]) && m_children[next]->progress() < watched) return next;
    return -1;
}

int PlaylistItem::stepRow(int row, int offset) const {
    int next = row + offset;
    while (isValidIndex(next) && !counts(*m_children[next])) next += offset < 0 ? -1 : 1;
    return next;
}

void PlaylistItem::setProgress(double fraction) {
    if (type & List) return;
    m_progress = std::isfinite(fraction) ? qBound(0.0, fraction, 1.0) : 0.0;
    replayedTo = 0;
}

double PlaylistItem::progress() const {
    return (type & List) ? 0.0 : m_progress;
}

void PlaylistItem::updateRowIndices(int startIndex) {
    for (int i = startIndex; i < m_children.size(); ++i) {
        m_children[i]->m_row = i;
    }
}
