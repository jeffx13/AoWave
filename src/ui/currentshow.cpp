#include "ui/currentshow.h"
#include "app/async.h"
#include "net/client.h"
#include "providers/showdata.h"
#include "providers/provider.h"
#include "app/mainwindow.h"
#include "app/logger.h"
#include "app/settings.h"
#include <QtConcurrent/QtConcurrentRun>
#include <cmath>

CurrentShow::CurrentShow(QObject *parent) : QObject(parent) {
    connect(&m_watcher, &QFutureWatcher<void>::finished, this, &CurrentShow::onLoadFinished);
    connect(&m_watcher, &QFutureWatcher<void>::started,  this, &CurrentShow::isLoadingChanged);
    connect(&m_watcher, &QFutureWatcher<void>::finished, this, &CurrentShow::isLoadingChanged);
}

CurrentShow::~CurrentShow() {
    m_cancel.cancel();
    waitFor(m_watcher, "CurrentShow load");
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
    int count = 0;
    for (int i = 0; i < list->count(); ++i) {
        const auto episode = list->at(i);
        if (!episode->preview && !episode->extra && (i < m_continueIndex || episode->progress() >= watched)) ++count;
    }
    return count;
}

static bool isPlaying(const PlaylistItem &list) {
    return list.parent() && list.parent()->currentIndex() == list.row();
}

void CurrentShow::setLastWatchedIndex(int index) {
    auto list = playlist();
    if (!list) return;

    if (isPlaying(*list)) return;
    if (!list->setCurrentIndex(index)) return;
    updateContinueEpisode();
    emit lastWatchedIndexChanged();
}

void CurrentShow::updateContinueEpisode() {
    m_episodes.refreshProgress();
    m_continueText.clear();
    m_continueTitle.clear();
    auto list = playlist();
    m_continueIndex = list ? list->resumeIndex(Settings::instance().watchedFraction()) : -1;
    const auto episode = list ? list->at(m_continueIndex) : nullptr;
    if (!episode) return;

    // the button names the episode by its number or label, its tooltip in full
    m_continueTitle = episode->displayName.simplified();
    const QString name = episode->titled ? episode->name : episode->displayName.section(QLatin1Char('\n'), 0, 0);
    m_continueText = (list->mainsThrough(m_continueIndex - 1) == 0 ? tr("Play %1") : tr("Continue %1"))
                         .arg(name.simplified());
}

void CurrentShow::cancel() {
    m_hasPending = false;
    if (m_watcher.isRunning())
        m_cancel.cancel();
}

void CurrentShow::setShow(const ShowData &show, const ShowData::WatchState &watchState, bool navigate) {
    if (m_watcher.isRunning()) {
        if (show.link == m_loadingLink && !m_hasPending && !m_cancel.isCancelled()) {
            if (navigate && show.link == m_show.link) MainWindow::instance().navigateTo(MainWindow::Page::Details);
            return;
        }
        m_pendingShow = show;
        m_pendingInfo = watchState;
        m_pendingNavigate = navigate;
        m_hasPending = true;
        m_cancel.cancel();
        return;
    }
    if (m_show.link == show.link) {
        if (isStale()) reload(show, watchState);
        if (navigate) MainWindow::instance().navigateTo(MainWindow::Page::Details);
        return;
    }
    m_cancel = CancelToken{};
    m_loadingLink = show.link;
    m_startPage = MainWindow::instance().page();
    m_watcher.setFuture(QtConcurrent::run(&CurrentShow::load, this, show, watchState, navigate, false, m_cancel));
}

bool CurrentShow::reload(const ShowData &show, const ShowData::WatchState &watchState) {
    if (m_watcher.isRunning()) return false;
    m_cancel = CancelToken{};
    m_loadingLink = show.link;
    m_watcher.setFuture(QtConcurrent::run(&CurrentShow::load, this, show, watchState, false, true, m_cancel));
    return true;
}

void CurrentShow::onLoadFinished() {
    if (!m_hasPending) return;
    m_hasPending = false;
    setShow(m_pendingShow, m_pendingInfo, m_pendingNavigate);
}

void CurrentShow::load(ShowData show, ShowData::WatchState watchState, bool navigate, bool reloading, CancelToken cancel) {
    auto list = watchState.playlist;
    const bool usingExistingPlaylist = (list != nullptr);

    bool success = false;
    QString failure;
    if (show.provider) {
        logInfo() << "Library" << "Loading" << show.title << "from" << show.provider->name() << "using" << show.link;
        Client client(cancel);
        client.setProvider(show.provider->name());
        try {
            success = show.provider->loadShow(&client, show);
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
            ? tr("%1 returned nothing for %2. The show may have been removed "
                 "from the site.").arg(provider, show.title)
            : tr("%1 could not load %2.\n\n%3").arg(provider, show.title, failure);
        // the page keeps the list it had
        if (reloading) MainWindow::instance().reportWarning(message, tr("Could not load show"));
        else           MainWindow::instance().reportError(message, tr("Could not load show"));
        return;
    }

    const auto fresh = show.playlist();
    if (!list)
        list = fresh;

    bool shouldReverse = false;
    if (usingExistingPlaylist) {
        shouldReverse = list->currentIndex() > 0;
        show.setPlaylist(list);
    } else if (const int row = list ? watchState.lastWatchedRow(*list) : -1; list && list->isValidIndex(row)) {
        list->setCurrentIndex(row);
        if (auto item = list->currentItem())
            item->setProgress(watchState.progress);
        shouldReverse = row > 0;
    }

    logInfo() << "Library" << "Loaded" << show.title;

    QMetaObject::invokeMethod(this, [this, show = std::move(show), list, fresh, shouldReverse, navigate, cancel]() {
        if (cancel.isCancelled()) return;
        if (fresh && fresh != list && m_merge) m_merge(list, fresh);
        m_show = show;
        m_loadedAt = QDateTime::currentSecsSinceEpoch();
        m_episodes.setPlaylist(list);
        m_episodes.restoreView(shouldReverse);
        updateContinueEpisode();
        if (navigate) {
            const MainWindow::Page page = MainWindow::instance().page();
            if (page == m_startPage || page == MainWindow::Details) MainWindow::instance().navigateTo(MainWindow::Page::Details);
            else MainWindow::instance().reportShowReady(m_show.title);
        }
        emit showChanged();
        emit lastWatchedIndexChanged();
    }, Qt::QueuedConnection);
}

QVariantList CurrentShow::mark(PlaylistItem &list, int first, int last, bool watched, int season) {
    QVariantList marked;
    int low = -1, high = -1;
    if (last < 0) last = list.count() - 1;
    for (int i = qMax(first, 0); i <= last && i < list.count(); ++i) {
        const auto item = list.at(i);
        if (item->preview || (season != 0 && item->season != season)) continue;
        item->setProgress(watched ? 1.0 : 0.0);
        item->markedWatched = watched;
        marked.append(i);
        if (item->extra) continue;
        if (low < 0) low = i;
        high = i;
    }
    if (low < 0 || isPlaying(list)) return marked;

    const int pointer = list.currentIndex();
    if (watched)
        list.setCurrentIndex(qMax(pointer, high));
    else if (pointer >= low)
        list.setCurrentIndex(low);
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
    for (int i = 0; i < list->count(); ++i) progress.append(list->at(i)->progress());
    return {{"link", list->link}, {"current", list->currentIndex()}, {"progress", progress}};
}

// returns the restored rows grouped by progress, for Library::markEpisodes
QVariantList CurrentShow::restoreWatchState(const QVariantMap &state) {
    auto list = playlist();
    const QVariantList progress = state.value("progress").toList();
    if (!list || list->link != state.value("link").toString() || list->count() != progress.count()) return {};
    QMap<double, QVariantList> changed;
    for (int i = 0; i < list->count(); ++i) {
        const auto item = list->at(i);
        const double saved = progress.at(i).toDouble();
        if (item->progress() == saved) continue;
        item->setProgress(saved);
        item->markedWatched = saved >= 1.0;
        changed[saved].append(i);
    }
    if (!isPlaying(*list)) list->setCurrentIndex(state.value("current").toInt());
    emitPlace(*list);
    onPlaybackIndexChanged();
    QVariantList groups;
    for (auto it = changed.cbegin(); it != changed.cend(); ++it)
        groups.append(QVariantMap{{"progress", it.key()}, {"rows", it.value()}});
    return groups;
}

QString EpisodeListModel::viewKey(const char *what) const {
    const auto playlist = m_playlist.toStrongRef();
    return playlist && !playlist->link.isEmpty() ? Config::linkKey(what, playlist->link) : QString();
}

void EpisodeListModel::restoreView(bool guessReversed) {
    Settings &settings = Settings::instance();
    const auto saved = [&](const char *what) {
        const QString key = viewKey(what);
        return key.isEmpty() ? QVariant() : settings.value(key);
    };
    m_restoring = true;
    const QVariant reversed = saved("details/reversed/");
    setReversed(reversed.isValid() ? reversed.toBool() : guessReversed);
    const int season = saved("details/season/").toInt();
    setSeason(m_seasons.contains(season) ? season : 0);
    m_restoring = false;
}

void EpisodeListModel::setPlaylist(const QSharedPointer<PlaylistItem> &playlist) {
    beginResetModel();
    m_playlist = playlist;
    const bool seasonWasSet = m_season != 0;
    m_season = 0;
    QVariantList seasons;
    for (int i = 0; playlist && i < playlist->count(); ++i)
        if (const auto ep = playlist->at(i); ep && ep->season > 0 && !seasons.contains(ep->season))
            seasons.append(ep->season);
    m_seasons = seasons.size() > 1 ? seasons : QVariantList();
    rebuildFilteredIndices();
    endResetModel();
    if (seasonWasSet) emit seasonChanged();
    emit seasonsChanged();
    emit rangeChanged();
}

void EpisodeListModel::setSeason(int season) {
    if (m_season == season) return;
    beginResetModel();
    m_season = season;
    rebuildFilteredIndices();
    endResetModel();
    if (const QString key = viewKey("details/season/"); !m_restoring && !key.isEmpty())
        Settings::instance().setValue(key, season);
    emit seasonChanged();
    emit rangeChanged();
}

double EpisodeListModel::episodeNumber(int sourceIdx) const {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    return episode ? episode->number : -1;
}

QString EpisodeListModel::episodeLabel(int sourceIdx) const {
    const auto playlist = m_playlist.toStrongRef();
    const auto episode = playlist ? playlist->at(sourceIdx) : nullptr;
    if (!episode) return {};
    return episode->titled ? episode->name : QString(episode->displayName).replace(QLatin1Char('\n'), QStringLiteral(" · "));
}

bool EpisodeListModel::titled() const {
    const auto playlist = m_playlist.toStrongRef();
    return playlist && std::any_of(playlist->children().cbegin(), playlist->children().cend(),
                                   [](const QSharedPointer<PlaylistItem> &row) { return row->titled; });
}

QList<int> EpisodeListModel::episodeRows(int first, int last, int count) const {
    QList<int> rows;
    const auto playlist = m_playlist.toStrongRef();
    for (int i = qMax(first, 0); playlist && i <= last && (count <= 0 || rows.size() < count); ++i)
        if (const auto ep = playlist->at(i); ep && !ep->preview && !ep->extra) rows << i;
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
    if (const QString key = viewKey("details/reversed/"); !m_restoring && !key.isEmpty())
        Settings::instance().setValue(key, isReversed);
    emit reversedChanged();
}

void EpisodeListModel::setFilterText(const QString &text) {
    if (m_filterText == text) return;
    beginResetModel();
    m_filterText = text;
    rebuildFilteredIndices();
    endResetModel();
    emit filterTextChanged();
}

void EpisodeListModel::rebuildFilteredIndices() {
    m_filteredIndices.clear();
    if (!filtering()) return;
    auto playlist = m_playlist.toStrongRef();
    if (!playlist) return;
    const int count = playlist->count();
    for (int i = 0; i < count; i++) {
        auto ep = playlist->at(i);
        if (!ep || (m_season != 0 && ep->season != m_season)) continue;
        if (m_filterText.isEmpty()) { m_filteredIndices.append(i); continue; }
        // trailers and extras carry -1, which is no number to match
        const double n = ep->number;
        const QString numStr = n < 0 ? QString()
            : std::floor(n) == n ? QString::number(static_cast<long long>(n))
            : QString::number(n);
        if (ep->name.contains(m_filterText, Qt::CaseInsensitive) ||
            numStr.contains(m_filterText))
            m_filteredIndices.append(i);
    }
}

int EpisodeListModel::visibleCount() const {
    if (filtering()) return m_filteredIndices.size();
    auto playlist = m_playlist.toStrongRef();
    return playlist ? playlist->count() : 0;
}

int EpisodeListModel::sourceIndex(int visibleRow) const {
    const int total = visibleCount();
    const int row = m_isReversed ? total - 1 - visibleRow : visibleRow;
    if (row < 0 || row >= total) return -1;
    return filtering() ? m_filteredIndices.at(row) : row;
}

int EpisodeListModel::visibleIndex(int sourceIdx) const {
    if (sourceIdx < 0) return -1;
    const int total = visibleCount();
    int row = sourceIdx;
    if (filtering())
        row = m_filteredIndices.indexOf(sourceIdx);
    if (row < 0 || row >= total) return -1;
    return m_isReversed ? total - 1 - row : row;
}

void EpisodeListModel::refreshProgress() {
    if (const int rows = visibleCount(); rows > 0)
        emit dataChanged(index(0), index(rows - 1), {ProgressRole});
}

int EpisodeListModel::extraCount() const {
    const auto playlist = m_playlist.toStrongRef();
    if (!playlist) return 0;
    int extras = 0;
    for (int row = 0, rows = visibleCount(); row < rows; ++row) {
        const int index = sourceIndex(row);
        if (index < 0 || index >= playlist->count()) continue;
        const auto episode = playlist->at(index);
        if (episode->preview || episode->extra) ++extras;
    }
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
            };
}
