#include "media/player/subtitles.h"
#include "app/hans.h"
#include "app/logger.h"
#include "library/choices.h"
#include "app/settings.h"
#include "net/client.h"
#include "system/platform.h"
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QTemporaryDir>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <cmath>
#include <limits>

namespace {

constexpr double kFar = std::numeric_limits<double>::max();

bool isPicture(const QString &codec) {
    static const QSet<QString> pictures{"hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub"};
    return pictures.contains(codec);
}

bool isStyled(const QString &codec) { return codec == QLatin1String("ass") || codec == QLatin1String("ssa"); }
bool isStyledFile(const QUrl &url) { return isStyled(QFileInfo(url.path()).suffix().toLower()); }

// the text codecs ffmpeg turns into a file Cues reads
bool isText(const QString &codec) {
    static const QSet<QString> texts{"ass", "ssa", "subrip", "srt", "webvtt", "mov_text", "text"};
    return texts.contains(codec);
}

// one ffmpeg run reads the whole video anyway, so it extracts every text track
QHash<qint64, CueSheet> tracksOf(const QString &video, const QList<Subtitle> &rows, const CancelToken &cancel) {
    QDir().mkpath(Settings::tempDir());
    QTemporaryDir folder(Settings::tempDir() + QStringLiteral("/tracks"));
    if (!folder.isValid()) return {};
    QStringList args{"-hide_banner", "-v", "error", "-nostdin", "-i", QDir::toNativeSeparators(video)};
    for (const Subtitle &row : rows) {
        const bool styled = isStyled(row.codec);
        args << "-map" << QStringLiteral("0:%1").arg(row.stream) << "-c:s" << (styled ? "copy" : "srt") << "-f" << (styled ? "ass" : "srt")
             << QDir::toNativeSeparators(folder.filePath(QString::number(row.id)));
    }
    QProcess ffmpeg;
    ffmpeg.start(Settings::toolPath(QStringLiteral("ffmpeg.exe")), args);
    Platform::runToEnd(ffmpeg, -1, [&cancel] { return cancel.isCancelled(); });
    if (cancel.isCancelled()) return {};
    QHash<qint64, CueSheet> sheets;
    for (const Subtitle &row : rows)
        if (QFile file(folder.filePath(QString::number(row.id))); file.open(QIODevice::ReadOnly))
            sheets.insert(row.id, Cues::parse(QString::fromUtf8(file.readAll())));
    if (sheets.isEmpty())
        logWarn() << "Subtitles" << "ffmpeg gave no track of" << QFileInfo(video).fileName() << QString::fromUtf8(ffmpeg.readAllStandardError()).trimmed();
    return sheets;
}

QUrl addressOf(const QString &path) {
    return QDir::isAbsolutePath(path) ? QUrl::fromLocalFile(QDir::cleanPath(path)) : QUrl(path);
}

QString pathOf(const QUrl &url) { return url.isLocalFile() ? QDir::cleanPath(url.toLocalFile()) : url.toString(); }

double rounded(double seconds) { return std::round(seconds * 10) / 10; }

// a file of signs at another speed, which mpv has no setting for beside danmaku
QString stretched(const QString &path, double rate) {
    if (rate == 1) return path;
    const QString to = path + QString::asprintf(".%.4f.ass", rate);
    if (QFileInfo(to).size() > 0) return to;
    QFile from(path);
    QSaveFile out(to);
    if (!from.open(QIODevice::ReadOnly) || !out.open(QIODevice::WriteOnly)) return path;
    out.write(Cues::retimed(QString::fromUtf8(from.readAll()), {0, rate}).toUtf8());
    return out.commit() ? to : path;
}

}

SubtitleSlot::SubtitleSlot(Subtitles &subtitles, int slot) : m_subtitles(subtitles), m_slot(slot) {}
qint64  SubtitleSlot::trackId() const { return m_subtitles.idAt(m_slot); }
QString SubtitleSlot::name() const { return m_subtitles.nameOf(trackId()); }
QString SubtitleSlot::detail() const {
    return m_subtitles.data(m_subtitles.index(m_subtitles.indexOf(trackId())), Subtitles::DetailRole).toString();
}
QString SubtitleSlot::family() const { const Subtitle *row = m_subtitles.at(m_slot); return row ? TrackLanguage::fontFamily(row->lang) : QString(); }
double SubtitleSlot::delay() const { const Subtitle *row = m_subtitles.at(m_slot); return row ? row->delay : 0; }
double SubtitleSlot::moved() const { const Subtitle *row = m_subtitles.at(m_slot); return row ? row->fit.shift : 0; }
void   SubtitleSlot::setDelay(double seconds) { m_subtitles.setDelay(m_slot + 1, seconds); }

void SubtitleLines::setLines(const QList<Cue> &first, const QList<Cue> &second) {
    QList<Line> lines;
    lines.reserve(first.size());
    for (const Cue &cue : first) lines.append({cue.start, cue.text, {}});
    qsizetype from = 0;
    QList<Line> alone;
    for (const Cue &cue : second) {
        while (from < first.size() && first[from].end <= cue.start) ++from;
        qsizetype best = -1;
        double most = 0;
        for (qsizetype i = from; i < first.size() && first[i].start < cue.end; ++i)
            if (const double shared = qMin(first[i].end, cue.end) - qMax(first[i].start, cue.start); shared > most) { most = shared; best = i; }
        if (best < 0) alone.append({cue.start, {}, cue.text});
        else lines[best].second += (lines[best].second.isEmpty() ? QString() : QStringLiteral("\n")) + cue.text;
    }
    lines += alone;
    std::stable_sort(lines.begin(), lines.end(), [](const Line &a, const Line &b) { return a.start < b.start; });

    // streamed lines grow while playing, so only new rows change and the view stays put
    const int same = int(std::mismatch(m_lines.cbegin(), m_lines.cend(), lines.cbegin(), lines.cend()).first - m_lines.cbegin());
    const int kept = int(std::lower_bound(m_shown.cbegin(), m_shown.cend(), same) - m_shown.cbegin());
    if (kept == 0) {
        m_lines = std::move(lines);
        show();
        return;
    }
    if (kept < count()) {
        beginRemoveRows({}, kept, count() - 1);
        m_shown.resize(kept);
        endRemoveRows();
    }
    m_lines = std::move(lines);
    QList<int> more;
    for (int i = same; i < m_lines.size(); ++i)
        if (matches(m_lines[i])) more << i;
    if (!more.isEmpty()) {
        beginInsertRows({}, kept, kept + int(more.size()) - 1);
        m_shown += more;
        endInsertRows();
    }
    emit countChanged();
    setTime(m_time);
}

bool SubtitleLines::matches(const Line &line) const {
    if (m_filter.isEmpty()) return true;
    const QString wanted = Hans::fold(m_filter);
    return Hans::fold(line.first).contains(wanted, Qt::CaseInsensitive) || Hans::fold(line.second).contains(wanted, Qt::CaseInsensitive);
}

void SubtitleLines::show() {
    beginResetModel();
    m_shown.clear();
    for (int i = 0; i < m_lines.size(); ++i)
        if (matches(m_lines[i])) m_shown << i;
    const int before = std::exchange(m_current, -1);
    endResetModel();
    emit countChanged();
    setTime(m_time);
    if (m_current < 0 && before >= 0) emit currentChanged();
}

void SubtitleLines::setFilter(const QString &filter) {
    if (m_filter == filter.trimmed()) return;
    m_filter = filter.trimmed();
    emit filterChanged();
    show();
}

void SubtitleLines::setTime(double seconds) {
    m_time = seconds;
    const auto after = std::upper_bound(m_shown.cbegin(), m_shown.cend(), seconds + 0.05,
                                        [this](double time, int line) { return time < m_lines[line].start; });
    const int now = int(after - m_shown.cbegin()) - 1;
    if (now == m_current) return;
    m_current = now;
    emit currentChanged();
}

QVariant SubtitleLines::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_shown.size()) return {};
    const Line &line = m_lines[m_shown[index.row()]];
    switch (role) {
    case TimeRole:   return line.start;
    case FirstRole:  return line.first;
    case SecondRole: return line.second;
    default:         return {};
    }
}

QHash<int, QByteArray> SubtitleLines::roleNames() const {
    return {{TimeRole, "time"}, {FirstRole, "first"}, {SecondRole, "second"}};
}

Subtitles::Subtitles(QObject *parent) : QAbstractListModel(parent) {
    tellNone();
    connect(this, &Subtitles::slotsChanged, this, [this] {
        tellNone();
        emit m_first.changed();
        emit m_second.changed();
        if (!m_rows.isEmpty()) emit dataChanged(index(0), index(count() - 1));
    });
    const Settings &settings = Settings::instance();
    for (const auto changed : {&Settings::trackLanguagesChanged, &Settings::subtitleKeysChanged})
        connect(&settings, changed, this, [this] {
            m_lookedFor.clear();
            m_missedAt.clear();
            choose();
        });
    connect(&m_lookup, &Lookup::silent, this, [this] { emit said(tr("No sound for “%1”").arg(m_lookup.word())); });
    connect(&settings, &Settings::subStyleChanged, this, [this] {
        arrange();
        tellNeeds();
    });
    connect(&settings, &Settings::subSecondBlurChanged, this, &Subtitles::blurredChanged);
}

Subtitles::~Subtitles() {
    m_cancel.cancel();
    m_runs.waitAll("Subtitles");
}

const Subtitle *Subtitles::find(qint64 id) const {
    const int at = indexOf(id);
    return at < 0 ? nullptr : &m_rows[at];
}
Subtitle *Subtitles::find(qint64 id) { return const_cast<Subtitle *>(std::as_const(*this).find(id)); }

int Subtitles::indexOf(qint64 id) const {
    if (id != 0)
        for (int i = 0; i < m_rows.size(); ++i)
            if (m_rows[i].id == id) return i;
    return -1;
}

int Subtitles::slotOf(const QUrl &url) const {
    int both = 0;
    for (const Subtitle &row : m_rows)
        if (row.url == url && row.added()) both |= slotOf(row.id);
    return both;
}

void Subtitles::add(Subtitle row, int at) {
    if (row.id == 0) row.id = m_nextId--;
    if (at < 0) at = count();
    beginInsertRows({}, at, at);
    m_rows.insert(at, std::move(row));
    endInsertRows();
    emit countChanged();
}

QString Subtitles::codecName(const QString &codec) {
    static const QHash<QString, QString> names{{"subrip", "SRT"}, {"ass", "ASS"}, {"ssa", "SSA"}, {"webvtt", "WebVTT"},
                                               {"hdmv_pgs_subtitle", "PGS"}, {"dvd_subtitle", "VobSub"}, {"mov_text", "Text"}};
    return codec.isEmpty() ? QString() : names.value(codec, codec.toUpper());
}

QString Subtitles::nameOf(qint64 id) const {
    const Subtitle *row = find(id);
    if (!row) return {};
    const QString name = kindOf(*row);
    int same = 1;
    for (const Subtitle &other : m_rows) {
        if (other.id == id) break;
        same += other.origin == row->origin && row->added() && kindOf(other) == name;
    }
    return same > 1 ? name + QLatin1Char(' ') + QString::number(same) : name;
}

QString Subtitles::kindOf(const Subtitle &row) const {
    const QString lang = TrackLanguage::displayName(row.lang);
    const auto joined = [&lang](const QString &what) { return lang.isEmpty() ? what : lang + QStringLiteral(" · ") + what; };
    if (row.origin == Subtitle::Found) return joined(row.release.section(QLatin1Char('\t'), 0, 0));
    if (row.origin == Subtitle::File) return lang.isEmpty() ? row.title : joined(tr("File"));
    if (row.half != 0) return lang;
    if (!row.title.isEmpty()) return TrackLanguage::label(row.title, row.lang);
    if (row.forced) return joined(tr("Forced"));
    const bool alone = std::none_of(m_rows.cbegin(), m_rows.cend(), [&row](const Subtitle &other) {
        return other.id != row.id && !other.added() && other.title.isEmpty() && other.lang == row.lang;
    });
    if (const QString codec = codecName(row.codec); !codec.isEmpty() && !(alone && !lang.isEmpty())) return joined(codec);
    return lang.isEmpty() ? tr("Subtitle %1").arg(indexOf(row.id) + 1) : lang;
}

QVariant Subtitles::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const Subtitle &row = m_rows[index.row()];
    switch (role) {
    case IdRole:     return row.id;
    case NameRole:   return nameOf(row.id);
    case DetailRole: return row.origin == Subtitle::Found ? row.release.section(QLatin1Char('\t'), 2)
                          : (row.origin == Subtitle::File && !row.lang.isEmpty()) || row.half != 0 ? row.title : QString();
    case SlotRole:   return slotOf(row.id);
    case FailedRole: return row.state == Subtitle::Failed;
    default:         return {};
    }
}

QHash<int, QByteArray> Subtitles::roleNames() const {
    return {{IdRole, "trackId"}, {NameRole, "name"}, {DetailRole, "detail"}, {SlotRole, "slot"}, {FailedRole, "failed"}};
}

QString Subtitles::ownLanguage() const {
    const QString chosen = Settings::instance().subtitleLanguage();
    return !chosen.isEmpty() ? chosen : m_fallbackLanguage.isEmpty() ? QStringLiteral("en") : m_fallbackLanguage;
}

QString Subtitles::showLanguage() const { return m_hints.spoken.isEmpty() ? m_audioLanguage : m_hints.spoken; }

// true for signs, songs or commentary, which are not what is said
bool Subtitles::partial(const Subtitle &row) {
    static const QRegularExpression part(QStringLiteral(R"(\b(forced|signs?|songs?|karaoke|commentary)\b)"), QRegularExpression::CaseInsensitiveOption);
    // an added one's title is its file name, which can hold the show's own title words
    return row.forced || (!row.added() && part.match(row.title).hasMatch());
}

QList<Subtitles::Wish> Subtitles::wishes(bool saved) const {
    const Settings &settings = Settings::instance();
    const QString own = ownLanguage(), spoken = showLanguage();
    QString added = settings.secondSubtitleLanguage();
    if (added == QLatin1String("show")) added = spoken;
    // a pick a search found counts only while its language is still one searched for
    const auto still = [&](const TrackPrefs::Pick &pick) {
        const bool wanted = !pick.found || pick.lang.isEmpty() || TrackLanguage::same(pick.lang, own) || TrackLanguage::same(pick.lang, added)
                            || SubDl::asked(settings.subdlLanguages(), pick.lang);
        return saved && wanted ? pick : TrackPrefs::Pick{};
    };
    const TrackPrefs::Pick first = still(m_saved.first), second = still(m_saved.second);
    if (m_saved.first.off) return {};
    const auto picked = [this](const TrackPrefs::Pick &pick, qint64 row) {
        return Wish{pick.lang.isEmpty() ? TrackLanguage::of({}, pick.title) : pick.lang, pick, row};
    };
    if (first.isSet() && second.isSet()) return {picked(first, m_pickedRow[0]), picked(second, m_pickedRow[1])};

    if (!first.isSet() && !second.isSet() && settings.subtitleMode() == 1 && TrackLanguage::same(m_audioLanguage, own)) return {};
    const bool pair = !m_saved.second.off && !added.isEmpty() && !TrackLanguage::same(added, own);
    Wish mine{own}, other{added};
    if (first.isSet()) {
        const Wish one = picked(first, m_pickedRow[0]);
        if (pair && TrackLanguage::same(one.lang, own)) mine = one;
        else if (pair && TrackLanguage::same(one.lang, added)) other = one;
        else return {one};
    }
    QList<Wish> lines = !pair ? QList{mine} : TrackLanguage::same(own, spoken) ? QList{mine, other} : QList{other, mine};
    if (second.isSet()) {
        // what was above it was a file of the user's, which stays with its episode
        const Wish below = picked(second, m_pickedRow[1]);
        lines.removeIf([&](const Wish &line) { return TrackLanguage::same(line.lang, below.lang); });
        return lines.isEmpty() ? QList{below} : QList{lines.first(), below};
    }
    if (!pair && settings.subtitleMode() == 2) return {Wish{m_audioLanguage, {}, 0, true}};
    return lines;
}

int Subtitles::match(const Wish &wish, qint64 taken) const {
    int best = -1, most = 0;
    for (int i = 0; i < m_rows.size(); ++i) {
        const Subtitle &row = m_rows[i];
        if (row.id == taken || row.state == Subtitle::Failed || (wish.forced && !row.forced)) continue;
        if (row.id == wish.row) return i;
        const TrackPrefs::Pick &pick = wish.pick;
        const bool titled = !pick.title.isEmpty() && row.title == pick.title;
        const bool placed = pick.title.isEmpty() && i == pick.index;
        const bool spoken = TrackLanguage::same(row.lang, wish.lang) || (wish.forced && wish.lang.isEmpty());
        // a language says more than a title or a place in the list
        if (!spoken && !(titled && (row.lang.isEmpty() || wish.lang.isEmpty())) && !(placed && wish.lang.isEmpty())) {
            // it can be the other half of a file with two languages, which shows once that is read
            const bool unknown = row.state == Subtitle::Unread || row.state == Subtitle::Reading;
            if (titled && unknown && most == 0 && (row.origin == Subtitle::Site || extractable(row))) { most = 1; best = i; }
            continue;
        }
        static const QRegularExpression described(QStringLiteral(R"(\b(SDH|CC|HI|hearing)\b)"), QRegularExpression::CaseInsensitiveOption);
        const int score = 2 + 256 * (!partial(row) || titled || placed) + 128 * ((row.origin == Subtitle::Found) == pick.found) + 64 * titled
                          + 32 * placed + 8 * (row.lang == wish.lang) + 4 * !row.picture + 2 * !described.match(row.title).hasMatch() + row.preferred;
        if (score > most) { most = score; best = i; }
    }
    return best;
}

const Subtitle *Subtitles::keptRow(const Kept &kept) const {
    const Subtitle *found = nullptr;
    const QUrl url = addressOf(kept.path);
    for (const Subtitle &row : m_rows)
        if (row.added() && row.url == url && row.state != Subtitle::Failed && (!found || TrackLanguage::same(row.lang, kept.lang))) found = &row;
    return found;
}

void Subtitles::choose() {
    if (!m_loaded) return;
    std::array<qint64, 2> ids{};
    const auto fill = [&](const QList<Wish> &lines) {
        QStringList on;
        for (const qint64 id : ids)
            if (const Subtitle *row = find(id)) on << row->lang;
        QList<Wish> open;
        for (const Wish &wish : lines) {
            // both lines can be of one language, so each that is on answers one wish
            const auto there = std::find_if(on.cbegin(), on.cend(), [&](const QString &lang) { return TrackLanguage::same(lang, wish.lang); });
            if (there == on.cend()) open << wish;
            else on.erase(there);
        }
        for (int i = 0; i < lines.size() && !open.isEmpty(); ++i) {
            if (ids[i] != 0) continue;
            const auto here = std::find_if(open.cbegin(), open.cend(), [&](const Wish &wish) { return wish.lang == lines[i].lang; });
            const Wish wish = open.takeAt(here == open.cend() ? 0 : here - open.cbegin());
            const int row = match(wish, ids[1 - i]);
            // signs alone are no line of a pair
            if (row >= 0 && (lines.size() == 1 || wish.pick.isSet() || !partial(m_rows[row]))) ids[i] = m_rows[row].id;
        }
    };
    // the other Chinese script is better than none
    const auto written = [this](QList<Wish> lines) {
        const auto has = [this](const QString &lang) {
            return std::any_of(m_rows.cbegin(), m_rows.cend(), [&](const Subtitle &row) {
                return TrackLanguage::same(row.lang, lang) && row.state != Subtitle::Failed && !partial(row);
            });
        };
        for (Wish &wish : lines) {
            if (!wish.lang.startsWith(QLatin1String("zh-")) || has(wish.lang)) continue;
            const QString other = wish.lang == QLatin1String("zh-Hans") ? QStringLiteral("zh-Hant") : QStringLiteral("zh-Hans");
            if (std::none_of(lines.cbegin(), lines.cend(), [&](const Wish &one) { return one.lang == other; })) wish.lang = other;
        }
        return lines;
    };
    const QList<Wish> lines = written(wishes());
    if (!m_saved.first.off) {
        const bool alike = m_kept.size() == 2 && TrackLanguage::same(m_kept[0].lang, m_kept[1].lang);
        for (const Kept &kept : std::as_const(m_kept)) {
            const Subtitle *row = keptRow(kept);
            if (!row || row->id == ids[0]) continue;
            const auto line = std::find_if(lines.cbegin(), lines.cend(), [&](const Wish &wish) { return TrackLanguage::same(row->lang, wish.lang); });
            // one found by itself is for the languages the show has on
            if (line == lines.cend() && row->origin == Subtitle::Found && !row->lang.isEmpty()) continue;
            // in the show's order, which does not tell two of one language apart
            const bool there = kept.slot > 0 && kept.slot <= lines.size() && TrackLanguage::same(row->lang, lines[kept.slot - 1].lang);
            const qsizetype place = line == lines.cend() || alike || there ? qMax(0, kept.slot - 1) : line - lines.cbegin();
            if (ids[size_t(place)] == 0) ids[size_t(place)] = row->id;
        }
    }
    fill(lines);
    // an episode without the show's languages starts as any other video does
    if (ids[0] == 0 && ids[1] == 0 && m_saved.first.isSet()) fill(written(wishes(false)));
    if (ids[0] == 0 && ids[1] == 0 && !lines.isEmpty() && Settings::instance().subtitleMode() != 2)
        for (const Subtitle &row : std::as_const(m_rows))
            if (ids[0] == 0 && row.origin == Subtitle::InVideo && row.state != Subtitle::Failed
                && (partial(row) ? row.forced && TrackLanguage::same(row.lang, m_audioLanguage) : row.preferred))
                ids[0] = row.id;
    if (ids[0] == 0) ids = {ids[1], 0};
    if (const Subtitle *row = find(ids[0]); row && row->half != 0 && ids[1] == 0 && !m_saved.second.off && !m_saved.second.isSet())
        ids = halves(*row);
    show(ids);
    lookForMissing();
}

// the show's own language above the other, else as the file has them
std::array<qint64, 2> Subtitles::halves(const Subtitle &row) const {
    const Subtitle *other = find(row.half);
    const Subtitle *upper = indexOf(row.id) < indexOf(other->id) ? &row : other;
    if (upper->lang != showLanguage() && TrackLanguage::same(find(upper->half)->lang, showLanguage())) upper = find(upper->half);
    return {upper->id, upper->half};
}

void Subtitles::show(const std::array<qint64, 2> &ids) {
    const bool changed = std::exchange(m_on, ids) != ids;
    for (const qint64 id : ids) {
        Subtitle *row = find(id);
        if (!row) continue;
        // its language can show only once it is read
        if (const auto delay = m_saved.delays.constFind(row->lang); delay != m_saved.delays.cend() && !row->added() && !row->delayed) {
            row->delay = *delay;
            row->delayed = true;
        }
        read(id);
    }
    if (changed) {
        logInfo() << "Subtitles" << "showing" << (m_on[0] ? nameOf(m_on[0]) : QStringLiteral("none"))
                  << (m_on[1] ? QStringLiteral("over ") + nameOf(m_on[1]) : QString());
    }
    lineUp();
    arrange();
    emit slotsChanged();
    tellNeeds();
}

void Subtitles::apply(std::array<qint64, 2> ids) {
    // one that failed is read again once it is asked for
    for (const qint64 id : ids)
        if (Subtitle *row = find(id); row && slotOf(id) == 0 && row->state == Subtitle::Failed) row->state = Subtitle::Unread;
    if (ids[0] == 0) ids = {ids[1], 0};
    const bool had = m_on[1] != 0;
    const auto picked = [this](qint64 id, const TrackPrefs::Pick &before) {
        const Subtitle &row = *find(id);
        // a file of the user's is this episode's alone, which saveKept keeps
        if (row.origin == Subtitle::File) return before.off ? TrackPrefs::Pick{} : before;
        const bool found = row.origin == Subtitle::Found;
        return TrackPrefs::Pick{found ? QString() : row.title, row.lang, found || !row.title.isEmpty() ? -1 : indexOf(id), found, false};
    };
    const Subtitle *first = find(ids[0]);
    const TrackPrefs before = m_saved;
    m_saved.first = first ? picked(ids[0], before.first) : TrackPrefs::Pick{.off = true};
    if (ids[1] != 0) m_saved.second = picked(ids[1], before.second);
    else if (had || !first || first->half != 0) m_saved.second = {.off = true};
    m_pickedRow = ids;
    // of two in one language the first is what the next episode follows
    for (const qint64 id : {ids[1], ids[0]})
        if (const Subtitle *row = find(id); row && row->origin == Subtitle::Found) m_saved.releases[row->lang] = row->release;
    show(ids);
    saveKept();
    emit prefsChanged();
    lookForMissing();
}

void Subtitles::pick(qint64 id, int slot) {
    if (!m_loaded || !find(id)) return;
    std::array<qint64, 2> ids = m_on;
    const int has = slotOf(id);
    if (has != 0 && !m_visible && (slot == 0 || slot == has)) return setVisible(true);
    if (has != 0 && (slot == 0 || slot == has)) {
        ids[has - 1] = 0;
    } else {
        // another of the second line's language takes its place, not the first's
        const bool below = slot == 0 && two() && TrackLanguage::same(at(1)->lang, find(id)->lang) && !TrackLanguage::same(at(0)->lang, find(id)->lang);
        const int to = slot == 2 || below ? 1 : 0;
        if (has != 0) ids[has - 1] = ids[to];
        ids[to] = id;
    }
    m_before = slot == 0 && find(id)->lang.isEmpty() ? m_on : std::array<qint64, 2>{};
    apply(ids);
    if (any()) setVisible(true);
}

void Subtitles::settle(qint64 id) {
    const int slot = slotOf(id);
    const Subtitle &row = *find(id), *other = find(m_on[2 - slot]), *before = find(m_before[0]);
    std::array<qint64, 2> ids = m_on;
    if (row.half != 0) {
        if (!other) ids = halves(row);
        else if (TrackLanguage::same(other->lang, row.lang)) ids[slot - 1] = row.half;
    } else if (slot == 1 && before && other && m_before[1] == other->id && TrackLanguage::same(other->lang, row.lang)
               && !TrackLanguage::same(before->lang, row.lang)) {
        ids = {before->id, id};
    }
    m_before = {};
    apply(ids);
}

void Subtitles::swap() {
    if (two()) apply({m_on[1], m_on[0]});
}

void Subtitles::clear() {
    if (m_loaded) apply({0, 0});
}

void Subtitles::toggle() {
    if (any()) { setVisible(!m_visible); return; }
    if (!m_loaded || m_rows.isEmpty()) return;
    // nothing is picked, so this asks for what the languages give, or for any
    m_saved.first = m_saved.second = {};
    m_pickedRow = {};
    choose();
    apply(any() ? m_on : std::array<qint64, 2>{m_rows[qMax(0, match(Wish{ownLanguage()}, 0))].id, 0});
    setVisible(true);
}

void Subtitles::setVisible(bool visible) {
    if (m_visible == visible) return;
    m_visible = visible;
    m_saved.subtitlesVisible = visible;
    emit visibleChanged();
    tellNeeds();
    emit prefsChanged();
}

bool Subtitles::blurred() const { return Settings::instance().subSecondBlur(); }
void Subtitles::setBlurred(bool blurred) { Settings::instance().setSubSecondBlur(blurred); }

void Subtitles::hold(bool on) {
    const bool before = veiled();
    m_held = on;
    if (veiled() != before) emit blurredChanged();
}

void Subtitles::setPaused(bool paused) {
    const bool before = veiled();
    m_paused = paused;
    if (veiled() != before) emit blurredChanged();
}

void Subtitles::setDelay(int slot, double seconds) {
    Subtitle *row = find(m_on[slot - 1]);
    if (!row) return;
    seconds = rounded(qBound(-3600.0, seconds, 3600.0));
    if (qFuzzyCompare(row->delay + 100, seconds + 100)) return;
    const double by = seconds - row->delay;
    row->delay = seconds;
    if (Subtitle *other = find(m_on[1]); slot == 1 && m_linked && other) other->delay = rounded(other->delay + by);
    // both are now as the user wants them; of two in one language the first speaks for it
    for (const qint64 id : {m_on[1], m_on[0]}) {
        Subtitle *on = find(id);
        if (!on) continue;
        on->delayed = true;
        if (!on->added()) m_saved.delays[on->lang] = on->delay;
    }
    arrange();
    emit slotsChanged();
    tellNeeds();
    emit said((slot == 1 ? tr("Subtitle delay %1 s") : tr("Second subtitle delay %1 s")).arg(seconds, 0, 'f', 1));
    saveKept();
    emit prefsChanged();
}

qint64 Subtitles::open(const QUrl &url, const QString &title, const QString &lang, const QString &release, int slot) {
    if (!m_loaded) return 0;
    qint64 id = 0;
    for (const Subtitle &row : std::as_const(m_rows))
        if (id == 0 && row.url == url && row.added()) id = row.id;
    const int on = slotOf(url);
    if (id != 0 && find(id)->half != 0 && on != 0) {
        // both languages of a file answer to the one row it was found in
        std::array<qint64, 2> ids = m_on;
        if (slot != 0 && (on & slot) == 0) ids[slot - 1] = find(ids[2 - slot])->half;
        else
            for (const int line : {1, 2})
                if ((on & line) != 0 && (slot == 0 || slot == line)) ids[line - 1] = 0;
        apply(ids);
        if (any()) setVisible(true);
        return id;
    }
    if (id == 0) {
        Subtitle row;
        row.origin = release.isEmpty() ? Subtitle::File : Subtitle::Found;
        row.title = title;
        row.lang = TrackLanguage::of(lang);
        row.release = release;
        row.url = url;
        row.styled = isStyledFile(url);
        add(row);
        id = m_rows.last().id;
    }
    pick(id, slot);
    if (find(id)->half != 0) settle(id);
    return id;
}

void Subtitles::setShow(const QString &key) {
    m_showKey = key;
    m_saved = TrackPrefs::parse(Choices::instance().of(key, Choice::Tracks).toString());
}

void Subtitles::setHints(const SubDl::Hints &hints, bool fetches) {
    m_hints = hints;
    m_fetches = fetches;
}

void Subtitles::closeFile() {
    ++m_file;
    m_cancel.cancel();
    m_cancel = CancelToken{};
    m_loaded = m_linked = m_looking = false;
    m_lookedFor.clear();
    m_kept.clear();
    m_pickedRow = m_before = {};
    m_audioLanguage.clear();
    m_time = 0;
    m_stepped = -1;
    setSearch({});
    m_lookup.close();
    beginResetModel();
    m_rows.clear();
    endResetModel();
    emit countChanged();
    show({});
    const bool visible = m_saved.subtitlesVisible;
    if (std::exchange(m_visible, visible) != visible) emit visibleChanged();
}

void Subtitles::fileLoaded(const QList<Track> &site, const QString &video, const QMap<QString, QString> &headers) {
    m_loaded = true;
    m_video = video;
    m_headers = headers;
    for (const Track &track : site) {
        if (std::any_of(m_rows.cbegin(), m_rows.cend(), [&](const Subtitle &row) { return !row.url.isEmpty() && row.url == track.url; })) continue;
        Subtitle row;
        row.origin = Subtitle::Site;
        row.title = track.title.trimmed();
        row.lang = TrackLanguage::of(track.lang, track.title);
        row.url = track.url;
        row.styled = isStyledFile(track.url);
        add(row);
    }
    loadKept();
    choose();
}

void Subtitles::setVideoTracks(const QList<Subtitle> &tracks) {
    bool changed = false;
    for (int i = count() - 1; i >= 0; --i) {
        const Subtitle &row = m_rows[i];
        const qint64 from = row.id > 0 ? row.id : row.origin == Subtitle::InVideo ? row.track : 0;
        if (from == 0 || std::any_of(tracks.cbegin(), tracks.cend(), [&](const Subtitle &track) { return track.id == from; })) continue;
        beginRemoveRows({}, i, i);
        m_rows.removeAt(i);
        endRemoveRows();
        changed = true;
    }
    int at = 0;
    for (Subtitle track : tracks) {
        track.picture = isPicture(track.codec);
        track.styled = isStyled(track.codec);
        if (Subtitle *row = find(track.id)) {
            if (row->title != track.title || row->codec != track.codec) {
                row->title = track.title;
                row->codec = track.codec;
                row->picture = track.picture;
                row->styled = track.styled;
                changed = true;
            }
            at = indexOf(track.id) + 1;
            continue;
        }
        add(track, at++);
        changed = true;
    }
    if (!changed) return;
    emit countChanged();
    choose();
}

void Subtitles::setAudioLanguage(const QString &lang) {
    const QString code = TrackLanguage::of(lang);
    if (m_audioLanguage == code) return;
    m_audioLanguage = code;
    choose();
}

void Subtitles::mpvHas(const QUrl &file, qint64 track, const QString &codec) {
    bool changed = false;
    for (Subtitle &row : m_rows)
        if (row.url == file && row.track != track) {
            row.track = track;
            row.codec = codec;
            if (row.state == Subtitle::ByMpv) {
                row.picture = isPicture(codec);
                row.styled = isStyled(codec);
            }
            changed = true;
        }
    if (!changed) return;
    arrange();
    tellNeeds();
}

void Subtitles::mpvRefused(const QUrl &file) {
    for (Subtitle &row : m_rows) {
        if (row.url != file) continue;
        row.styled = false;
        if (row.state != Subtitle::ByMpv) { arrange(); tellNeeds(); continue; }
        take(row.id, false, {});
        return;
    }
}

void Subtitles::mpvReads(qint64 track, const QList<Cue> &cues) {
    for (Subtitle &row : m_rows)
        if (row.track == track && row.state != Subtitle::Read && slotOf(row.id) != 0) {
            row.cues = cues;
            arrange();
            return;
        }
}

bool Subtitles::extractable(const Subtitle &row) const {
    return row.origin == Subtitle::InVideo && !m_video.isEmpty() && row.stream >= 0 && isText(row.codec);
}

void Subtitles::read(qint64 id) {
    Subtitle *row = find(id);
    if (!row || row->state != Subtitle::Unread || row->picture) return;
    const auto deliver = [this, file = m_file](qint64 of, bool fetched, const CueSheet &sheet) {
        QMetaObject::invokeMethod(this, [this, file, of, fetched, sheet] { if (file == m_file) take(of, fetched, sheet); }, Qt::QueuedConnection);
    };
    if (row->origin == Subtitle::InVideo) {
        // a stream's is read out by mpv while it plays
        if (!extractable(*row)) return;
        QList<Subtitle> all;
        for (Subtitle &one : m_rows)
            if (one.state == Subtitle::Unread && extractable(one)) {
                one.state = Subtitle::Reading;
                all << one;
            }
        m_runs.add(QtConcurrent::run([deliver, video = m_video, all, cancel = m_cancel] {
            const QHash<qint64, CueSheet> sheets = tracksOf(video, all, cancel);
            for (const Subtitle &one : all) deliver(one.id, true, sheets.value(one.id));
        }));
        return;
    }
    row->state = Subtitle::Reading;
    m_runs.add(QtConcurrent::run([deliver, id, url = row->url, lang = row->lang, headers = m_headers, cancel = m_cancel] {
        QByteArray bytes;
        try {
            if (url.isLocalFile()) {
                if (QFile file(url.toLocalFile()); file.open(QIODevice::ReadOnly)) bytes = file.readAll();
            } else {
                Client client(cancel);
                const auto response = client.getBytes(url.toString(QUrl::FullyEncoded), headers);
                if (response.code >= 200 && response.code < 300) bytes = response.bytes;
                else logWarn() << "Subtitles" << "HTTP" << response.code << url.toString();
            }
        } catch (const std::exception &e) {
            logWarn() << "Subtitles" << e.what();
        }
        if (!cancel.isCancelled()) deliver(id, !bytes.isEmpty(), bytes.isEmpty() ? CueSheet{} : Cues::parse(Cues::decode(bytes, lang)));
    }));
}

void Subtitles::take(qint64 id, bool fetched, const CueSheet &sheet) {
    const int at = indexOf(id);
    if (at < 0) return;
    Subtitle &row = m_rows[at];
    if (!fetched) {
        const QString name = nameOf(id);
        const bool shown = slotOf(id) != 0;
        row.state = Subtitle::Failed;
        logWarn() << "Subtitles" << "could not load" << name;
        for (qint64 &picked : m_pickedRow) if (picked == id) picked = 0;
        // a damaged copy in the cache would be taken again
        if (row.origin == Subtitle::Found) QFile::remove(row.url.toLocalFile());
        if (shown) emit said(tr("Could not load %1").arg(name));
        choose();
        return;
    }
    if (sheet.cues.isEmpty()) {
        row.state = Subtitle::ByMpv;
        arrange();
        tellNeeds();
        return;
    }
    row.state = Subtitle::Read;
    row.styled = sheet.styled;
    row.cues = sheet.cues;
    if (!sheet.signs.isEmpty()) {
        const QString file = Settings::tempDir() + QStringLiteral("/subtitles/signs-")
            + QString::fromLatin1(QCryptographicHash::hash(sheet.signs, QCryptographicHash::Md5).toHex()) + QStringLiteral(".ass");
        QDir().mkpath(QFileInfo(file).absolutePath());
        if (QSaveFile out(file); out.open(QIODevice::WriteOnly) && out.write(sheet.signs) == sheet.signs.size() && out.commit()) row.signs = file;
    }
    const auto half = [&row](const QString &told, const QString &other) {
        const QString lang = TrackLanguage::truer(TrackLanguage::same(row.lang, other) ? QString() : row.lang, told);
        return lang.isEmpty() ? QStringLiteral("en") : lang;
    };
    if (!sheet.other.isEmpty()) {
        Subtitle second = row;
        second.id = m_nextId--;
        second.cues = sheet.other;
        second.signs.clear();
        second.lang = half(sheet.otherLang, sheet.lang);
        second.half = id;
        second.styled = false;
        row.lang = half(sheet.lang, sheet.otherLang);
        row.half = second.id;
        row.styled = false;
        for (const Kept &kept : std::as_const(m_kept))
            for (Subtitle *one : {&row, &second})
                if (one->url == addressOf(kept.path) && TrackLanguage::same(one->lang, kept.lang)) one->delay = kept.delay;
        add(second, at + 1);
    } else if (row.origin != Subtitle::InVideo || row.lang.isEmpty() || row.lang == QLatin1String("zh")) {
        const QString lang = TrackLanguage::truer(row.lang, sheet.lang);
        // so the next episode does not look for its release under the wrong language
        if (lang != row.lang && m_saved.releases.value(row.lang) == row.release) m_saved.releases.remove(row.lang);
        row.lang = lang;
    }
    if (const int slot = slotOf(id); slot != 0 && m_pickedRow[slot - 1] == id) settle(id);
    else choose();
}

const Subtitle *Subtitles::reference(qint64 but) {
    Subtitle *best = nullptr;
    for (Subtitle &row : m_rows) {
        const bool readable = row.state == Subtitle::Read || row.state == Subtitle::Reading
                              || (row.state == Subtitle::Unread && (row.origin != Subtitle::InVideo || extractable(row)));
        if (row.id == but || row.added() || partial(row) || row.picture || !readable) continue;
        if (!best || (row.state == Subtitle::Read) > (best->state == Subtitle::Read)) best = &row;
    }
    if (!best) return nullptr;
    if (best->state == Subtitle::Read) return best;
    read(best->id);
    return nullptr;
}

void Subtitles::lineUp() {
    Subtitle *first = find(m_on[0]), *second = find(m_on[1]);
    m_linked = false;
    const auto known = [](const Subtitle *row) { return row && row->state == Subtitle::Read; };
    const auto fitted = [](Subtitle &row, const Subtitle &to) {
        const CueFit fit = Cues::fit(row.cues, Cues::moved(to.cues, to.fit));
        if (!fit.good) return false;
        const bool same = std::abs(fit.shift) < 0.15 && fit.rate == 1;
        if (!same && std::abs(fit.shift - row.fit.shift) > 0.05)
            logInfo() << "Subtitles" << QString::asprintf("moved by %.2f s, speed %.4f, %.0f%% of the lines meet", fit.shift, fit.rate, fit.share * 100);
        row.fit = same ? CueFit{0, 1, fit.share, true} : fit;
        return true;
    };
    for (Subtitle *row : {first, second}) {
        if (!known(row) || !row->added() || row->measured) continue;
        const Subtitle *other = row == first ? second : first;
        if (const Subtitle *to = known(other) && !other->added() ? other : reference(row->id)) {
            (void)fitted(*row, *to);
            row->measured = true;
        }
    }
    if (!known(first) || !known(second)) return;
    m_linked = first->added() && !second->added() ? first->fit.good : fitted(*second, *first);
    if (m_linked && !second->delayed) second->delay = first->delay;
    else if (m_linked && !first->delayed) first->delay = second->delay;
}

bool Subtitles::drawnByMpv(const Subtitle &row) const {
    if (row.picture) return true;
    if (!row.styled) return false;
    return row.state == Subtitle::ByMpv || (!two() && !Settings::instance().subOverrideStyled() && row.fit.rate == 1);
}

void Subtitles::arrange() {
    const Subtitle *rows[] = {at(0), at(1)};
    for (int i = 0; i < 2; ++i) {
        m_lines[i] = rows[i] ? Cues::moved(rows[i]->cues, rows[i]->fit) : QList<Cue>();
        if (rows[i] && rows[i]->delay != 0)
            for (Cue &cue : m_lines[i]) {
                cue.start += rows[i]->delay;
                cue.end += rows[i]->delay;
            }
    }
    // what was set apart by hand stays apart
    if (m_linked && rows[0]->delay == rows[1]->delay) m_lines[1] = Cues::together(m_lines[1], m_lines[0]);
    m_list.setLines(m_lines[0], m_lines[1]);
    tellNone();
    m_from = m_until = 0;
    setTime(m_time);
}

void Subtitles::setTime(double seconds) {
    m_time = seconds;
    m_list.setTime(seconds);
    if (m_lookup.isOpen() && !m_lookup.inList() && std::abs(seconds - m_lookedUpAt) > 1) m_lookup.close();
    if (seconds >= m_from && seconds < m_until) return;
    m_from = -kFar;
    m_until = kFar;
    std::array<QList<Cue>, 2> now;
    for (int i = 0; i < 2; ++i) {
        const Subtitle *row = at(i);
        for (const Cue &cue : std::as_const(m_lines[i])) {
            for (const double edge : {cue.start, cue.end})
                (edge <= seconds ? m_from : m_until) = edge <= seconds ? qMax(m_from, edge) : qMin(m_until, edge);
            if (cue.start > seconds) break;
        }
        if (row && !drawnByMpv(*row)) now[i] = Cues::at(m_lines[i], seconds);
    }
    if (now == m_now) return;
    m_now = now;
    emit nowChanged();
}

void Subtitles::tellNone() {
    const Subtitle *row = at(0) ? at(0) : at(1);
    m_list.setNone(!row ? tr("No subtitle is on")
                   : row->picture ? tr("This subtitle is made of pictures, so its lines cannot be listed")
                   : row->state == Subtitle::Reading ? tr("Reading the lines…")
                                                     : tr("The lines of this subtitle cannot be listed"));
}

void Subtitles::stepLine(int offset) {
    const QList<Cue> &lines = m_lines[0].isEmpty() ? m_lines[1] : m_lines[0];
    if (lines.isEmpty()) {
        emit said(tr("No subtitle lines"));
        return;
    }
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const double from = m_stepped >= 0 && now - m_steppedAtMs < quickStepMs ? m_stepped : m_time;
    const auto after = std::upper_bound(lines.cbegin(), lines.cend(), from + 0.1, [](double time, const Cue &cue) { return time < cue.start; });
    const qsizetype at = (after - lines.cbegin()) - 1;
    const qsizetype to = qBound<qsizetype>(0, at < 0 ? 0 : at + offset, lines.size() - 1);
    if (offset > 0 ? at == lines.size() - 1 : at < 0) return;
    m_stepped = qMax(0.0, lines[to].start);
    m_steppedAtMs = now;
    emit seekWanted(m_stepped);
}

QList<Subtitles::Need> Subtitles::needs() const {
    QList<Need> list;
    for (int i = 0; i < 2; ++i) {
        const Subtitle *row = at(i);
        if (!row) continue;
        const bool drawn = drawnByMpv(*row);
        const bool readOut = row->state != Subtitle::Read && (row->track > 0 || row->state == Subtitle::ByMpv);
        if (drawn || readOut)
            list << Need{row->track, row->track > 0 ? QUrl() : row->url, drawn && m_visible, false, row->delay + row->fit.shift};
    }
    // mpv has room for one of them
    for (int i = 0; i < 2; ++i)
        if (const Subtitle *row = at(i); row && !row->signs.isEmpty() && !drawnByMpv(*row)) {
            list << Need{0, QUrl::fromLocalFile(stretched(row->signs, row->fit.rate)), m_visible, true, row->delay + row->fit.shift};
            break;
        }
    return list;
}

void Subtitles::tellNeeds() {
    const QList<Need> list = needs();
    if (list == m_neededBefore) return;
    m_neededBefore = list;
    emit needsChanged();
}

QString Subtitles::languageOf(const QString &text, int slot) const {
    const Subtitle *row = at(qBound(0, slot, 1));
    return row && !row->lang.isEmpty() ? row->lang : Cues::scriptLanguage({{0, 1, text}});
}

QVariantMap Subtitles::wordAt(const QString &text, int at, int slot) const {
    const auto [from, length] = Dictionary::wordAt(text, at, languageOf(text, slot));
    return {{"from", from}, {"length", length}};
}

void Subtitles::lookUp(const QString &text, int at, int slot) {
    QStringList other;
    for (const Cue &cue : std::as_const(m_now[size_t(1 - qBound(0, slot, 1))])) other << cue.text;
    const QString said = other.join(QLatin1Char('\n'));
    m_lookedUpAt = m_time;
    m_lookup.show({text, languageOf(text, slot), at, slot, said, two() ? languageOf(said, 1 - slot) : QString(), false});
}

void Subtitles::lookUpInList(const QString &text, int at, int slot, const QString &other) {
    m_lookup.show({text, languageOf(text, slot), at, slot, other, two() ? languageOf(other, 1 - slot) : QString(), true});
}

QList<Subtitles::Kept> Subtitles::readKept(const QString &stored) {
    QList<Kept> all;
    for (const QString &entry : stored.split(QChar(0x1e), Qt::SkipEmptyParts))
        if (const QStringList field = entry.split(QChar(0x1f)); field.size() == 9)
            all << Kept{field[0].toInt(), field[1], field[2], field[3], field[4], field[5].toDouble(),
                        {field[6].toDouble(), qMax(0.5, field[7].toDouble()), 0, field[8] == QLatin1String("1")}};
    return all;
}

void Subtitles::loadKept() {
    m_kept.clear();
    if (m_episodeKey.isEmpty()) return;
    const QString stored = Choices::instance().of(m_showKey, Choice::episodeSubtitles(m_episodeKey)).toString();
    for (const Kept &kept : readKept(stored)) {
        const QUrl url = addressOf(kept.path);
        if (url.isLocalFile() && QFileInfo(url.toLocalFile()).size() <= 0) continue;
        m_kept << kept;
        if (std::any_of(m_rows.cbegin(), m_rows.cend(), [&](const Subtitle &row) { return row.added() && row.url == url; })) continue;
        Subtitle row;
        row.origin = kept.release.isEmpty() ? Subtitle::File : Subtitle::Found;
        row.title = kept.title;
        row.lang = kept.lang;
        row.release = kept.release;
        row.url = url;
        row.delay = kept.delay;
        row.delayed = true;
        row.fit = kept.fit;
        add(row);
    }
}

void Subtitles::saveKept() {
    if (m_episodeKey.isEmpty()) return;
    m_kept.clear();
    QStringList entries;
    for (int i = 0; i < 2; ++i) {
        const Subtitle *row = at(i);
        if (!row || !row->added()) continue;
        m_kept << Kept{i + 1, pathOf(row->url), row->title, row->lang, row->release, row->delay, row->fit};
        entries << QStringList{QString::number(i + 1), pathOf(row->url), row->title, row->lang, row->release, QString::number(row->delay),
                               QString::number(row->fit.shift), QString::number(row->fit.rate, 'f', 6), row->fit.good ? QStringLiteral("1") : QString()}
                       .join(QChar(0x1f));
    }
    Choices::instance().set(m_showKey, Choice::episodeSubtitles(m_episodeKey), entries.join(QChar(0x1e)));
}

void Subtitles::setSearch(const QString &text) {
    if (m_search == text) return;
    m_search = text;
    emit searchChanged();
}

void Subtitles::lookForMissing() {
    if (!m_loaded || m_looking || !m_fetches) return;
    const Settings &settings = Settings::instance();
    const QList<Wish> lines = wishes();
    for (const Wish &wish : lines) {
        // one language alone is only looked for where the show took it from elsewhere before
        if (wish.lang.isEmpty() || m_lookedFor.contains(wish.lang) || (lines.size() == 1 && !wish.pick.found)) continue;
        const int row = match(wish, 0);
        if (row >= 0 && !partial(m_rows[row]) && (!wish.pick.found || m_rows[row].origin == Subtitle::Found)) continue;
        FindRequest request{m_hints, wish.lang, m_saved.releases.value(wish.lang), settings.subdlApiKey(), settings.jimakuApiKey(), {}};
        if (!request.possible()) continue;
        // without a subtitle of the video's nothing tells whether another fits
        const Subtitle *to = reference(0);
        if (!to) return;
        request.reference = to->cues;
        // a reload or another server of the same episode need not ask again
        if (const qint64 at = m_missedAt.value(m_episodeKey + QChar(0x1f) + wish.lang); QDateTime::currentMSecsSinceEpoch() - at < 30 * 60 * 1000) {
            m_lookedFor << wish.lang;
            setSearch(tr("No %1 subtitle found that fits").arg(TrackLanguage::displayName(wish.lang)));
            continue;
        }
        m_lookedFor << wish.lang;
        m_looking = true;
        setSearch(tr("Looking for %1 subtitles…").arg(TrackLanguage::displayName(wish.lang)));
        m_runs.add(QtConcurrent::run([this, request, file = m_file, cancel = m_cancel] {
            Client client(cancel);
            FoundSubtitle found;
            try {
                found = findSubtitle(client, request);
            } catch (const std::exception &e) {
                logWarn() << "Subtitles" << "the search for" << request.language << "failed:" << e.what();
                found.problem = tr("Could not search for subtitles.");
            }
            QMetaObject::invokeMethod(this, [this, file, found, lang = request.language] { if (file == m_file) takeFound(found, lang); }, Qt::QueuedConnection);
        }));
        return;
    }
}

void Subtitles::takeFound(const FoundSubtitle &found, const QString &lang) {
    m_looking = false;
    if (found.path.isEmpty()) {
        if (found.problem.isEmpty()) m_missedAt.insert(m_episodeKey + QChar(0x1f) + lang, QDateTime::currentMSecsSinceEpoch());
        setSearch(found.problem.isEmpty() ? tr("No %1 subtitle found that fits").arg(TrackLanguage::displayName(lang)) : found.problem);
        lookForMissing();
        return;
    }
    setSearch({});
    const QUrl url = QUrl::fromLocalFile(found.path);
    // the one kept from the last time can be the best there is again
    if (std::none_of(m_rows.cbegin(), m_rows.cend(), [&](const Subtitle &row) { return row.added() && row.url == url; })) {
        Subtitle row;
        row.origin = Subtitle::Found;
        row.title = found.title;
        row.lang = found.lang;
        row.release = found.release;
        row.url = url;
        row.fit = found.fit;
        add(row);
    }
    choose();
    if (slotOf(url) == 0) return;
    m_saved.releases[lang] = found.release;
    saveKept();
    emit prefsChanged();
}
