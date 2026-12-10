#include "media/player/skiptimes.h"
#include "media/player/mpvplayer.h"
#include "providers/showdata.h"
#include "app/async.h"
#include "app/settings.h"
#include "app/logger.h"
#include "app/exception.h"
#include "net/client.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QMetaObject>
#include <QRegularExpression>
#include <QThread>
#include <cmath>

QString SkipTimes::cleanTitle(QString t) {
    static const QRegularExpression tag(QStringLiteral("\\((?:dub|sub|subbed|dubbed)\\)"),
                                        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression bracketed(QStringLiteral("\\[[^\\]]*\\]"));
    static const QRegularExpression word(QStringLiteral("\\b(?:subbed|dubbed)\\b"),
                                         QRegularExpression::CaseInsensitiveOption);
    t.remove(tag);
    t.remove(bracketed);
    t.remove(word);
    return t.simplified();
}

bool SkipTimes::namesMatch(const QStringList &names, const QString &folder) {
    const auto bare = [](const QString &text) {
        QString out;
        for (const QChar c : text)
            if (c.isLetterOrNumber()) out += c.toCaseFolded();
        return out;
    };
    const QString wanted = bare(folder);
    for (const QString &name : names) {
        const QString have = bare(name);
        if (!have.isEmpty() && have == wanted) return true;
        if (qMin(have.size(), wanted.size()) < 3) continue;
        // a title merely containing a short folder name ("clips") is no match
        if (have.startsWith(wanted) || wanted.contains(have)) return true;
    }
    return false;
}

SkipTimes::SkipTimes(QObject *parent) : QObject(parent) {}

SkipTimes::~SkipTimes() {
    m_searchCancel.cancel();
    m_skipCancel.cancel();
    m_runs.waitAll("SkipTimes query");
}

bool SkipTimes::aniskipEnabled() const {
    return Settings::instance().get(Config::AniSkip);
}

int SkipTimes::currentMalId() const {
    return (m_selectedShowIndex >= 0 && m_selectedShowIndex < m_candidates.size())
        ? m_candidates[m_selectedShowIndex].malId : 0;
}

void SkipTimes::onCurrentItemChanged(PlaylistItem *item) {
    ensureConnections();

    QString newTitle, newLink, newItemLink;
    int newEpisode = -1, newPlaylistEps = 0;
    if (item && !item->isList()) {
        auto parent = item->parent();
        newTitle   = parent ? parent->name : QString();
        newLink    = parent ? parent->link : QString();
        newItemLink = item->link;
        newPlaylistEps = parent ? parent->episodeCount() : 0;
        newEpisode = item->number > 0 ? static_cast<int>(std::lround(item->number)) : -1;
    }
    m_listed = !item || listed(*item);

    if (newLink == m_showLink && newEpisode == m_episode && newItemLink == m_itemLink)
        return;
    m_itemLink = newItemLink;

    m_skipCancel.cancel();

    const bool sameShow = !newLink.isEmpty() && newLink == m_showLink && !m_candidates.isEmpty();
    if (sameShow) {
        m_episode          = newEpisode;
        m_playlistEpisodes = newPlaylistEps;
        m_duration         = MpvPlayer::instance() ? MpvPlayer::instance()->duration() : 0;
        m_selectedEpisodeIndex  = aniskipEpisode();
        rebuildEpisodeCount();
        emit selectedEpisodeIndexChanged();
        loadProfile(m_showLink);
        applyReset();
        queryAniSkip();
        return;
    }

    m_searchCancel.cancel();

    m_showTitle = newTitle;
    m_showLink  = newLink;
    m_ownName = item && (item->type == PlaylistItem::Pasted || (item->parent() && item->parent()->isLocalDir()));
    m_episode   = newEpisode;
    m_playlistEpisodes = newPlaylistEps;
    m_duration  = 0;

    m_episodeOffset = Settings::instance().choice(m_showLink, Choice::SkipOffset).toInt();
    m_selectedEpisodeIndex = aniskipEpisode();
    rebuildEpisodeCount();
    emit selectedEpisodeIndexChanged();

    if (!m_showLink.isEmpty() && !m_malIdCache.contains(m_showLink)) {
        int saved = Settings::instance().choice(m_showLink, Choice::SkipShow).toInt();
        if (saved > 0) m_malIdCache.insert(m_showLink, saved);
    }

    if (!m_showLink.isEmpty()) {
        loadProfile(m_showLink);
        applyReset();
    } else {
        if (auto *mpv = MpvPlayer::instance()) {
            m_applying = true;
            mpv->setSkipOP(false);
            mpv->setSkipED(false);
            m_applying = false;
        }
        applyReset();
    }

    const QString saved = Settings::instance().choice(m_showLink, Choice::SkipSearch).toString();
    const QString q = saved.isEmpty() ? cleanTitle(newTitle) : saved;
    if (q != m_searchQuery) { m_searchQuery = q; emit searchQueryChanged(); }

    clearCandidates();

    if (!m_showTitle.isEmpty() && aniskipEnabled())
        runSearch();
    else
        setStatus(QString(), false);
    onDurationChanged();
}

void SkipTimes::ensureConnections() {
    if (m_connected) return;
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;

    connect(mpv, &MpvPlayer::durationChanged, this, &SkipTimes::onDurationChanged);

    auto save = [this]() {
        if (m_applying) return;
        if (!m_showLink.isEmpty()) saveProfile();
        saveFallback();
    };
    connect(mpv, &MpvPlayer::skipOPChanged,       this, save);
    connect(mpv, &MpvPlayer::skipEDChanged,       this, save);
    connect(mpv, &MpvPlayer::skipOPStartChanged,  this, save);
    connect(mpv, &MpvPlayer::skipOPLengthChanged, this, save);
    connect(mpv, &MpvPlayer::skipEDLengthChanged, this, save);

    connect(&Settings::instance(), &Settings::aniskipEnabledChanged,
            this, &SkipTimes::onAniskipToggled);
    m_connected = true;
    m_applying = true;
    loadFallback();
    m_applying = false;
}

void SkipTimes::onDurationChanged() {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    int duration = static_cast<int>(mpv->duration());
    if (duration <= 0 || duration == m_duration) return;
    m_duration = duration;
    if (currentMalId() > 0 && aniskipEnabled())
        queryAniSkip();
}

void SkipTimes::onAniskipToggled() {
    if (aniskipEnabled()) {
        if (!m_showTitle.isEmpty()) runSearch();
    } else {
        m_searchCancel.cancel();
        m_skipCancel.cancel();
        applyReset();
        clearCandidates();
        setStatus(QString(), false);
    }
}

QList<SkipTimes::Candidate> SkipTimes::searchCandidates(Client &client, const QString &title) {
    QList<Candidate> out;
    if (title.isEmpty()) return out;
    QJsonObject vars{ {"s", title} };
    QJsonObject body{
        {"query", "query($s:String){Page(perPage:12){media(search:$s,type:ANIME,sort:SEARCH_MATCH){id idMal title{romaji english native} synonyms episodes bannerImage coverImage{extraLarge}}}}"},
        {"variables", vars}
    };
    QByteArray payload = QJsonDocument(body).toJson(QJsonDocument::Compact);
    auto resp = client.post("https://graphql.anilist.co", payload,
                            {{"Content-Type", "application/json"}, {"Accept", "application/json"}});
    if (client.isCancelled()) return {};
    const QJsonObject json = resp.toJsonObject();
    if (resp.code != 200 || json.isEmpty() || !json.value("errors").toArray().isEmpty()) {
        const QString message = json.value("errors").toArray().isEmpty() ? resp.error
            : json.value("errors").toArray().first().toObject().value("message").toString();
        throw AppException(tr("AniList error (HTTP %1): %2").arg(resp.code).arg(message), "AniList");
    }
    const auto media = json.value("data").toObject()
                           .value("Page").toObject().value("media").toArray();
    for (const auto &v : media) {
        const auto m = v.toObject();
        const int mal = m.value("idMal").toInt(0);
        if (mal <= 0) continue;
        const auto t = m.value("title").toObject();
        QStringList names;
        for (const char *key : {"romaji", "english", "native"})
            if (const QString name = t.value(QLatin1String(key)).toString(); !name.isEmpty()) names << name;
        QStringList others;
        for (const QJsonValue &name : m.value("synonyms").toArray()) others << name.toString();
        out.append({ mal, names.value(0, QStringLiteral("MAL %1").arg(mal)), m.value("episodes").toInt(0), names, m.value("id").toInt(), others,
                     m.value("bannerImage").toString(), m.value("coverImage").toObject().value("extraLarge").toString() });
    }
    return out;
}

QString SkipTimes::widePicture(Client &client, const QString &title) {
    const QString wanted = cleanTitle(title);
    QString close;
    for (const Candidate &show : searchCandidates(client, wanted)) {
        const QStringList names = show.names + show.otherNames;
        if (show.banner.isEmpty() || !namesMatch(names, wanted)) continue;
        if (names.contains(wanted, Qt::CaseInsensitive)) return show.banner;
        if (close.isEmpty()) close = show.banner;
    }
    return close;
}

QString SkipTimes::poster(Client &client, const QString &title) {
    const QString wanted = cleanTitle(title);
    for (const Candidate &show : searchCandidates(client, wanted))
        if (!show.cover.isEmpty() && (show.names + show.otherNames).contains(wanted, Qt::CaseInsensitive)) return show.cover;
    return {};
}

void SkipTimes::runSearch() {
    if (m_searchQuery.isEmpty()) { setStatus(tr("No title to search"), false); return; }
    setStatus(tr("Searching AniList…"), true);
    m_searchCancel.cancel();
    m_searchCancel = CancelToken{};

    const QString query = m_searchQuery, showLink = m_showLink;
    const int preferMal = m_malIdCache.value(showLink, 0);

    m_runs.add(QtConcurrent::run([this, query, preferMal, cancel = m_searchCancel]() {
        Client client = Client(cancel, false).withSession(QStringLiteral("anilist"));
        try {
            auto list = searchCandidates(client, cleanTitle(query));
            if (cancel.isCancelled()) return;
            QMetaObject::invokeMethod(this, [this, list, preferMal, cancel]() {
                if (!cancel.isCancelled()) setCandidates(list, preferMal);
            }, Qt::QueuedConnection);
        } catch (const std::exception &error) {
            if (cancel.isCancelled()) return;
            logWarn() << "Player" << QStringLiteral("AniList:") << error.what();
            QMetaObject::invokeMethod(this, [this, cancel]() {
                if (cancel.isCancelled()) return;
                clearCandidates();
                applyReset();
                setStatus(tr("AniList unavailable. Try again."), false);
            }, Qt::QueuedConnection);
        }
    }));
}

void SkipTimes::rematch() {
    runSearch();
}

void SkipTimes::setCandidates(const QList<Candidate> &list, int preferMalId) {
    m_candidates = list;
    m_showTitles.clear();
    for (const auto &c : list) m_showTitles << c.title;

    int sel = -1;
    for (int i = 0; i < list.size() && preferMalId > 0; ++i)
        if (list[i].malId == preferMalId) { sel = i; break; }
    if (sel < 0 && !list.isEmpty() && (!m_ownName || namesMatch(list.first().names, m_searchQuery))) sel = 0;
    m_selectedShowIndex = sel;

    emit candidatesChanged();
    emit selectedShowIndexChanged();
    rebuildEpisodeCount();

    if (list.isEmpty()) {
        setStatus(tr("No AniList match for \u201c%1\u201d").arg(m_searchQuery), false);
        applyReset();
        return;
    }
    queryAniSkip();
}

void SkipTimes::setSearchQuery(const QString &q) {
    if (q == m_searchQuery) return;
    m_searchQuery = q;
    emit searchQueryChanged();
    Settings::instance().setChoice(m_showLink, Choice::SkipSearch, q);
    if (aniskipEnabled()) runSearch();
}

void SkipTimes::setSelectedShowIndex(int i) {
    if (i == m_selectedShowIndex || i < 0 || i >= m_candidates.size()) return;
    m_selectedShowIndex = i;
    emit selectedShowIndexChanged();
    if (!m_showLink.isEmpty()) {
        m_malIdCache.insert(m_showLink, m_candidates[i].malId);
        Settings::instance().setChoice(m_showLink, Choice::SkipShow, m_candidates[i].malId);
    }
    if (m_episodeOffset != 0) {
        m_episodeOffset = 0;
        Settings::instance().setChoice(m_showLink, Choice::SkipOffset, {});
        m_selectedEpisodeIndex = aniskipEpisode();
        emit selectedEpisodeIndexChanged();
    }
    rebuildEpisodeCount();
    queryAniSkip();
}

void SkipTimes::setSelectedEpisodeIndex(int e) {
    if (m_candidates.isEmpty() || e == m_selectedEpisodeIndex || e <= 0 || e > m_episodeCount) return;
    m_selectedEpisodeIndex = e;
    emit selectedEpisodeIndexChanged();
    // an extra matched by hand says nothing about the show's own numbering
    if (std::exchange(m_listed, true)) {
        m_episodeOffset = e - (m_episode > 0 ? m_episode : 1);
        Settings::instance().setChoice(m_showLink, Choice::SkipOffset, m_episodeOffset);
    }
    queryAniSkip();
}

bool SkipTimes::listed(const PlaylistItem &item) {
    return !item.extra && !item.preview && (item.number < 0 || item.number == std::floor(item.number));
}

int SkipTimes::aniskipEpisode() const {
    return qMax(1, (m_episode > 0 ? m_episode : 1) + m_episodeOffset);
}

void SkipTimes::rebuildEpisodeCount() {
    int n = 0;
    if (m_candidates.isEmpty()) {
        if (m_episodeCount != 0) { m_episodeCount = 0; emit episodeCountChanged(); }
        return;
    }
    if (m_selectedShowIndex >= 0 && m_selectedShowIndex < m_candidates.size())
        n = m_candidates[m_selectedShowIndex].episodes;
    if (n <= 0) n = m_playlistEpisodes;
    n = qMax(n, m_selectedEpisodeIndex);
    if (n <= 0) n = 1;
    if (n != m_episodeCount) { m_episodeCount = n; emit episodeCountChanged(); }
}

void SkipTimes::clearCandidates() {
    if (m_candidates.isEmpty() && m_showTitles.isEmpty() && m_selectedShowIndex == -1) return;
    m_candidates.clear();
    m_showTitles.clear();
    m_selectedShowIndex = -1;
    emit candidatesChanged();
    emit selectedShowIndexChanged();
    rebuildEpisodeCount();
}

SkipTimes::AniSkipTimes SkipTimes::parseAniSkip(const QJsonObject &reply, int duration) {
    AniSkipTimes out;
    out.found = reply.value("found").toBool();
    if (!out.found) return out;
    for (const auto &v : reply.value("results").toArray()) {
        const auto r = v.toObject();
        const auto interval = r.value("interval").toObject();
        const double start = interval.value("startTime").toDouble(-1);
        const double end = interval.value("endTime").toDouble(-1);
        // the duration is cut to whole seconds
        if (!std::isfinite(start) || !std::isfinite(end) || start < 0 || end <= start || end > duration + 1) continue;
        const int st = static_cast<int>(std::lround(start));
        const int et = static_cast<int>(std::lround(end));
        const QString type = r.value("skipType").toString();
        if (type == "op")      { out.opStart = st; out.opEnd = et; }
        else if (type == "ed") { out.edStart = st; out.edEnd = et; }
    }
    return out;
}

void SkipTimes::queryAniSkip() {
    const int malId = currentMalId();
    if (malId <= 0) { setStatus(tr("No show selected"), false); return; }
    if (!aniskipEnabled()) return;
    if (!m_listed) { setStatus(tr("No AniSkip data for extras and recaps"), false); return; }
    if (m_duration <= 0) { setStatus(tr("Waiting for video…"), true); return; }

    setStatus(tr("Checking AniSkip…"), true);
    m_skipCancel.cancel();
    m_skipCancel = CancelToken{};

    const int episode = m_selectedEpisodeIndex, duration = m_duration;
    m_runs.add(QtConcurrent::run([this, malId, episode, duration, cancel = m_skipCancel]() {
        Client client = Client(cancel, false).withSession(QStringLiteral("aniskip"));
        const QString url = QString("https://api.aniskip.com/v2/skip-times/%1/%2?types=op&types=ed&episodeLength=%3")
                                .arg(malId).arg(episode).arg(duration);
        const auto resp = client.get(url, {{"Accept", "application/json"}});
        if (cancel.isCancelled()) return;

        // 404 for an episode nobody has marked
        const QJsonObject answer = resp.code == 200 ? resp.toJsonObject() : QJsonObject();
        const bool answered = resp.code == 404 || !answer.isEmpty();
        const AniSkipTimes times = parseAniSkip(answer, duration);

        QMetaObject::invokeMethod(this, [this, answered, times, duration, episode, malId, cancel]() {
            if (cancel.isCancelled() || m_selectedEpisodeIndex != episode || currentMalId() != malId) return;
            applyTimes(times.opStart, times.opEnd, times.edStart, times.edEnd, duration);
            setSkipTimes(times.opStart, times.opEnd, times.edStart, times.edEnd);
            const QString show = m_selectedShowIndex >= 0 && m_selectedShowIndex < m_candidates.size()
                                     ? m_candidates[m_selectedShowIndex].title : m_searchQuery;
            logInfo() << "Player" << QStringLiteral("AniSkip \"%1\" · MAL %2 · ep %3 -> %4")
                .arg(show).arg(malId).arg(episode)
                .arg(!answered ? QStringLiteral("API unavailable")
                            : times.found ? QStringLiteral("OP[%1s-%2s] ED[%3s-%4s]").arg(times.opStart).arg(times.opEnd).arg(times.edStart).arg(times.edEnd)
                                    : QStringLiteral("no timestamps"));
            if (!answered) {
                setStatus(tr("AniSkip unavailable · MAL %1 · ep %2").arg(malId).arg(episode), false);
                return;
            }
            if (!times.found) {
                setStatus(tr("No AniSkip data · MAL %1 · ep %2").arg(malId).arg(episode), false);
                return;
            }
            QStringList parts;
            if (times.opStart >= 0 && times.opEnd > times.opStart) parts << tr("Opening");
            if (times.edStart > 0 && times.edEnd > times.edStart)  parts << tr("Ending");
            setStatus(parts.isEmpty()
                ? tr("No AniSkip data · MAL %1 · ep %2").arg(malId).arg(episode)
                : tr("%1 found · MAL %2 · ep %3").arg(parts.join(QStringLiteral(" & "))).arg(malId).arg(episode),
                false);
        }, Qt::QueuedConnection);
    }));
}

void SkipTimes::applyTimes(int opStart, int opEnd, int edStart, int edEnd, int duration) {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    m_applying = true;
    const bool hasOP = opStart >= 0 && opEnd > opStart;
    const bool hasED = edStart > 0 && edEnd > edStart && duration > edStart;
    mpv->setAniOPStart (hasOP ? opStart : 0);
    mpv->setAniOPLength(hasOP ? opEnd - opStart : 0);
    mpv->setAniEDLength(hasED ? duration - edStart : 0);   // the player takes an ending as its length from the end
    m_applying = false;
}

void SkipTimes::applyReset() {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    m_applying = true;
    mpv->setAniOPStart(0);
    mpv->setAniOPLength(0);
    mpv->setAniEDLength(0);
    m_applying = false;
    setSkipTimes(-1, -1, -1, -1);
}

QString SkipTimes::formatTime(int seconds) {
    if (seconds < 0) return {};
    if (seconds >= 3600)
        return QStringLiteral("%1:%2:%3").arg(seconds / 3600)
                                         .arg((seconds % 3600) / 60, 2, 10, QChar('0'))
                                         .arg(seconds % 60, 2, 10, QChar('0'));
    return QStringLiteral("%1:%2").arg(seconds / 60).arg(seconds % 60, 2, 10, QChar('0'));
}

void SkipTimes::setSkipTimes(int opStart, int opEnd, int edStart, int edEnd) {
    const bool hasOP = opStart >= 0 && opEnd > opStart;
    const bool hasED = edStart > 0 && edEnd > edStart;
    QString intro = hasOP ? QStringLiteral("%1 - %2").arg(formatTime(opStart), formatTime(opEnd)) : QString();
    QString outro = hasED ? QStringLiteral("%1 - %2").arg(formatTime(edStart), formatTime(edEnd)) : QString();
    if (intro == m_introRange && outro == m_outroRange) return;
    m_introRange = intro;
    m_outroRange = outro;
    emit skipTimesChanged();
}

void SkipTimes::setStatus(const QString &text, bool busy) {
    bool changed = false;
    if (m_status != text) { m_status = text; changed = true; }
    if (m_busy != busy)   { m_busy = busy;   changed = true; }
    if (changed) emit statusChanged();
}

void SkipTimes::loadProfile(const QString &showLink) {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    const QString val = Settings::instance().choice(showLink, Choice::Skips).toString();
    m_applying = true;
    if (const auto p = val.split(','); p.size() == 5) {
        mpv->setOPStart(p[0].toInt());
        mpv->setOPLength(p[1].toInt());
        mpv->setEDLength(p[2].toInt());
        mpv->setSkipOP(p[3].toInt() != 0);
        mpv->setSkipED(p[4].toInt() != 0);
    } else {
        loadFallback();
        mpv->setSkipOP(false);
        mpv->setSkipED(false);
    }
    mpv->setAniOPStart(0);
    mpv->setAniOPLength(0);
    mpv->setAniEDLength(0);
    m_applying = false;
}

void SkipTimes::saveProfile() {
    auto *mpv = MpvPlayer::instance();
    if (!mpv || m_showLink.isEmpty()) return;
    const QString val = QString("%1,%2,%3,%4,%5")
        .arg(mpv->skipOPStart()).arg(mpv->skipOPLength()).arg(mpv->skipEDLength())
        .arg(mpv->skipOP() ? 1 : 0).arg(mpv->skipED() ? 1 : 0);
    Settings::instance().setChoice(m_showLink, Choice::Skips, val);
}

void SkipTimes::loadFallback() {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    mpv->setOPStart(Settings::instance().get(Config::SkipOPStart));
    mpv->setOPLength(Settings::instance().get(Config::SkipOPLength));
    mpv->setEDLength(Settings::instance().get(Config::SkipEDLength));
}

void SkipTimes::saveFallback() {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    Settings::instance().set(Config::SkipOPStart,  static_cast<int>(mpv->skipOPStart()));
    Settings::instance().set(Config::SkipOPLength, static_cast<int>(mpv->skipOPLength()));
    Settings::instance().set(Config::SkipEDLength, static_cast<int>(mpv->skipEDLength()));
}
