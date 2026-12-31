#include "providers/showdata.h"
#include "providers/provider.h"
#include "app/settings.h"
#include <QCollator>
#include <QRegularExpression>
#include <QTimeZone>
#include <QtGlobal>
#include <cmath>
#include <algorithm>

int VarietyTitle::countOf(const QString &text) {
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
    // the 第 and 期 around it go with it
    static const QRegularExpression day(QStringLiteral(
        R"((?:第\s*)?(?<!\d)(\d{4})(?:(\d\d)(\d\d)|[-./年](\d{1,2})[-./月](\d{1,2})[日号號]?)(?!\d)(?:\s*期(?![待望间末限许盼货]|中[考测大]))?)"));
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
    // the label a date-only title was given, parsed again when read back from its row
    static const QRegularExpression dayLabel(QStringLiteral(R"(^(\d\d)(\d\d)期([上中下])?$)"));
    static const QRegularExpression main(QStringLiteral("^" ISSUE_PART R"(\s*篇?$)"));
    static const QRegularExpression issue(QStringLiteral(ISSUE_PART));
    if (ordinary.match(rest).hasMatch()) return {};
    const bool dated = v.date.isValid() || !monthDay.isEmpty();
    if (const auto only = dateOnly.match(rest); dated && only.hasMatch()) {
        v.part = only.captured(1);
        v.label = (v.date.isValid() ? v.date.toString(QStringLiteral("MMdd")) : monthDay) + QStringLiteral("期") + v.part;
    } else if (const auto on = dayLabel.match(rest); !dated && on.hasMatch() && QDate(2000, on.captured(1).toInt(), on.captured(2).toInt()).isValid()) {
        v.part = on.captured(3);
        v.label = rest;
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

QString VarietyTitle::kind() const {
    static const QList<std::pair<QString, QString>> kinds{
        {QStringLiteral("特别加更"), QStringLiteral("特别加更")}, {QStringLiteral("加更"), QStringLiteral("加更")}, {QStringLiteral("纯享"), QStringLiteral("纯享")},
        {QStringLiteral("花絮"), QStringLiteral("花絮")}, {QStringLiteral("幕后"), QStringLiteral("花絮")},
        {QStringLiteral("彩蛋"), QStringLiteral("彩蛋")}, {QStringLiteral("抢鲜"), QStringLiteral("抢鲜")},
        {QStringLiteral("回顾"), QStringLiteral("回顾")}, {QStringLiteral("特辑"), QStringLiteral("回顾")},
        {QStringLiteral("会员版"), QStringLiteral("会员版")}, {QStringLiteral("精编"), QStringLiteral("会员版")}};
    for (const auto &[said, kind] : kinds)
        if (label.contains(said)) return kind;
    return QStringLiteral("番外");
}

QString VarietyTitle::head() const {
    const QString of = issue == 0 ? QStringLiteral("先导片") : issue > 0 ? QStringLiteral("第%1期").arg(issue) : QString();
    if (extra) return of.isEmpty() ? kind() : kind() + QLatin1Char(' ') + of;
    return of.isEmpty() ? label.chopped(part.size()) : of;
}

void ShowData::setPlaylist(QSharedPointer<PlaylistItem> playlist) {
    m_playlist = std::move(playlist);
}

QString ShowData::known(const QString &said) {
    static const QRegularExpression nothing(
        QStringLiteral(R"(^(?:[\s/.–—-]*|\?.*|n/?a|none(?: found.*)?|null|undefined|unknown|not available|其[它他]|未知|不详|内详|暂无.*)$)"),
        QRegularExpression::CaseInsensitiveOption);
    const QString text = Html::plain(said);
    return nothing.match(text).hasMatch() ? QString() : text;
}

// names once each, without the title or runs of others (Meitantei Conan 名探偵コナン)
static QString otherNames(const QString &text, const QString &title) {
    static const QRegularExpression separator(QStringLiteral("\\s*[;；,]\\s*"));
    QStringList names{title};
    for (const QString &name : text.split(separator, Qt::SkipEmptyParts))
        if (!names.contains(name, Qt::CaseInsensitive)) names << name;
    QStringList longestFirst = names;
    std::stable_sort(longestFirst.begin(), longestFirst.end(), [](const QString &a, const QString &b) { return a.size() > b.size(); });
    names.removeIf([&](const QString &name) {
        QString rest = name;
        for (const QString &other : std::as_const(longestFirst))
            if (other != name) rest.remove(other, Qt::CaseInsensitive);
        return name == title || rest.trimmed().isEmpty();
    });
    return names.join(QStringLiteral(", "));
}

void ShowData::addFact(const char *key, const QString &value) {
    QString text = known(value);
    if (qstrcmp(key, "names") == 0) text = otherNames(text, title);
    if (text.isEmpty()) return;
    if (qstrcmp(key, "season") == 0) {
        QStringList words = text.split(QLatin1Char(' '));
        for (QString &word : words) word = Provider::seasonName(word);
        text = words.join(QLatin1Char(' '));
    } else if (qstrcmp(key, "length") == 0) {
        // "24m min", "1 hr. 55 min. min", "25 min. per ep."
        static const QRegularExpression hours(QStringLiteral("(\\d+) ?h"), QRegularExpression::CaseInsensitiveOption);
        static const QRegularExpression minutes(QStringLiteral("(\\d+) ?m"), QRegularExpression::CaseInsensitiveOption);
        const int total = hours.match(text).captured(1).toInt() * 60 + minutes.match(text).captured(1).toInt();
        if (total > 0) text = QObject::tr("%1 min").arg(total);
    }
    facts.emplaceBack(QLatin1String(key), text);
}

void ShowData::addPeople(QList<Credit> &people, const QString &line, const QString &role) {
    static const QRegularExpression separator(QStringLiteral("[/,，、;；]")), han(QStringLiteral("\\p{Han}"));
    // headings over a list of their own, unless a role names it (原作：《三体》)
    static const QRegularExpression heading(QStringLiteral("^(?:《.*|第\\S{1,4}[季期集部])$"));
    const QString text = Html::plain(line);
    QStringList names = text.split(separator);
    // a Chinese name holds no space, so three or more parted by them are a list too
    if (const QStringList spaced = text.split(QLatin1Char(' ')); names.size() == 1 && spaced.size() > 2
        && std::all_of(spaced.cbegin(), spaced.cend(), [](const QString &part) { return part.contains(han); }))
        names = spaced;
    for (const QString &each : std::as_const(names))
        if (const QString name = known(each); !name.isEmpty() && !(role.isEmpty() && name.contains(heading)))
            people.append({name, role, {}});
}

bool ShowData::namesPicture(const QString &said) {
    static const QRegularExpression words(
        QStringLiteral(R"(^(?:(?:\d{3,4}p|[248]k|hd|bd|dvd|tc|ts|超清|高清|标清|標清|流畅|流暢|蓝光|藍光|国语|國語|粤语|粵語|中字|正片|全片|全集|完整版|完结|完結|完)(?:播放)?[\s/·-]*)+$)"),
        QRegularExpression::CaseInsensitiveOption);
    return words.match(said).hasMatch();
}

void ShowData::nameFilm() {
    if (!m_playlist || m_playlist->episodeCount() != 1) return;
    const auto &rows = m_playlist->children();
    const auto row = *std::find_if(rows.cbegin(), rows.cend(), [](const auto &one) { return !one->extra && !one->preview; });
    if (row->titled || title.isEmpty()) return;
    static const QRegularExpression film(QStringLiteral("^(?:movie|film|剧场版|劇場版|电影|電影|映画)$"), QRegularExpression::CaseInsensitiveOption);
    const bool said = std::any_of(facts.cbegin(), facts.cend(), [](const auto &fact) {
        return fact.first == QLatin1String("type") && film.match(fact.second).hasMatch();
    });
    if (type != Movie && !said && !namesPicture(row->name)) return;
    row->name = row->displayName = title;
    row->number = 1;
    row->titled = true;
}

void ShowData::tidy() {
    const auto plain = [](auto &...texts) { ((texts = Html::plain(texts)), ...); };
    const auto clean = [](auto &...texts) { ((texts = known(texts)), ...); };
    const auto picture = [](QString &url) { if (!webAddress(QUrl(url))) url.clear(); };
    picture(coverUrl);
    picture(wideCover);
    plain(title, subtitle);
    clean(latestTxt, releaseDate, status, updateTime, score, figure, views);
    // 0 stands for no ratings yet
    if (std::none_of(score.cbegin(), score.cend(), [](QChar c) { return c >= u'1' && c <= u'9'; })) score.clear();
    // the writer's credit at a description's end, as [Written by MAL Rewrite]
    static const QRegularExpression credit(QStringLiteral(R"((?:\s|<br ?/?>)*[\[(](?:Source:|Written by )[^\])]*[\])]\s*((?:</\w+>\s*)*)$)"),
                                           QRegularExpression::CaseInsensitiveOption);
    description.replace(credit, QStringLiteral("\\1"));
    if (known(description).isEmpty()) description.clear();
    for (QString &genre : genres) clean(genre);
    genres.removeAll(QString());
    for (QList<Credit> *people : {&cast, &crew})
        for (Credit &person : *people) {
            plain(person.name, person.role);
            picture(person.photo);
        }
    for (RelatedShow &show : related) {
        plain(show.title, show.note);
        picture(show.cover);
    }
    if (m_playlist)
        for (const auto &row : m_playlist->children()) picture(row->thumbnail);
    nameFilm();
}

int ShowData::year() const {
    static const QRegularExpression said(QStringLiteral(R"((?<!\d)(?:19|20)\d\d(?!\d))"));
    return said.match(releaseDate).captured().toInt();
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
    static const QRegularExpression upToAll(QStringLiteral(R"((?:更新至|更新到)\s*(\d+)\s*[集话話期].*全\s*(\d+)\s*[集话話期])"));
    if (const auto m = upToAll.match(said); m.hasMatch() && m.captured(1).toInt() >= m.captured(2).toInt()) return 1;
    for (const auto &[pattern, value] : rules)
        if (pattern.match(said).hasMatch()) return value;
    return -1;
}

QDate ShowData::dayAfter(QList<QDate> days, QDate today, const QString &weekdays) {
    days.removeIf([](const QDate &day) { return !day.isValid(); });
    std::sort(days.begin(), days.end());
    days.erase(std::unique(days.begin(), days.end()), days.end());
    // three weeks without an episode follow no pattern any more
    if (days.isEmpty() || days.last().addDays(21) < today) return {};
    const QDate newest = days.last();
    const qsizetype n = days.size();
    const auto gap = [&days, n](int back) { return n > back + 1 ? days[n - back - 2].daysTo(days[n - back - 1]) : 0; };
    const qint64 every = gap(0);
    const bool steady = every > 0 && gap(1) == every && gap(2) == every;
    int came[8] = {};
    static const QRegularExpression named(QStringLiteral("周([一二三四五六日天])"));
    for (auto it = named.globalMatch(weekdays); it.hasNext();)
        came[qMin(int(QStringLiteral("一二三四五六日天").indexOf(it.next().captured(1))), 6) + 1] = 2;
    const auto any = [&came](int times) { return std::find(std::begin(came), std::end(came), times) != std::end(came); };
    if (!any(2) && !(steady && every > 7))
        for (const QDate &day : std::as_const(days))
            if (day.daysTo(newest) < 21) ++came[day.dayOfWeek()];
    if (!any(1) && (any(2) || any(3)))
        for (QDate day = qMax(newest.addDays(1), today);; day = day.addDays(1))
            if (came[day.dayOfWeek()]) return day;
    if ((!steady && every != 7) || newest.addDays(3 * every) < today) return {};
    QDate day = newest.addDays(every);
    while (day < today) day = day.addDays(every);
    return day;
}

QDate ShowData::nextDay(QDate today) const {
    if (ended() == 1) return {};
    if (nextEpisodeDay.isValid()) return nextEpisodeDay;
    QList<QDate> days;
    if (m_playlist)
        for (const auto &row : m_playlist->children())
            if (row->airedAt > 0 && !row->extra && !row->preview)
                days << QDateTime::fromSecsSinceEpoch(row->airedAt).date();
    return dayAfter(days, today);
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
    QString text = Html::plain(name);
    // a name that only repeats the number, as Episode 3, 第3集 or the show's title and 3
    static const QRegularExpression bare(QStringLiteral(R"(^[\s.:：·-]*(?:episode|ep|第)?[\s.]*(\d+(?:\.\d+)?)\s*[集话話回]?$)"),
                                         QRegularExpression::CaseInsensitiveOption);
    if (const auto only = bare.match(QString(text).remove(title)); only.hasMatch() && only.captured(1).toFloat() == number) text.clear();
    m_playlist->emplaceBack(seasonNumber, number, episodeLink, text, false, preview);
}

void ShowData::addNumberedEpisode(int seasonNumber, const QString &episodeLink, const QString &said) {
    const QString label = Html::plain(said);
    if (const VarietyTitle variety = VarietyTitle::parse(label, hasVarietyEpisodes()); variety.variety) {
        addVarietyEpisode(seasonNumber, episodeLink, variety);
        return;
    }
    // 273_274 and 0268-0269 are one row of two episodes
    static const QRegularExpression two(QStringLiteral(R"(^第?\s*0*(\d{1,4})\s*[_\-~]\s*0*(\d{1,4})\s*[集话話]?$)"));
    if (const auto pair = two.match(label); pair.hasMatch()) {
        const int first = pair.captured(1).toInt(), second = pair.captured(2).toInt();
        if (second == first + 1) {
            const QString range = QStringLiteral("%1-%2").arg(first).arg(second);
            addEpisode(seasonNumber, float(first), episodeLink, range);
            const auto row = m_playlist->last();
            row->upTo = float(second);
            row->displayName = row->displayName.section(QLatin1Char('\n'), 0, 0) + QLatin1Char('-') + QString::number(second);
            return;
        }
    }
    // 68(前传), 1(超清) and 第12集 大结局 hold a number and a name
    static const QRegularExpression named(QStringLiteral(R"(^第?\s*0*(\d{1,4}(?:\.\d+)?)\s*[集话話回]?\s*(?:[(（\[【]\s*([^)）\]】]+?)\s*[)）\]】]|(?<=[集话話回])\s*[-:：]?\s*(\D.*))$)"));
    if (const auto both = named.match(label); both.hasMatch()) {
        const QString name = both.captured(2) + both.captured(3);
        addEpisode(seasonNumber, both.captured(1).toFloat(), episodeLink, namesPicture(name) ? QString() : name);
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

void ShowData::addFilm(const QString &episodeLink, const QString &name) {
    addEpisode(0, 1, episodeLink, name);
    const auto item = m_playlist->last();
    item->titled = true;
    item->displayName = item->name;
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
        const bool sameNumber = int(row.number) == placeNumber || row.holds(float(placeNumber));
        const int score = (placeAired > 0 && row.titled && row.airedAt > 0 && sameDay(row.airedAt, placeAired) ? 4 : 0)
                          + (sameNumber ? 2 : 0) + (sameNumber && partOf(row.name) == part ? 1 : 0);
        if (score > best) {
            best = score;
            found = i;
        }
    }
    return found >= 0 ? found : qMax(byPlace, 0);
}

int PlaylistItem::sameEpisode(const Asked &asked) const {
    if (asked.extra) return -1;
    // a list of another length may hold another season
    const bool alike = qAbs(episodeCount() - asked.total) <= qMax(2, asked.total / 10);
    const QString part = partOf(asked.name);
    int found = -1, best = 0, place = 0;
    for (int i = 0; i < count(); ++i) {
        const PlaylistItem &row = *m_children.at(i);
        if (row.extra || row.preview) continue;
        ++place;
        const bool day = asked.day.isValid() && row.titled && row.airedAt > 0
                         && QDateTime::fromSecsSinceEpoch(row.airedAt, QTimeZone::UTC).date() == asked.day;
        // where one of the two counts without seasons, its number is the other's place
        const bool numbered = asked.number >= 0 && (row.season == asked.season ? row.holds(asked.number)
                                                    : asked.season == 0 ? float(place) == asked.number
                                                    : row.season == 0 && row.holds(float(asked.place)));
        if (!day && !(alike && numbered)) continue;
        const int score = 1 + (day ? 4 : 0) + (numbered ? 2 : 0) + (partOf(row.name) == part ? 1 : 0);
        if (score > best) {
            best = score;
            found = i;
        }
    }
    return found;
}

QSharedPointer<PlaylistItem> ShowData::addVarietyEpisode(int seasonNumber, const QString &episodeLink,
                                                         const VarietyTitle &variety, const QString &more) {
    const QString name = more.isEmpty() ? variety.label : variety.label + QLatin1Char(' ') + more;
    addEpisode(seasonNumber, variety.extra ? -1 : float(variety.issue), episodeLink, name);
    const auto item = m_playlist->last();
    item->titled = true;
    item->extra = variety.extra;
    item->displayName = item->name;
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
    QList<QSharedPointer<PlaylistItem>> ordered;
    ordered.reserve(rows.size());
    for (int i = 0; i < rows.size(); ++i) {
        if (anchors[i] >= 0) continue;
        ordered << rows[i];
        for (const int extra : following.value(i)) ordered << rows[extra];
    }
    m_playlist->reorder(std::move(ordered));
    // a list of nothing but extras is what the show is
    if (m_playlist->episodeCount() == 0)
        for (const auto &row : m_playlist->children()) row->extra = false;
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
                               : QString("E%1").arg(double(number), 4, 'f', 1, QChar('0')));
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

static bool counts(const PlaylistItem &row) { return !row.preview && !row.extra; }
// Next, autoplay and Continue go through extras while they are shown, never trailers
static bool plays(const PlaylistItem &row) { return !row.preview && (!row.extra || Settings::instance().showExtras()); }

int PlaylistItem::episodeCount() const {
    return int(std::count_if(m_children.cbegin(), m_children.cend(), [](const auto &row) { return counts(*row); }));
}

int PlaylistItem::extraCount() const { return count() - episodeCount(); }

PlaylistItem::Count PlaylistItem::counted() const {
    QMap<int, std::pair<int, int>> seasons;
    for (const auto &row : m_children) {
        const int at = int(row->number);
        if (!counts(*row) || at < 1) continue;
        auto &[first, last] = seasons[row->season];
        first = first ? qMin(first, at) : at;
        last = qMax(last, int(row->lastNumber()));
    }
    Count count;
    if (seasons.size() > 1 && seasons.firstKey() == 0) {
        // rows that name no season are the first one, or specials beside it
        const auto unnamed = seasons.take(0);
        if (!seasons.contains(1)) {
            seasons.insert(1, unnamed);
            count.m_added.insert(0, 0);
        }
    }
    int before = 0, last = 0;
    for (auto it = seasons.cbegin(); it != seasons.cend(); ++it) {
        // a season's numbers start again, or go on from the season before
        const int from = last > 0 && it->first > last ? last : 0;
        count.m_added.insert(it.key(), before - from);
        if (seasons.size() > 1) count.starts << it->first + before - from;
        if (!count.first) count.first = it->first;
        last = it->second;
        before += last - from;
    }
    count.last = before;
    return count;
}

int PlaylistItem::Count::of(const PlaylistItem &episode) const {
    // a double episode has seen its second one too
    const int at = int(episode.lastNumber());
    return counts(episode) && at > 0 && m_added.contains(episode.season) ? at + m_added.value(episode.season) : 0;
}

// a main episode before the place is watched by it, anything else by its own progress
bool PlaylistItem::isWatched(int row, int place, double watched) const {
    const auto item = at(row);
    return item && (item->progress() >= watched || (row < place && !item->extra && !item->unmarked));
}

bool PlaylistItem::allWatched(double watched) const {
    const int place = placeIndex();
    for (int i = 0; i < count(); ++i)
        if (counts(*m_children[i]) && !isWatched(i, place, watched)) return false;
    return true;
}

QVariantList PlaylistItem::passedOver(int place, int to, double watched) const {
    QVariantList rows;
    for (int i = 0; i < to && i < count(); ++i)
        if (const PlaylistItem &row = *m_children[i]; counts(row) && (row.skipped || (i >= place && !row.unmarked && row.progress() < watched))) rows << i;
    return rows;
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
    if (index != m_currentIndex) keepPlace(-1);
    m_currentIndex = index;
    return true;
}

void PlaylistItem::keepPlace(int row) {
    m_keptPlace = at(row);
    m_placeless = false;
}

void PlaylistItem::keepNoPlace() {
    m_keptPlace.clear();
    m_placeless = true;
}

QSharedPointer<PlaylistItem> PlaylistItem::startsAt(double watched) const {
    const auto pick = queued.toStrongRef();
    return pick && pick->parent().data() == this ? pick : at(resumeIndex(watched));
}

QSharedPointer<PlaylistItem> PlaylistItem::resumeItem(double watched) {
    const auto start = startsAt(watched);
    queued.clear();
    return start;
}

int PlaylistItem::placeIndex() const {
    if (m_placeless) return -1;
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
            if (plays(*m_children[i]) && !m_children[i]->isList()) { row = i; break; }
    }
    return continueFrom(row, watched);
}

// the row until watched, then the next unwatched one; in a rewatch the next main episode
int PlaylistItem::continueFrom(int row, double watched) const {
    const auto here = at(row);
    if (!here || here->progress() < watched) return row;
    if (const int next = nextUnwatched(row, watched); next >= 0) return next;
    for (int i = 0; i < row; ++i)
        if (const PlaylistItem &before = *m_children[i]; (before.extra || before.unmarked) && plays(before) && before.progress() < watched) return i;
    for (int next = row + 1; next < count(); ++next)
        if (counts(*m_children[next])) return next;
    return row;
}

int PlaylistItem::nextUnwatched(int row, double watched) const {
    for (int next = row + 1; next < count(); ++next)
        if (plays(*m_children[next]) && m_children[next]->progress() < watched) return next;
    return -1;
}

int PlaylistItem::stepRow(int row, int offset) const {
    int next = row + offset;
    while (isValidIndex(next) && !plays(*m_children[next])) next += offset < 0 ? -1 : 1;
    return next;
}

void PlaylistItem::setProgress(double fraction) {
    if (type & List) return;
    m_progress = std::isfinite(fraction) ? qBound(0.0, fraction, 1.0) : 0.0;
    replayedTo = 0;
}

void PlaylistItem::describeAs(const PlaylistItem &fresh) {
    name = fresh.name;
    displayName = fresh.displayName;
    season = fresh.season;
    number = fresh.number;
    upTo = fresh.upTo;
    copies = fresh.copies;
    preview = fresh.preview;
    extra = fresh.extra;
    titled = fresh.titled;
    thumbnail = fresh.thumbnail;
    airedAt = fresh.airedAt;
    availableAt = fresh.availableAt;
}

double PlaylistItem::progress() const {
    return (type & List) ? 0.0 : m_progress;
}

void PlaylistItem::updateRowIndices(int startIndex) {
    for (int i = startIndex; i < m_children.size(); ++i) {
        m_children[i]->m_row = i;
    }
}
