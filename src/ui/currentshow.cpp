#include "ui/currentshow.h"
#include "app/hans.h"
#include "media/player/skiptimes.h"
#include "app/async.h"
#include "net/client.h"
#include "providers/showdata.h"
#include "providers/provider.h"
#include "app/mainwindow.h"
#include "app/logger.h"
#include "library/choices.h"
#include "app/settings.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QRegularExpression>
#include <algorithm>
#include <numeric>

CurrentShow::CurrentShow(QObject *parent) : QObject(parent) {
    connect(&m_watcher, &QFutureWatcher<void>::finished, this, &CurrentShow::onLoadFinished);
    connect(&m_watcher, &QFutureWatcher<void>::started,  this, &CurrentShow::isLoadingChanged);
    connect(&m_watcher, &QFutureWatcher<void>::finished, this, &CurrentShow::isLoadingChanged);
    connect(this, &CurrentShow::showChanged, this, &CurrentShow::wideCoverChanged);
    connect(&Settings::instance(), &Settings::showExtrasChanged, this, [this] {
        m_episodes.showExtras();
        updateContinueEpisode();
        emit lastWatchedIndexChanged();
    });
    // queued, to run once the new translations are installed
    connect(&Settings::instance(), &Settings::uiLanguageChanged, this, [this] {
        updateContinueEpisode();
        emit lastWatchedIndexChanged();
    }, Qt::QueuedConnection);
}

CurrentShow::~CurrentShow() {
    m_cancel.cancel();
    m_wideCancel.cancel();
    waitFor(m_watcher, "CurrentShow load");
    m_runs.waitAll("CurrentShow wide picture");
}

static QVariantList credits(const QList<Credit> &people) {
    QVariantList list;
    for (const Credit &person : people)
        list.append(QVariantMap{{"name", person.name}, {"role", person.role}, {"photo", person.photo}});
    return list;
}

QVariantList CurrentShow::cast() const { return credits(m_show.cast); }
QVariantList CurrentShow::crew() const { return credits(m_show.crew); }

QVariantList CurrentShow::facts() const {
    QVariantList list;
    for (const auto &[key, value] : m_show.facts) list.append(QVariantMap{{"key", key}, {"value", value}});
    return list;
}

QVariantList CurrentShow::counts() const {
    QVariantList list;
    for (const auto &[key, count] : m_show.counts) list.append(QVariantMap{{"key", key}, {"count", count}});
    return list;
}

QVariantList CurrentShow::related() const {
    QVariantList list;
    for (const RelatedShow &show : m_show.related)
        list.append(QVariantMap{{"title", show.title}, {"link", show.link}, {"cover", show.cover}, {"note", show.note}, {"alike", show.alike}});
    return list;
}

QVariantList CurrentShow::episodeChoices() const {
    QVariantList choices;
    if (const auto list = playlist())
        for (int row = 0; row < list->count(); ++row)
            choices.append(QVariantMap{{"label", m_episodes.episodeLabel(row)}, {"link", list->at(row)->link},
                                       {"tag", m_episodes.tagOf(row)}, {"titled", list->at(row)->titled}});
    return choices;
}

int CurrentShow::lastWatchedIndex() const {
    auto list = playlist();
    return list ? list->currentIndex() : -1;
}

int CurrentShow::episodeCount() const {
    auto list = playlist();
    return list ? list->episodeCount() : 0;
}

int CurrentShow::watchedCount() const {
    auto list = playlist();
    if (!list) return 0;
    const double watched = Settings::instance().watchedFraction();
    const int place = list->placeIndex();
    int count = 0;
    for (int i = 0; i < list->count(); ++i)
        if (!list->at(i)->preview && !list->at(i)->extra && list->isWatched(i, place, watched)) ++count;
    return count;
}

int CurrentShow::watchedRows() const {
    const auto list = playlist();
    const double watched = Settings::instance().watchedFraction();
    const int place = list ? list->placeIndex() : -1;
    int count = 0;
    for (int i = 0; list && i < list->count(); ++i) count += list->isWatched(i, place, watched);
    return count;
}

int CurrentShow::lastWatchedNumber() const {
    const auto list = playlist();
    const double watched = Settings::instance().watchedFraction();
    const int place = list ? list->placeIndex() : -1;
    for (int i = place; i >= 0; --i)
        if (const auto row = list->at(i); !row->preview && !row->extra && row->number > 0 && list->isWatched(i, place, watched))
            return int(row->lastNumber());
    return 0;
}

void CurrentShow::setLastWatchedIndex(int index) {
    auto list = playlist();
    if (!list) return;

    if (list->playing) return;
    if (!list->setCurrentIndex(index)) return;
    updateContinueEpisode();
    emit lastWatchedIndexChanged();
}

void CurrentShow::updateContinueEpisode() {
    m_episodes.refreshProgress();
    m_continueText.clear();
    m_longestTag.clear();
    m_continueTitle.clear();
    m_coming.clear();
    auto list = playlist();
    const double watched = Settings::instance().watchedFraction();
    m_continueIndex = list ? list->resumeIndex(watched) : -1;
    // watched to the last main episode and done airing, so it starts over
    const bool all = list && list->allWatched(watched) && m_continueIndex == list->placeIndex();
    const bool rewatch = all && !m_show.airs(QDate::currentDate());
    if (rewatch) m_continueIndex = list->stepRow(-1, 1);
    else if (all) {
        const QDate day = m_show.nextDay(QDate::currentDate());
        const bool exact = m_show.nextEpisodeAt.isValid();
        int last = list->count() - 1;
        while (last > 0 && (list->at(last)->extra || list->at(last)->preview)) --last;
        const double number = list->at(last)->titled ? -1 : list->at(last)->lastNumber();
        m_coming = {{QStringLiteral("tag"), number < 1 ? QString() : QStringLiteral("E%1").arg(int(number) + 1, 2, 10, QLatin1Char('0'))},
                    {QStringLiteral("at"), exact ? m_show.nextEpisodeAt.toMSecsSinceEpoch() : day.isValid() ? day.startOfDay().toMSecsSinceEpoch() : 0},
                    {QStringLiteral("exact"), exact}};
    }
    const auto episode = list ? list->at(m_continueIndex) : nullptr;
    if (!episode) return;

    m_continueTitle = episode->displayName.simplified();
    const auto tagged = [&](int row) {
        QString tag = list->count() > 1 ? m_episodes.tagOf(row) : QString();
        if (tag.isEmpty() && list->count() > 1) tag = list->at(row)->name.simplified();
        else if (!tag.isEmpty() && !list->at(row)->titled) tag.prepend(list->at(row)->number < 10 ? QStringLiteral("E0") : QStringLiteral("E"));
        return tag;
    };
    const QString tag = tagged(m_continueIndex);
    const bool begun = episode->progress() > 0 && !list->isWatched(m_continueIndex, list->placeIndex(), watched);
    // caught up, so the latest one plays again until the next is out
    m_continueText = tag.isEmpty() ? (rewatch ? tr("Rewatch") : begun ? tr("Resume") : tr("Play"))
                                   : (rewatch ? tr("Rewatch %1") : all ? tr("Play %1 again") : begun ? tr("Resume %1") : tr("Play %1")).arg(tag);
    // a Chinese character is about as wide as two letters
    const auto wide = [](const QString &text) {
        return std::accumulate(text.cbegin(), text.cend(), 0, [](int sum, QChar c) { return sum + (c.unicode() > 0x2E7F ? 2 : 1); });
    };
    for (int row = 0; row < list->count(); ++row)
        if (const QString one = tagged(row); wide(one) > wide(m_longestTag)) m_longestTag = one;
}

// navigate opens Details at once; without it the show is about to play
void CurrentShow::setShow(const ShowData &show, const ShowData::WatchState &watchState, bool navigate) {
    const bool busy = m_watcher.isRunning();
    if (busy) {
        if (show.link == m_loadingLink && !m_hasPending && !m_cancel.isCancelled()) {
            if (navigate && show.link != m_show.link) arrive(show, watchState);
            if (navigate) MainWindow::instance().navigateTo(MainWindow::Page::Details);
            return;
        }
        // its own load waits until the running one has stopped
        m_pendingShow = show;
        m_pendingInfo = watchState;
        m_pendingPage = navigate;
        m_hasPending = true;
    }
    // a load that has just ended may still be on its way here
    if (busy || show.link != m_loadingLink) m_cancel.cancel();
    if (m_show.link == show.link && isLoaded()) {
        if (isStale()) reload(watchState, true);
        if (!navigate) return;
        m_episodes.setSeason(m_episodes.placeSeason());
        MainWindow::instance().navigateTo(MainWindow::Page::Details);
        return;
    }
    if (showRecent(show, watchState, navigate)) return;
    // a page that waits for the load that ends here goes over to this one
    if (navigate || m_arriving) arrive(show, watchState);
    if (navigate) MainWindow::instance().navigateTo(MainWindow::Page::Details);
    if (!busy) start(show, watchState, navigate);
}

void CurrentShow::start(const ShowData &show, const ShowData::WatchState &watchState, bool page) {
    m_cancel = CancelToken{};
    m_loadingLink = show.link;
    m_askedWatch = watchState;
    m_reloading = false;
    m_watcher.setFuture(QtConcurrent::run(&CurrentShow::load, this, show, watchState, page, false, false, m_cancel));
}

void CurrentShow::arrive(const ShowData &show, const ShowData::WatchState &watchState) {
    const bool another = m_show.link != show.link;
    ShowData known = show;
    known.setPlaylist(watchState.playlist);
    present(known, watchState.playlist, 0);
    setArriving(true);
    if (!another) return;
    emit showChanged();
    emit lastWatchedIndexChanged();
}

void CurrentShow::setArriving(bool arriving, const QString &failure) {
    if (m_arriving == arriving && m_failure == failure) return;
    m_arriving = arriving;
    m_failure = failure;
    emit arrivingChanged();
}

bool CurrentShow::reload(const ShowData::WatchState &watchState, bool quiet) {
    if (m_watcher.isRunning() || !isLoaded()) return false;
    // a bare copy, as a load appends to given lists and fetches no episodes for one that has them
    const ShowData show(m_show.title, m_show.link, m_show.coverUrl, m_show.provider, m_show.latestTxt, m_show.type);
    ShowData::WatchState watch = watchState;
    if (!watch.playlist) watch.playlist = playlist();
    m_cancel = CancelToken{};
    m_loadingLink = show.link;
    m_reloading = true;
    m_watcher.setFuture(QtConcurrent::run(&CurrentShow::load, this, show, watch, false, true, quiet, m_cancel));
    return true;
}

void CurrentShow::useList(const QSharedPointer<PlaylistItem> &list) {
    if (!list || list == playlist()) return;
    ShowData show = m_show;
    show.setPlaylist(list);
    present(show, list, m_loadedAt);
    emit showChanged();
    emit lastWatchedIndexChanged();
}

bool CurrentShow::showRecent(const ShowData &show, const ShowData::WatchState &watchState, bool navigate) {
    const auto it = std::find_if(m_recent.cbegin(), m_recent.cend(),
                                 [&](const Recent &recent) { return recent.show.link == show.link; });
    if (it == m_recent.cend()) return false;
    Recent back = *it;
    m_recent.erase(it);
    // the player's copy of the list, when it has one, is the one that moves
    auto list = watchState.playlist ? watchState.playlist : back.show.playlist();
    if (!list) return false;
    if (!watchState.playlist)
        if (const int row = watchState.lastWatchedRow(*list); list->isValidIndex(row)) {
            list->setCurrentIndex(row);
            if (const auto item = list->currentItem()) item->setProgress(watchState.progress);
        }
    back.show.setPlaylist(list);
    present(back.show, list, back.loadedAt);
    setArriving(false);
    if (navigate) MainWindow::instance().navigateTo(MainWindow::Page::Details);
    emit showChanged();
    emit lastWatchedIndexChanged();
    if (isStale()) reload(watchState, true);
    return true;
}

void CurrentShow::present(const ShowData &show, const QSharedPointer<PlaylistItem> &list, qint64 loadedAt) {
    if (isLoaded() && m_show.link != show.link) {
        m_recent.removeIf([this](const Recent &recent) { return recent.show.link == m_show.link; });
        m_recent.prepend({m_show, m_loadedAt});
        if (m_recent.size() > 10) m_recent.removeLast();
    }
    m_show = show;
    m_loadedAt = loadedAt;
    m_episodes.setPlaylist(list);
    updateContinueEpisode();
}

void CurrentShow::onLoadFinished() {
    m_reloading = false;
    if (!m_hasPending) return;
    m_hasPending = false;
    // its page opened as it was asked for, and by now the user may be on another
    if (m_arriving && m_show.link == m_pendingShow.link) start(m_pendingShow, m_pendingInfo, m_pendingPage);
    else setShow(m_pendingShow, m_pendingInfo, false);
}

void CurrentShow::load(ShowData show, ShowData::WatchState watchState, bool page, bool reloading, bool quiet, CancelToken cancel) {
    const QString asked = show.link;
    bool success = false;
    QString failure;
    if (show.provider) {
        logInfo() << "Library" << "Loading" << show.title << "from" << show.provider->name() << "using" << show.link;
        Client client(cancel);
        client.setProvider(show.provider->name());
        try {
            // details without episodes yet are still a show
            success = show.provider->loadShow(&client, show) > 0 || !show.description.isEmpty();
            if (!success) failure = client.lastError();
        } catch (const std::exception &ex) {
            failure = QString::fromUtf8(ex.what());
        } catch (...) {
            failure = tr("Unknown error.");
        }
    }
    if (cancel.isCancelled()) return;
    if (!success) {
        logWarn() << "Library" << "Failed to load" << show.title << failure;
        const QString provider = show.provider ? show.provider->name() : tr("The provider");
        const QString message = failure.isEmpty()
            ? tr("%1 returned nothing for %2. The show may have been removed from the site. A show in the library "
                 "can move to another provider from its menu there.").arg(provider, show.title)
            : tr("%1 could not load %2.\n\n%3").arg(provider, show.title, failure);
        // the page keeps the list it had; a quiet refresh waits out another stale window
        if (reloading && quiet)
            QMetaObject::invokeMethod(this, [this, cancel] { if (!cancel.isCancelled()) m_loadedAt = QDateTime::currentSecsSinceEpoch(); },
                                      Qt::QueuedConnection);
        else if (reloading) MainWindow::instance().reportWarning(message, tr("Could not load show"));
        else QMetaObject::invokeMethod(this, [this, asked, page, message, cancel] {
            if (cancel.isCancelled()) return;
            if (m_show.link == asked && m_arriving) setArriving(false, message);
            if (!page) emit notLoaded(asked, message);
        }, Qt::QueuedConnection);
        return;
    }

    logInfo() << "Library" << "Loaded" << show.title;

    QMetaObject::invokeMethod(this, [this, asked, show = std::move(show), watchState, cancel]() mutable {
        if (cancel.isCancelled()) return;
        if (m_relink && show.link != asked) watchState = m_relink(asked, show.link);
        const auto fresh = show.playlist();
        auto list = watchState.playlist ? watchState.playlist : fresh;
        if (m_merge) list = m_merge(watchState.playlist, fresh);
        show.setPlaylist(list);
        if (list && list == fresh)
            if (const int row = watchState.lastWatchedRow(*list); list->isValidIndex(row)) {
                list->setCurrentIndex(row);
                list->currentItem()->setProgress(watchState.progress);
            }
        present(show, list, QDateTime::currentSecsSinceEpoch());
        setArriving(false);
        emit showChanged();
        emit lastWatchedIndexChanged();
        findWideCover();
    }, Qt::QueuedConnection);
}

QStringList CurrentShow::scenes() const {
    QStringList all, six;
    if (const auto list = playlist())
        for (int i = 0; i < list->count(); ++i)
            if (const auto item = list->at(i); !item->isList() && !item->extra && !item->preview && !item->thumbnail.isEmpty() && !all.contains(item->thumbnail))
                all << item->thumbnail;
    for (int i = 0; all.size() > 2 && i < 6; ++i) six << all[i * all.size() / 6];
    return six;
}

void CurrentShow::findWideCover() {
    const QString link = m_show.link;
    if (m_show.type != ShowData::Anime || !m_show.wideCover.isEmpty() || m_wideCovers.contains(link)) return;
    m_wideCovers.insert(link, {});
    QStringList titles{m_show.title};
    if (const auto list = playlist(); list && !list->native.isEmpty() && list->native != m_show.title) titles << list->native;
    m_runs.add(QtConcurrent::run([this, link, titles, cancel = m_wideCancel] {
        QString found;
        bool asked = true;
        try {
            Client client = Client(cancel, false).withSession(QStringLiteral("anilist"));
            for (const QString &title : titles)
                if (found = SkipTimes::widePicture(client, title); !found.isEmpty()) break;
        } catch (const std::exception &error) {
            asked = false;
            if (!cancel.isCancelled()) logWarn() << "Library" << "AniList:" << error.what();
        }
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, link, found, asked] {
            if (!asked) m_wideCovers.remove(link);
            else m_wideCovers.insert(link, found);
            if (link == m_show.link && !found.isEmpty()) emit wideCoverChanged();
        }, Qt::QueuedConnection);
    }));
}

QVariantList CurrentShow::mark(PlaylistItem &list, int first, int last, bool watched, int season) {
    QVariantList marked;
    int low = -1, high = -1;
    const int place = list.placeIndex();
    if (last < 0) last = list.count() - 1;
    for (int i = qMax(first, 0); i <= last && i < list.count(); ++i) {
        const auto item = list.at(i);
        if (item->preview || (season != 0 && item->season != season)) continue;
        // hidden extras are marked only one at a time
        if (item->extra && first != last && !Settings::instance().showExtras()) continue;
        item->setMark(watched ? 1.0 : 0.0);
        item->markedWatched = watched;
        item->markedUnwatched = !watched;
        marked.append(i);
        if (item->extra) continue;
        if (low < 0) low = i;
        high = i;
    }
    // what a jump ahead passed over counts by the place again
    if (watched)
        for (int i = 0; i < high; ++i)
            if (const auto item = list.at(i); item->skipped) {
                item->setMark(item->progress());
                if (!marked.contains(i)) marked.append(i);
            }
    // unmarking only before the place leaves the rest watched and the place where it is
    if (!watched && high < place) {
        for (const QVariant &row : std::as_const(marked))
            if (const auto item = list.at(row.toInt()); !item->extra) item->unmarked = true;
        return marked;
    }
    if (low < 0 || list.playing) return marked;

    // a look back's pointer sits before the place it keeps, and a private play's on no place at all
    const int pointer = list.placeIndex() < 0 ? -1 : qMax(list.currentIndex(), list.placeIndex());
    if (watched) {
        list.setCurrentIndex(qMax(pointer, high));
        // a private play had the pointer there already, so setting it kept no place
        if (list.placeIndex() < 0) list.keepPlace(high);
    } else if (pointer >= low) {
        list.setCurrentIndex(low);
        // a look back may have left the pointer on low already, with the place kept after it
        list.keepPlace(low);
    }
    return marked;
}

void CurrentShow::emitPlace(const PlaylistItem &list) {
    if (const auto place = list.at(list.placeIndex()))
        emit episodeMarked(list.link, place->row(), place->progress());
}

QVariantList CurrentShow::markRange(int first, int last, bool watched, int season) {
    auto list = playlist();
    if (!list) return {};
    const QVariantList marked = mark(*list, first, last, watched, season);
    if (marked.isEmpty()) return marked;
    emitPlace(*list);
    onPlaybackIndexChanged();
    return marked;
}

QVariantMap CurrentShow::watchState() const {
    auto list = playlist();
    if (!list) return {};
    QVariantList progress;
    for (int i = 0; i < list->count(); ++i) progress.append(list->at(i)->mark());
    return {{"link", list->link}, {"current", list->currentIndex()}, {"place", list->placeIndex()},
            {"progress", progress}};
}

// only the marked rows, as a pull may have moved others; grouped by progress for markEpisodes
QVariantList CurrentShow::restoreWatchState(const QVariantMap &state, const QVariantList &rows) {
    auto list = playlist();
    const QVariantList progress = state.value("progress").toList();
    if (!list || list->link != state.value("link").toString() || list->count() != progress.count()) return {};
    QMap<double, QVariantList> changed;
    for (const QVariant &row : rows) {
        const int i = row.toInt();
        const auto item = list->at(i);
        if (!item) continue;
        const double saved = progress.at(i).toDouble();
        if (item->mark() == saved) continue;
        item->setMark(saved);
        item->markedWatched = saved >= 1.0;
        item->markedUnwatched = false;
        changed[saved].append(i);
    }
    if (!list->playing) {
        list->setCurrentIndex(state.value("current").toInt());
        const int place = state.value("place", -1).toInt();
        place < 0 ? list->keepNoPlace() : list->keepPlace(place);
    }
    // restoring to before the first play also clears the place the mark saved
    if (list->placeIndex() < 0) emit episodeMarked(list->link, -1, 0);
    else emitPlace(*list);
    onPlaybackIndexChanged();
    QVariantList groups;
    for (auto it = changed.cbegin(); it != changed.cend(); ++it)
        groups.append(QVariantMap{{"progress", it.key()}, {"rows", it.value()}});
    return groups;
}

QString EpisodeListModel::showLink() const {
    const auto playlist = m_playlist.toStrongRef();
    return playlist ? playlist->link : QString();
}

// the season being watched, or all of them where an episode belongs to none
int EpisodeListModel::placeSeason() const {
    const auto playlist = m_playlist.toStrongRef();
    if (!playlist || m_seasons.isEmpty()) return 0;
    for (const auto &row : playlist->children())
        if (row->season <= 0 && !row->extra && !row->preview) return 0;
    const auto place = playlist->at(playlist->resumeIndex(Settings::instance().watchedFraction()));
    return place && place->season > 0 ? place->season : m_seasons.first().toInt();
}

void EpisodeListModel::setPlaylist(const QSharedPointer<PlaylistItem> &playlist) {
    beginResetModel();
    const bool again = playlist && playlist->link == showLink();
    m_playlist = playlist;
    const bool wasReversed = m_isReversed, had = again && !m_seasons.isEmpty();
    const int before = m_season;
    const bool onlyWasSet = !again && m_only != QLatin1String("all");
    const bool filterWasSet = !again && !m_filterText.isEmpty();
    m_isReversed = Choices::instance().of(showLink(), Choice::Reversed).toBool();
    if (!again) {
        m_only = QStringLiteral("all");
        m_filterText.clear();
    }
    QVariantList seasons;
    for (int i = 0; playlist && i < playlist->count(); ++i)
        if (const auto ep = playlist->at(i); ep && ep->season > 0 && !seasons.contains(ep->season))
            seasons.append(ep->season);
    m_seasons = seasons.size() > 1 ? seasons : QVariantList();
    // the season picked lasts for the visit
    m_season = had && (before == 0 || m_seasons.contains(before)) ? before : placeSeason();
    layOut();
    if (!again) toPlace();
    endResetModel();
    if (m_season != before) emit seasonChanged();
    if (m_isReversed != wasReversed) emit reversedChanged();
    if (onlyWasSet) emit onlyChanged();
    if (filterWasSet) emit filterTextChanged();
    emit seasonsChanged();
    emit rangeChanged();
    emit partsChanged();
}

void EpisodeListModel::setSeason(int season) {
    if (m_season == season) return;
    beginResetModel();
    m_season = season;
    layOut();
    toPlace();
    endResetModel();
    emit seasonChanged();
    emit rangeChanged();
    emit partsChanged();
}

void EpisodeListModel::setOnly(const QString &only) {
    if (m_only == only) return;
    beginResetModel();
    m_only = only;
    layOut();
    toPlace();
    endResetModel();
    emit onlyChanged();
    emit partsChanged();
}

QStringList EpisodeListModel::parts() const {
    const auto tag = [this](int row) {
        const QString said = tagOf(row);
        return said.isEmpty() ? QString::number(row + 1) : said;
    };
    QStringList names;
    for (int part = 0; part < m_parts; ++part)
        names << tr("%1 to %2").arg(tag(m_rows.at(part * kPart)), tag(m_rows.at(qMin((part + 1) * kPart, int(m_rows.size())) - 1)));
    if (m_isReversed) std::reverse(names.begin(), names.end());
    return names;
}

void EpisodeListModel::setPart(int part) {
    if (part == this->part() || part >= m_parts) return;
    beginResetModel();
    m_part = part < 0 || !m_isReversed ? part : m_parts - 1 - part;
    endResetModel();
    emit partsChanged();
}

int EpisodeListModel::reveal(int sourceIdx) {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    if (!episode) return -1;
    if (!m_rows.contains(sourceIdx)) {
        setFilterText({});
        setOnly(QStringLiteral("all"));
        if (m_season != 0 && episode->season != m_season) setSeason(episode->season);
    }
    if (const int at = int(m_rows.indexOf(sourceIdx)); m_parts > 0 && m_part >= 0 && at / kPart != m_part)
        setPart(m_isReversed ? m_parts - 1 - at / kPart : at / kPart);
    return visibleIndex(sourceIdx);
}

void EpisodeListModel::showExtras() {
    beginResetModel();
    layOut();
    toPlace();
    endResetModel();
    emit rangeChanged();
    emit partsChanged();
}

// a variety show's issue, an extra's too, else the episode's own; -1 for none
double EpisodeListModel::episodeNumber(int sourceIdx) const {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    if (!episode) return -1;
    const VarietyTitle said = episode->titled ? VarietyTitle::parse(episode->name, true) : VarietyTitle{};
    return said.variety && said.issue >= 0 ? said.issue : episode->number;
}

QString EpisodeListModel::episodeLabel(int sourceIdx) const {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    if (!episode) return {};
    return episode->titled ? episode->name : QString(episode->displayName).replace(QLatin1Char('\n'), QStringLiteral(" · "));
}

int EpisodeListModel::seasonOf(int sourceIdx) const {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    return episode ? episode->season : 0;
}

bool EpisodeListModel::titled() const {
    const auto playlist = m_playlist.toStrongRef();
    return playlist && std::any_of(playlist->children().cbegin(), playlist->children().cend(),
                                   [](const QSharedPointer<PlaylistItem> &row) { return row->titled; });
}

QList<int> EpisodeListModel::episodeRows(int first, int last, int count, bool watchedToo) const {
    QList<int> rows;
    const auto playlist = m_playlist.toStrongRef();
    const int place = playlist ? playlist->placeIndex() : -1;
    const double watched = Settings::instance().watchedFraction();
    for (int i = qMax(first, 0); playlist && i <= last && (count <= 0 || rows.size() < count); ++i)
        if (const auto ep = playlist->at(i); ep && !ep->preview && (!ep->extra || Settings::instance().showExtras())
                                             && (watchedToo || !playlist->isWatched(i, place, watched)))
            rows << i;
    return rows;
}

int EpisodeListModel::seasonFirst() const {
    const auto playlist = m_playlist.toStrongRef();
    for (int i = 0; playlist && i < playlist->count(); ++i)
        if (const auto ep = playlist->at(i); ep && (m_season == 0 || ep->season == m_season)) return i;
    return -1;
}

int EpisodeListModel::seasonLast() const {
    const auto playlist = m_playlist.toStrongRef();
    for (int i = playlist ? playlist->count() - 1 : -1; i >= 0; --i)
        if (const auto ep = playlist->at(i); ep && (m_season == 0 || ep->season == m_season)) return i;
    return -1;
}

void EpisodeListModel::setReversed(bool isReversed) {
    if (m_isReversed == isReversed) return;
    beginResetModel();
    m_isReversed = isReversed;
    endResetModel();
    Choices::instance().set(showLink(), Choice::Reversed, isReversed);
    emit reversedChanged();
    emit partsChanged();
}

void EpisodeListModel::setFilterText(const QString &text) {
    if (m_filterText == text) return;
    beginResetModel();
    m_filterText = text;
    layOut();
    endResetModel();
    emit filterTextChanged();
    emit partsChanged();
}

QVector<int> EpisodeListModel::matches(const QString &sought, bool unwatched) const {
    QVector<int> rows;
    const auto playlist = m_playlist.toStrongRef();
    if (!playlist) return rows;
    // search takes either Chinese script; a number finds that episode alone or titles holding it
    const QString text = Hans::fold(sought.trimmed());
    bool numeric = false;
    const float asked = text.toFloat(&numeric);
    const bool extras = Settings::instance().showExtras();
    const int place = playlist->placeIndex();
    const double watched = Settings::instance().watchedFraction();
    for (int i = 0; i < playlist->count(); ++i) {
        const auto ep = playlist->at(i);
        const bool beside = ep && (ep->extra || ep->preview);
        if (!ep || (beside && !extras)) continue;
        // episodes of no season show in every season
        if (m_season != 0 && text.isEmpty() && ep->season != m_season && !(beside && ep->season <= 0)) continue;
        if (unwatched && (ep->preview || playlist->isWatched(i, place, watched))) continue;
        if (text.isEmpty() || (numeric && float(episodeNumber(i)) == asked) || Hans::fold(ep->name).contains(text, Qt::CaseInsensitive))
            rows << i;
    }
    return rows;
}

// pages of a hundred past 150 rows, not while searching or showing all seasons
void EpisodeListModel::layOut() {
    m_rows = matches();
    const bool parted = m_filterText.isEmpty() && (m_seasons.isEmpty() || m_season != 0) && m_rows.size() > kPart * 3 / 2;
    m_parts = parted ? int((m_rows.size() + kPart - 1) / kPart) : 0;
    if (m_parts > 0) m_part = qMin(m_part, m_parts - 1);
}

void EpisodeListModel::showPlace() {
    beginResetModel();
    toPlace();
    endResetModel();
    emit partsChanged();
}

void EpisodeListModel::toPlace() {
    const auto playlist = m_playlist.toStrongRef();
    const int place = playlist && m_parts > 0 ? playlist->resumeIndex(Settings::instance().watchedFraction()) : -1;
    m_part = m_parts > 0 ? qMin(int(std::lower_bound(m_rows.cbegin(), m_rows.cend(), qMax(place, 0)) - m_rows.cbegin()) / kPart, m_parts - 1) : -1;
}

int EpisodeListModel::count() const {
    const auto playlist = m_playlist.toStrongRef();
    return playlist ? playlist->count() : 0;
}

QString EpisodeListModel::tagOf(int sourceIdx) const {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    if (!episode) return {};
    if (episode->titled)
        if (const VarietyTitle said = VarietyTitle::parse(episode->name, true); said.variety) return said.head() + said.part;
    if (episode->upTo > 0) return episode->name;
    return episode->number >= 0 ? QString::number(episode->number) : QString();
}

bool EpisodeListModel::issues() const {
    const auto playlist = m_playlist.toStrongRef();
    return playlist && std::any_of(playlist->children().cbegin(), playlist->children().cend(), [](const QSharedPointer<PlaylistItem> &row) {
        return row->titled && !row->extra && VarietyTitle::parse(row->name).variety;
    });
}

QString EpisodeListModel::form() const {
    // a name that says no more than which episode it is
    static const QRegularExpression bare(QStringLiteral("^\\s*(episode|ep\\.?|e|第)?\\s*[\\d.-]*\\s*(集|话|話|期|回|全集)?\\s*$"),
                                         QRegularExpression::CaseInsensitiveOption);
    const auto playlist = m_playlist.toStrongRef();
    int mains = 0, pictured = 0, named = 0;
    for (int i = 0; playlist && i < playlist->count(); ++i) {
        const auto row = playlist->at(i);
        if (row->extra || row->preview) continue;
        ++mains;
        pictured += !row->thumbnail.isEmpty();
        named += !bare.match(row->name).hasMatch();
    }
    return pictured * 2 > mains ? QStringLiteral("shot") : issues() ? QStringLiteral("issue")
         : mains == 0 || named * 3 > mains ? QStringLiteral("line") : QStringLiteral("box");
}

QStringList EpisodeListModel::stills() const {
    const auto playlist = m_playlist.toStrongRef();
    QStringList all;
    for (int i = 0; playlist && i < playlist->count(); ++i)
        if (const auto row = playlist->at(i); !row->extra && !row->preview && !row->thumbnail.isEmpty()) all << row->thumbnail;
    return all;
}

int EpisodeListModel::sourceIndex(int visibleRow) const {
    const int total = visibleCount();
    if (visibleRow < 0 || visibleRow >= total) return -1;
    return m_rows.at(firstShown() + (m_isReversed ? total - 1 - visibleRow : visibleRow));
}

int EpisodeListModel::visibleIndex(int sourceIdx) const {
    const int total = visibleCount(), row = int(m_rows.indexOf(sourceIdx)) - firstShown();
    if (row < 0 || row >= total) return -1;
    return m_isReversed ? total - 1 - row : row;
}

void EpisodeListModel::refreshProgress() {
    if (m_only == QLatin1String("unwatched") && matches() != m_rows) {
        beginResetModel();
        layOut();
        endResetModel();
        emit partsChanged();
        return;
    }
    if (const int rows = visibleCount(); rows > 0)
        emit dataChanged(index(0), index(rows - 1), {ProgressRole, PlacedRole});
    emit tallyChanged();
}

int EpisodeListModel::extraCount() const {
    const auto playlist = m_playlist.toStrongRef();
    int extras = 0;
    for (int i = 0; playlist && i < playlist->count(); ++i)
        if (const auto ep = playlist->at(i); (ep->extra || ep->preview) && (m_season == 0 || ep->season == m_season || ep->season <= 0)) ++extras;
    return extras;
}

int EpisodeListModel::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : visibleCount();
}

QVariant EpisodeListModel::data(const QModelIndex &index, int role) const {
    auto playlist = m_playlist.toStrongRef();
    if (!playlist) return {};
    auto episode = playlist->at(sourceIndex(index.row()));
    if (!episode) return {};

    switch (role) {
    case TitleRole:         return episode->name;
    case EpisodeNumberRole: return episode->number;
    case SeasonNumberRole:  return episode->season;
    case ProgressRole:      return episode->progress();
    case ThumbnailRole:     return episode->thumbnail;
    case AiredAtRole:       return episode->airedAt;
    case PreviewRole:       return episode->preview;
    case AvailableAtRole:   return episode->availableAt;
    case ExtraRole:         return episode->extra;
    case TitledRole:        return episode->titled;
    // placed means before the watch place; an extra counts only by its own progress
    case PlacedRole:        return !episode->extra && !episode->unmarked && sourceIndex(index.row()) < playlist->placeIndex();
    // a row of two episodes is 273-274
    case HeadRole:          return episode->upTo > 0 ? episode->name : episode->titled ? VarietyTitle::parse(episode->name, true).head() : QString();
    case PartRole:          return episode->titled ? VarietyTitle::parse(episode->name, true).part : QString();
    default:                return {};
    }
}

QHash<int, QByteArray> EpisodeListModel::roleNames() const {
    return {
            {TitleRole, "title"},
            {EpisodeNumberRole, "episodeNumber"},
            {SeasonNumberRole, "seasonNumber"},
            {ProgressRole, "progress"},
            {ThumbnailRole, "thumbnail"},
            {AiredAtRole, "airedAt"},
            {PreviewRole, "preview"},
            {AvailableAtRole, "availableAt"},
            {ExtraRole, "extra"},
            {TitledRole, "titled"},
            {PlacedRole, "placed"},
            {HeadRole, "head"},
            {PartRole, "part"},
            };
}
