#include "providers/showdata.h"
#include "providers/provider.h"
#include <QRegularExpression>
#include <QTimeZone>
#include <QtGlobal>
#include <cmath>
#include <algorithm>

VarietyTitle VarietyTitle::parse(const QString &title, bool varietyList) {
    VarietyTitle v;
    QString rest = title.simplified();
    static const QRegularExpression eight(QStringLiteral(R"((?<!\d)(\d{4})(\d\d)(\d\d)(?!\d))"));
    for (auto it = eight.globalMatch(rest); it.hasNext();) {
        const auto m = it.next();
        const QDate date(m.captured(1).toInt(), m.captured(2).toInt(), m.captured(3).toInt());
        if (!date.isValid() || date.year() < 1990 || date.year() > 2099) continue;
        v.date = date;
        rest.remove(m.capturedStart(), m.capturedLength());
        break;
    }
    static const QRegularExpression edges(QStringLiteral(R"(^[\s\-_:：·.]+|[\s\-_:：·.]+$)"));
    static const QRegularExpression wrapped(QStringLiteral(R"(^[(（\[【](.*)[)）\]】]$)"));
    rest.remove(edges);
    if (const auto inner = wrapped.match(rest); inner.hasMatch()) rest = inner.captured(1).trimmed();

    static const QRegularExpression ordinary(QStringLiteral(R"(^\d+(\.\d+)?$|第\s*\d+\s*[集话話回](?!顾))"));
    static const QRegularExpression dateOnly(QStringLiteral(R"(^第?期?([上中下])?篇?$)"));
    static const QRegularExpression main(QStringLiteral(R"(^(?:第\s*(\d+)\s*期|先导片?)\s*[上中下]?篇?$)"));
    static const QRegularExpression issue(QStringLiteral(R"(第\s*\d+\s*期)"));
    if (ordinary.match(rest).hasMatch()) return {};
    if (const auto day = dateOnly.match(rest); v.date.isValid() && day.hasMatch()) {
        v.label = v.date.toString(QStringLiteral("MMdd")) + QStringLiteral("期") + day.captured(1);
    } else if (const auto issued = main.match(rest); issued.hasMatch()) {
        v.issue = issued.captured(1).isEmpty() ? 0 : issued.captured(1).toInt();
        v.label = rest;
    } else if (v.date.isValid() || varietyList || issue.match(rest).hasMatch()) {
        v.extra = true;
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
    static const QRegularExpression part(QStringLiteral("[期片]([上中下])"));
    return part.match(name).captured(1);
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
    PlaylistItem &list = *m_playlist;
    const auto item = list.last();
    item->titled = true;
    item->extra = variety.extra;
    item->displayName = name;
    if (!variety.date.isValid()) return item;
    // noon UTC, so every time zone shows that day
    item->airedAt = QDateTime(variety.date, QTime(12, 0), QTimeZone::UTC).toSecsSinceEpoch();
    int at = list.count() - 1;
    while (!item->extra && at > 0 && list.at(at - 1)->extra && sameDay(list.at(at - 1)->airedAt, item->airedAt)) --at;
    list.move(list.count() - 1, at);
    return item;
}

bool ShowData::hasVarietyEpisodes() const {
    return m_playlist && std::any_of(m_playlist->children().cbegin(), m_playlist->children().cend(),
                                     [](const QSharedPointer<PlaylistItem> &row) { return row->titled; });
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
        displayName = name.isEmpty() ? "[Unnamed Episode]" : name;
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
    std::stable_sort(m_children.begin(), m_children.end(),
                     [](const QSharedPointer<PlaylistItem>& a, const QSharedPointer<PlaylistItem>& b) {
                         if (a->isList() && !b->isList()) return true;
                         if (!a->isList() && b->isList()) return false;
                         if (!a->isList() && !b->isList()) {
                             if (a->season == b->season) return a->number < b->number;
                             return a->season < b->season;
                         }
                         return a->name < b->name;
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

// trailers and extras are neither counted nor where Next, Continue and the saved place land
static bool counts(const PlaylistItem &row) { return !row.preview && !row.extra; }

int PlaylistItem::episodeCount() const {
    return mainsThrough(count() - 1);
}

int PlaylistItem::mainsThrough(int row) const {
    int n = 0;
    for (int i = 0; i <= row && i < count(); ++i)
        if (counts(*m_children[i])) ++n;
    return n;
}

bool PlaylistItem::isValidIndex(int index) const {
    return index >= 0 && index < m_children.size();
}

bool PlaylistItem::setCurrentIndex(int index) {
    if (index != -1 && !isValidIndex(index)) return false;
    m_currentIndex = index;
    return true;
}

QSharedPointer<PlaylistItem> PlaylistItem::resumeItem(double watched) {
    const auto pick = queued.toStrongRef();
    queued.clear();
    if (pick && pick->parent().data() == this) return pick;
    return at(resumeIndex(watched));
}

int PlaylistItem::placeIndex() const {
    int row = m_currentIndex;
    while (isValidIndex(row) && !counts(*m_children[row])) --row;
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

int PlaylistItem::continueFrom(int row, double watched) const {
    if (const auto here = at(row); here && here->progress() >= watched)
        for (int next = row + 1; next < count(); ++next)
            if (counts(*m_children[next])) return next;
    return row;
}

int PlaylistItem::stepRow(int row, int offset) const {
    int next = row + offset;
    while (isValidIndex(next) && !counts(*m_children[next])) next += offset < 0 ? -1 : 1;
    return next;
}

void PlaylistItem::setProgress(double fraction) {
    if (type & List) return;
    m_progress = std::isfinite(fraction) ? qBound(0.0, fraction, 1.0) : 0.0;
}

double PlaylistItem::progress() const {
    return (type & List) ? 0.0 : m_progress;
}

void PlaylistItem::updateRowIndices(int startIndex) {
    for (int i = startIndex; i < m_children.size(); ++i) {
        m_children[i]->m_row = i;
    }
}
