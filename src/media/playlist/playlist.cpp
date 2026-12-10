#include "media/playlist/playlist.h"
#include "app/hans.h"
#include <cmath>
#include "app/async.h"
#include "app/logger.h"
#include "app/exception.h"
#include "media/player/mpvplayer.h"
#include "providers/provider.h"
#include "providers/providerlist.h"
#include "app/mainwindow.h"
#include "media/playlist/servers.h"
#include "net/cloudflare.h"
#include "media/playlist/localmedia.h"
#include "media/player/danmaku.h"
#include "app/settings.h"
#include "media/playlist/ytdlp.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QtConcurrent/QtConcurrentTask>
#include <QCoreApplication>
#include <QDateTime>
#include <QCryptographicHash>
#include <QFileInfo>
#include <QRegularExpression>
#include <QFile>
#include <optional>
#include <algorithm>
#include <numeric>
#include <QMetaObject>

Playlist::Playlist(QObject *parent) : QAbstractItemModel(parent) {
    registerPlaylist(m_root);
    connect(&m_folderWatcher, &QFileSystemWatcher::directoryChanged, this, &Playlist::onLocalDirectoryChanged);
    m_rescanTimer.setSingleShot(true);
    m_rescanTimer.setInterval(500);
    connect(&m_rescanTimer, &QTimer::timeout, this, &Playlist::rescanChangedFolders);
    connect(&m_watcher, &QFutureWatcher<Source>::finished, this, &Playlist::onPlayFinished);
    connect(&m_watcher, &QFutureWatcher<Source>::started,  this, &Playlist::isLoadingChanged);
    connect(&m_watcher, &QFutureWatcher<Source>::finished, this, &Playlist::isLoadingChanged);
    connect(this, &Playlist::isLoadingChanged, this, [this] {
        if (auto *mpv = MpvPlayer::instance()) mpv->expect(isLoading());
    });
    // queued, since one request takes over from another with a gap between them
    connect(this, &Playlist::isLoadingChanged, this, &Playlist::settleHush, Qt::QueuedConnection);
    connect(this, &Playlist::currentItemChanged, this, &Playlist::stepsChanged);
    connect(this, &QAbstractItemModel::rowsInserted, this, &Playlist::stepsChanged);
    connect(this, &QAbstractItemModel::rowsRemoved, this, &Playlist::stepsChanged);
    connect(this, &QAbstractItemModel::rowsMoved, this, &Playlist::stepsChanged);
    connect(this, &QAbstractItemModel::modelReset, this, &Playlist::stepsChanged);

    m_prefetchTimer.setSingleShot(true);
    m_prefetchTimer.setInterval(prefetchDelayMs);
    connect(&m_prefetchTimer, &QTimer::timeout, this, &Playlist::startNextEpisodePrefetch);
    connect(&m_bgCacheWatcher, &QFutureWatcher<void>::finished, this, [this]() {
        if (std::exchange(m_bgCachePending, false)) cacheRemainingServers();
    });
    connect(&m_progressSync, &ProgressSync::remoteResumeResolved, this, [this](QString link, double seconds) {
        m_remoteAheadLink = link;
        m_remoteAheadAt = seconds;
        emit remoteResumeResolved(link, seconds);
    });
    // a prefetched pick was made under the old preference or cap
    const auto prefetchAgain = [this] {
        m_prefetchCancel.cancel();
        m_prefetch = {};
        m_previous = {};
        prefetchNextEpisode();
    };
    connect(&Settings::instance(), &Settings::preferDubChanged, this, prefetchAgain);
    connect(&Settings::instance(), &Settings::maxHeightChanged, this, prefetchAgain);
    connect(&Settings::instance(), &Settings::showExtrasChanged, this, [this, prefetchAgain] {
        prefetchAgain();
        emit stepsChanged();
    });
    m_watchFlush.setInterval(60'000);
    connect(&m_watchFlush, &QTimer::timeout, this, [this] {
        tickWatch();
        flushWatch();
    });
    if (auto *app = QCoreApplication::instance())
        connect(app, &QCoreApplication::aboutToQuit, this, [this] {
            tickWatch();
            flushWatch();
        });
}

// each play state, buffering or speed change ends a stretch, counted at its own speed
void Playlist::tickWatch() {
    if (m_watchClock.isValid() && !m_watch.link.isEmpty()) {
        // flushed every minute, so a longer stretch means a system sleep or a stall
        const double seconds = std::min(m_watchClock.elapsed() / 1000.0, 65.0);
        m_watch.seconds += seconds;
        m_watch.content += seconds * m_watchSpeed;
    }
    auto *mpv = MpvPlayer::instance();
    const bool playing = mpv && mpv->state() == MpvPlayer::Playing && !mpv->buffering();
    m_watchSpeed = mpv ? mpv->playbackSpeed() : 1.0;
    if (playing) {
        m_watchClock.start();
        if (!m_watchFlush.isActive()) m_watchFlush.start();
        return;
    }
    m_watchClock.invalidate();
    m_watchFlush.stop();
    flushWatch();
}

void Playlist::leaveCurrent(const QSharedPointer<PlaylistItem> &next) {
    const auto current = m_currentItem.toStrongRef();
    if (!current || current == next) return;
    if (auto *mpv = MpvPlayer::instance()) mpv->leaveEnding();
    saveProgress();
}

void Playlist::flushWatch() {
    if (m_watch.link.isEmpty() || (m_watch.seconds <= 0 && m_watch.skipped <= 0)) return;
    emit watchCounted(m_watch.link, m_watch.seconds, m_watch.content, m_watch.skipped);
    m_watch = {m_watch.link};
}

void Playlist::onPlayFinished() {
    m_resolving = false;
    bool handedToPlayer = false;
    const bool cancelled = m_cancel.isCancelled();
    const QString again = QStringLiteral("play");
    if (!cancelled) {
        // a server picked while its episode plays fails with nothing loading
        m_retry = [this, item = m_loadingItem.toWeakRef(), server = m_loadingItem ? QString() : m_pickedServer] {
            if (server.isEmpty()) tryPlay(item.toStrongRef());
            else pickServer(m_serverListModel.indexOfServer(server));
        };
        // a recovery goes on by itself, and so does the video a server was picked beside
        const auto aside = [this](const char *why) {
            if (m_recovering) logWarn() << "Player" << why;
            else if (!m_loadingItem) MainWindow::instance().reportWarning(QString::fromUtf8(why), tr("Servers"));
            else return false;
            return true;
        };
        try {
            auto playItem = m_watcher.result();
            if (!playItem.videos.isEmpty()) {
                openResolved(playItem);
                handedToPlayer = true;
            }
        } catch (const AppException &ex) {
            if (!aside(ex.what())) ex.report(again);
        } catch (const std::exception &ex) {
            if (!aside(ex.what())) MainWindow::instance().reportError(ex.what(), tr("Playback"), again);
        } catch (...) {
            MainWindow::instance().reportError(tr("Could not play the episode."), tr("Playback"), again);
        }
    }
    if (!handedToPlayer) {
        if (!cancelled) m_pickedServer.clear();
        if (!cancelled && !m_recovering && m_loadingItem) m_failed = m_loadingItem;
        const auto *mpv = MpvPlayer::instance();
        // a pick that fails leaves the player still opening what it was given before
        const bool opening = m_loadingGeneration && mpv && mpv->isLoading() && m_loadingGeneration == mpv->openGeneration();
        if (m_recovering && !cancelled && !m_pendingItem && m_pendingServer.name.isEmpty())
            QMetaObject::invokeMethod(this, [this]() { recoverStream({}, -1, false); }, Qt::QueuedConnection);
        else if (!m_recovering && !opening && m_pendingServer.name.isEmpty()) {
            if (m_loadingGeneration && !cancelled) keepLoadingItem();
            else setLoadingItem({});
        }
    }

    if (!m_pendingServer.name.isEmpty()) {
        const PendingServer parked = std::exchange(m_pendingServer, {});
        m_recovering = false;
        resolveServer(m_serverListModel.indexOfServer(parked.name), parked.at, parked.fraction, parked.fresh);
    } else if (m_pendingItem) {
        auto item = m_pendingItem;
        m_pendingItem.clear();
        loadItem(item);
    }
    if (!m_resolving) m_playRequested = false;
}

Playlist::~Playlist() {
    disconnect(&m_watcher, &QFutureWatcher<Source>::finished, this, nullptr);
    m_cancel.cancel();
    m_linkCheck.cancel();
    m_queueCheck.cancel();
    m_playAppend.cancel();
    m_queueAppend.cancel();
    m_bgCacheCancel.cancel();
    m_prefetchCancel.cancel();
    waitFor(m_prefetchFuture, "Playlist prefetch");
    waitFor(m_watcher,        "Playlist play");
    m_appends.waitAll("Playlist append");
    waitFor(m_bgCacheFuture,  "Playlist server cache");
}

QSharedPointer<PlaylistItem> Playlist::find(const QString &link) const {
    const auto it = m_byLink.constFind(link);
    return it != m_byLink.constEnd() ? it.value().toStrongRef() : nullptr;
}

int Playlist::append(const QSharedPointer<PlaylistItem> &playlist, const QSharedPointer<PlaylistItem> &parent) {
    // queued on purpose, so a later quick play must not drop it
    if (playlist) {
        if (const auto queued = find(playlist->link); queued && queued->season == kQuickPlaySeason) queued->season = 0;
        if (playlist->season == kQuickPlaySeason) playlist->season = 0;
    }
    return insert(INT_MAX, playlist, parent);
}

int Playlist::insert(int index, const QSharedPointer<PlaylistItem> &playlist, const QSharedPointer<PlaylistItem> &parent) {
    if (!playlist) return -1;
    auto actualParent = parent ? parent : m_root;
    if (!actualParent->isList()) return -1;

    auto existingPlaylist = find(playlist->link);
    if (existingPlaylist)
        return existingPlaylist->row();

    registerPlaylist(playlist);
    index = qBound(0, index, actualParent->count());
    beginInsertRows(indexFor(actualParent.data()), index, index);
    actualParent->insert(index, playlist);
    endInsertRows();
    return index;
}

bool Playlist::isPlaying(const QString &link) const {
    if (link.isEmpty()) return false;
    for (const auto &start : {m_currentItem.toStrongRef(), m_loadingItem})
        for (auto item = start; item; item = item->parent())
            if (item->link == link) return true;
    return false;
}

void Playlist::rekey(const QString &oldLink, const QSharedPointer<PlaylistItem> &newPlaylist) {
    auto stale = find(oldLink);
    if (!stale) return;
    auto parent = stale->parent();
    const auto listed = newPlaylist ? find(newPlaylist->link) : nullptr;
    if (newPlaylist && (!listed || listed == stale) && replace(stale->row(), newPlaylist, parent == m_root ? nullptr : parent) != -1)
        return;
    remove(indexFor(stale.data()));
}

int Playlist::replace(int index, const QSharedPointer<PlaylistItem> &playlist, const QSharedPointer<PlaylistItem> &parent) {
    if (!playlist) return -1;

    auto existingPlaylist = find(playlist->link);
    if (existingPlaylist)
        return existingPlaylist->row();

    if (parent) {
        auto existingParent = find(parent->link);
        if (existingParent && existingParent != parent) return -1;
    }
    auto actualParent = parent ? parent : m_root;
    if (!actualParent->isList()) return -1;
    if (!actualParent->isValidIndex(index)) {
        logError() << "Player" << "Invalid index:" << index << "to replace";
        return -1;
    }

    deregisterPlaylist(actualParent->at(index));
    registerPlaylist(playlist);

    auto currentItem = m_currentItem.toStrongRef();
    bool currentPlaylistReplaced = currentItem && currentItem->parent() == actualParent->at(index);
    if (currentPlaylistReplaced)
        saveProgress();

    beginRemoveRows(indexFor(actualParent.data()), index, index);
    actualParent->removeAt(index);
    endRemoveRows();
    beginInsertRows(indexFor(actualParent.data()), index, index);
    actualParent->insert(index, playlist);
    endInsertRows();

    if (currentPlaylistReplaced)
        setCurrentItem(playlist->currentItem());

    return index;
}

bool Playlist::canRemove(const PlaylistItem *item) const {
    if (!item || !item->parent()) return false;
    if (!item->isList() && !(item->type & PlaylistItem::Pasted)) return false;
    for (auto busy : {m_currentItem.toStrongRef(), m_loadingItem})
        for (; busy; busy = busy->parent())
            if (busy.data() == item) return false;
    return true;
}

void Playlist::remove(const QModelIndex &index) {
    auto *item = static_cast<PlaylistItem*>(index.internalPointer());
    if (!canRemove(item)) return;
    auto keep = item->sharedFromThis();
    auto parent = item->parent();
    const int row = item->row();

    if (item->isList())
        deregisterPlaylist(keep);

    beginRemoveRows(indexFor(parent.data()), row, row);
    parent->removeAt(row);
    endRemoveRows();

    if (parent->isEmpty() && parent != m_root) {
        if (auto grandparent = parent->parent()) {
            deregisterPlaylist(parent);
            const int parentRow = parent->row();
            beginRemoveRows(indexFor(grandparent.data()), parentRow, parentRow);
            grandparent->removeAt(parentRow);
            endRemoveRows();
        }
    }
}

int Playlist::clear() {
    m_queueAppend.cancel();
    m_queueCheck.cancel();
    m_queueCheck = CancelToken{};
    m_pendingAppends.clear();
    m_queueAsked.clear();
    emit comingChanged();
    QList<QSharedPointer<PlaylistItem>> kept;
    QList<Removed> removed;
    for (const auto &playlist : m_root->children()) {
        if (canRemove(playlist.data())) {
            // the row it would have if the shows before it went one by one, so restoring backwards fits
            removed << removal(playlist, int(kept.size()));
            deregisterPlaylist(playlist);
        } else {
            kept << playlist;
        }
    }
    if (removed.isEmpty()) return 0;
    beginResetModel();
    m_root->clear();
    for (const auto &playlist : std::as_const(kept)) m_root->append(playlist);
    endResetModel();
    m_root->setCurrentIndex(-1);

    setCurrentItem(m_currentItem.toStrongRef());
    m_removed.insert(++m_removalKey, removed);
    return int(removed.size());
}

Playlist::Removed Playlist::removal(const QSharedPointer<PlaylistItem> &item, int row) {
    Removed removed{item, item->parent(), row, {}};
    if (item->isList())
        visitListNodes(item, [&removed](const QSharedPointer<PlaylistItem> &node) { removed.queued.append({node, node->queued}); });
    return removed;
}

bool Playlist::take(const QModelIndex &index) {
    const auto *row = index.isValid() ? static_cast<PlaylistItem *>(index.internalPointer()) : nullptr;
    if (!canRemove(row)) return false;
    const auto parent = row->parent();
    QList<Removed> taken{removal(parent->at(index.row()), index.row())};
    if (parent != m_root && parent->count() == 1) taken << removal(parent, parent->row());
    remove(index);
    m_removed.insert(++m_removalKey, taken);
    return true;
}

void Playlist::restoreRemoved(int key) {
    const QList<Removed> removed = m_removed.take(key);
    for (auto it = removed.crbegin(); it != removed.crend(); ++it) {
        // if queued again since, a paste list takes back the links it lacks
        if (const auto existing = it->item->isList() ? find(it->item->link) : nullptr) {
            const auto links = it->item->children();
            for (const auto &child : links) {
                if (!(child->type & PlaylistItem::Pasted) || existing->indexOf(child->link) >= 0) continue;
                // out of the old list first, which orphans its rows as it goes
                it->item->removeOne(child);
                insert(existing->count(), child, existing);
            }
            continue;
        }
        auto parent = it->parent == m_root ? m_root : find(it->parent->link);
        if (!parent) {
            insert(m_root->count(), it->parent);
            parent = it->parent;
        }
        if (!it->item->isList() && parent->indexOf(it->item->link) >= 0) continue;
        // insert keeps the current item's row, so nothing is told the current item changed
        insert(it->row, it->item, parent);
        for (const auto &[node, pick] : it->queued) node->queued = pick;
    }
}

bool Playlist::playShowNow(const QSharedPointer<PlaylistItem> &playlist, int episodeIndex) {
    if (!playlist || !playlist->isList()) return false;
    const bool queued = find(playlist->link) != nullptr;
    const int row = insert(0, playlist);
    if (row < 0) return false;
    if (!queued) playlist->season = kQuickPlaySeason;

    m_quickPlayPending = playlist;

    int target = episodeIndex;
    if (!playlist->isValidIndex(target))
        target = playlist->isValidIndex(playlist->currentIndex()) ? playlist->currentIndex() : 0;
    return tryPlay(playlist->at(target));
}

void Playlist::dropOtherQuickPlayRows(const QString &keepLink) {
    const auto rows = m_root->children();
    for (const auto &row : rows)
        if (row->season == kQuickPlaySeason && row->link != keepLink)
            remove(indexFor(row.data()));
}

static QSharedPointer<PlaylistItem> startItem(const QSharedPointer<PlaylistItem> &list) {
    if (!list || !list->isList()) return list;
    const auto start = list->resumeItem(Settings::instance().watchedFraction());
    return start ? start : list;
}

QString Playlist::playablePatterns() const { return LocalMedia::playablePatterns(); }

bool Playlist::playAt(int index) {
    if (m_root->isEmpty()) return false;
    auto playlist = m_root->at(index);
    if (!playlist) return false;
    return tryPlay(startItem(playlist));
}

// Next steps from a loading episode, or after Stop from the stopped one
QSharedPointer<PlaylistItem> Playlist::stepOrigin() const {
    if (m_pendingItem && !m_pendingItem->isList()) return m_pendingItem;
    if (m_loadingItem && !m_loadingItem->isList()) return m_loadingItem;
    if (const auto current = m_currentItem.toStrongRef()) return current;
    const auto stopped = m_stoppedItem.toStrongRef();
    const auto list = stopped ? stopped->parent() : nullptr;
    return list && list->indexOf(stopped) >= 0 && find(list->link) == list ? stopped : nullptr;
}

bool Playlist::resumeStopped() {
    if (m_currentItem.toStrongRef() || m_loadingItem) return false;
    const auto stopped = stepOrigin();
    return stopped && tryPlay(stopped);
}

QSharedPointer<PlaylistItem> Playlist::beside(const PlaylistItem &item, int offset) {
    const PlaylistItem *from = &item;
    for (auto list = from->parent(); list; list = list->parent()) {
        if (const auto next = list->at(list->stepRow(from->row(), offset))) return next;
        from = list.data();
    }
    return {};
}

bool Playlist::canStep(int offset) const {
    const auto current = stepOrigin();
    return current ? !beside(*current, offset).isNull() : !m_root->isEmpty();
}

QString Playlist::crossingName(int offset) const {
    const auto current = stepOrigin();
    const auto next = current ? beside(*current, offset) : nullptr;
    return next && next->isList() ? next->name : QString();
}

void Playlist::moveRoot(int from, int to) {
    if (!m_root->isValidIndex(from) || !m_root->isValidIndex(to) || from == to) return;
    beginMoveRows(QModelIndex(), from, from, QModelIndex(), to > from ? to + 1 : to);
    m_root->move(from, to);
    endMoveRows();
}

void Playlist::stepItem(int offset) {
    dropAsked();
    auto currentItem = stepOrigin();
    if (!currentItem) {
        loadItem(startItem(m_root->at(0)));
        return;
    }
    loadItem(startItem(beside(*currentItem, offset)));
}

void Playlist::stepPlaylist(int offset) {
    dropAsked();
    auto currentItem = stepOrigin();
    if (!currentItem || !currentItem->parent()) {
        loadItem(startItem(m_root->at(0)));
        return;
    }
    if (const auto next = beside(*currentItem->parent(), offset)) loadItem(startItem(next));
}

void Playlist::loadIndex(const QModelIndex &index) {
    auto item = static_cast<PlaylistItem*>(index.internalPointer());
    if (!item) return;
    dropAsked();
    auto *mpv = MpvPlayer::instance();
    if (item->isList()) {
        if (mpv) mpv->pause();
        loadItem(startItem(item->sharedFromThis()));
        return;
    }
    if (mpv && !m_loadingItem && mpv->state() != MpvPlayer::Stopped && m_currentItem.toStrongRef().data() == item) {
        mpv->play();
        return;
    }
    if (mpv) mpv->pause();
    auto playlist = item->parent();
    if (playlist) loadItem(playlist->at(item->row()));
}

void Playlist::reload() {
    auto item = m_loadingItem ? m_loadingItem : m_currentItem.toStrongRef();
    if (!item || item->isList()) return;
    dropAsked();
    auto *mpv = MpvPlayer::instance();
    const bool playing = mpv && !m_loadingItem && mpv->preciseDuration() > 0;
    if (playing && m_remoteAheadLink == item->link && m_remoteAheadAt > mpv->preciseTime() + 5) {
        mpv->seek(std::exchange(m_remoteAheadAt, -1), true, false, false);
        m_remoteAheadLink.clear();
        return;
    }
    m_recovery = Recovery{item->link};
    m_recovery.at = playing ? mpv->preciseTime() : -1;
    m_recovery.fraction = playing ? -1 : resumePoint(*item);
    m_recovery.reextracted = true;
    m_recovering = false;
    logInfo() << "Player" << "Reloading" << item->displayName.simplified() << "from"
              << (playing ? QString::number(m_recovery.at, 'f', 1) + "s"
                          : QString::number(m_recovery.fraction * 100, 'f', 1) + "%");

    const QString server = m_serversFor == item->link ? m_serverListModel.currentName() : QString();
    if ((item->type & PlaylistItem::Online) && !server.isEmpty()) {
        forgetSource(server);
        setLoadingItem(item);
        resolveServer(m_serverListModel.currentIndex(), m_recovery.at, m_recovery.fraction, true);
        return;
    }
    m_resume = {item->link, m_recovery.at, m_recovery.fraction};
    loadItem(item);
}

void Playlist::pickServer(int index) {
    // the list is still the last episode's while the next one resolves
    const auto item = failedHasServers() ? m_failed.toStrongRef() : stepOrigin();
    if (!m_serverListModel.isValidIndex(index) || !item || m_serversFor != item->link) return;
    const auto *mpv = MpvPlayer::instance();
    const bool playing = mpv && !m_loadingItem && m_currentItem.toStrongRef() == item && mpv->preciseDuration() > 0;
    const bool stuck = playing && (mpv->buffering() || (m_recovery.link == item->link && m_recovery.loadedMs < 0));
    if (playing && !stuck && !m_resolving && index == m_serverListModel.currentIndex()) return;
    const VideoServer server = m_serverListModel.at(index);
    dropAsked();
    m_pickedServer = server.name;
    const auto &servers = m_serverListModel.servers();
    const auto offers = [&servers](VideoServer::Translation t) {
        return std::any_of(servers.cbegin(), servers.cend(), [t](const VideoServer &s) { return s.translation == t; });
    };
    if (server.translation != VideoServer::Unknown && offers(VideoServer::Sub) && offers(VideoServer::Dub))
        Settings::instance().setPreferDub(server.translation == VideoServer::Dub);

    m_recovering = false;
    if (std::exchange(m_failed, {})) {
        m_playRequested = true;
        m_serversTried = 0;
    }
    // one still opening, failed or stopped starts from its saved place
    if (!playing) setLoadingItem(item);
    resolveServer(index, playing ? mpv->preciseTime() : -1, playing ? -1 : resumePoint(*item), false);
}

void Playlist::keepPick(const QString &name) {
    if (name.isEmpty() || name != m_pickedServer) return;
    m_pickedServer.clear();
    m_serverListModel.setPreferredServer(m_serverListModel.indexOfServer(name));
    // the next episode's was looked for with the server before
    if (m_prefetchFuture.isRunning() || (m_prefetch.valid && m_prefetch.chosen != name)) {
        m_prefetchCancel.cancel();
        m_prefetch = {};
        prefetchNextEpisode();
    }
}

void Playlist::resolveServer(int index, double at, double fraction, bool fresh) {
    if (m_resolving) {
        if (m_serverListModel.isValidIndex(index)) m_pendingServer = {m_serverListModel.at(index).name, at, fraction, fresh};
        m_pendingItem.clear();
        m_cancel.cancel();
        return;
    }
    if (!m_serverListModel.isValidIndex(index)) return;
    VideoServer server = m_serverListModel.at(index);
    Provider *provider = m_serverListModel.provider();
    if (!provider) return;

    logInfo() << "Player" << "Switching to" << server.name;

    if (const auto *cached = fresh ? nullptr : m_serverListModel.cachedSource(server.name)) {
        Source playItem = *cached;
        if (!playItem.videos.isEmpty())
            Cloudflare::applyClearanceHeaders(playItem.videos.first().url, playItem.headers);
        if (const auto target = m_loadingItem ? m_loadingItem : m_currentItem.toStrongRef())
            m_resume = {target->link, at, fraction};
        m_serverListModel.setCurrentIndex(index);
        openResolved(playItem);
        keepPick(server.name);
        logInfo() << "Player" << "Loaded" << server.name << "(cached)";
        return;
    }

    m_cancel = CancelToken{};
    const bool picked = server.name == m_pickedServer;
    // asked for by a pick or a Reload, not by a recovery
    const bool asked = !m_recovering;
    const int maxHeight = Settings::instance().maxHeight();
    m_resolving = true;
    m_watcher.setFuture(QtConcurrent::run([this, server, provider, at, fraction, picked, asked, maxHeight, cancel = m_cancel]() {
        Client client(cancel);
        Source playItem = provider->extractSource(&client, server);
        playItem.keepTrustedTracks();
        const auto verdict = ServerSelector::bestPlayable(&client, playItem, maxHeight, server.name);
        if (verdict != ServerSelector::Playability::Playable && verdict != ServerSelector::Playability::Holed && !client.isCancelled()) {
            if (verdict == ServerSelector::Playability::Broken) {
                playItem.clear();
                logWarn() << "Player" << server.name << "is broken";
                QMetaObject::invokeMethod(this, [this, name = server.name, cancel]() {
                    if (!cancel.isCancelled()) m_serverListModel.markBroken(name);
                }, Qt::QueuedConnection);
            } else if (picked) {
                // a server picked by hand gets its chance when the probe only timed out
                logWarn() << "Player" << server.name << "did not answer - trying it as picked";
            } else {
                playItem.clear();
                logWarn() << "Player" << server.name << "did not answer - left unchecked";
            }
        }
        if (playItem.videos.isEmpty()) {
            logWarn() << "Player" << QString("Failed to load server %1").arg(server.name);
            if (asked && !cancel.isCancelled())
                QMetaObject::invokeMethod(this, [this, name = server.name, cancel]() {
                    if (cancel.isCancelled()) return;
                    // a pick that failed is no preference, should recovery land on it later
                    if (m_pickedServer == name) m_pickedServer.clear();
                    MainWindow::instance().reportWarning(tr("Could not load %1. Pick another server.").arg(name),
                                                         tr("Servers"));
                }, Qt::QueuedConnection);
            return playItem;
        }
        playItem.startSeconds = at > 0 ? at : 0;
        playItem.progress = at > 0 ? 0 : qMax(0.0, fraction);
        QMetaObject::invokeMethod(this, [this, serverName = server.name, playItem, cancel]() {
            if (cancel.isCancelled()) return;
            m_serverListModel.cacheSource(serverName, playItem);
            m_serverListModel.setCurrentServer(serverName);
            keepPick(serverName);
            logInfo() << "Player" << "Loaded" << serverName;
        }, Qt::QueuedConnection);
        return playItem;
    }));
    emit isLoadingChanged();
}

static bool moveToAnotherHost(Source &info) {
    bool moved = false;
    const auto rotate = [&moved](Track &track) {
        if (track.alternates.isEmpty()) return;
        track.alternates.append(track.url);
        track.url = track.alternates.takeFirst();
        moved = true;
    };
    for (Video &video : info.videos) rotate(video);
    for (Track &audio : info.audios) rotate(audio);
    return moved;
}

void Playlist::forgetSource(const QString &server) {
    if (const Source *cached = m_serverListModel.cachedSource(server)) ServerSelector::forget(*cached);
    ServerSelector::forget(m_openedInfo);
    m_serverListModel.dropSource(server);
}

void Playlist::reopen(const QSharedPointer<PlaylistItem> &item, Source info) {
    setLoadingItem(item);
    m_resume = {item->link, m_recovery.at, m_recovery.fraction};
    openResolved(info);
}

void Playlist::recoverStream(const QString &reason, double at, bool fromPlayer) {
    if (m_resolving) return;
    auto item = m_loadingItem ? m_loadingItem : m_currentItem.toStrongRef();
    if (!item || item->isList() || item->preview) {
        m_recovering = false;
        if (!item || !item->preview) return;
        setLoadingItem({});
        MainWindow::instance().reportWarning(tr("Could not play the episode."), tr("Playback"));
        return;
    }

    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    // from the last load, so slow failures keep the tried list; a given-up round starts over
    if (m_recovery.link != item->link || m_recovery.loadedMs < 0
        || (m_recovery.loadedMs > 0 && now - m_recovery.loadedMs > healthyMs)) {
        m_recovery = Recovery{item->link};
        m_recovery.at = m_openedInfo.startSeconds > 0 ? m_openedInfo.startSeconds : -1;
        m_recovery.fraction = m_openedInfo.startSeconds > 0 ? -1 : m_openedInfo.progress;
    }
    m_recovery.loadedMs = 0;
    if (!reason.isEmpty()) m_recovery.reason = reason;
    if (at > 1) {
        m_recovery.at = at;
        m_recovery.fraction = -1;
    }
    m_recovering = true;

    const QString label = item->displayName.simplified();
    const QString why = m_recovery.reason.isEmpty() ? QStringLiteral("reloaded") : m_recovery.reason;
    const bool online = item->type & PlaylistItem::Online;
    const QString server = online && m_serversFor == item->link ? m_serverListModel.currentName() : QString();

    if (fromPlayer && m_recovery.hostMoves < kMaxHostMoves && moveToAnotherHost(m_openedInfo)) {
        ++m_recovery.hostMoves;
        logWarn() << "Player" << label << "failed (" + why + "); trying another host";
        if (!server.isEmpty()) m_serverListModel.cacheSource(server, m_openedInfo);
        reopen(item, m_openedInfo);
        return;
    }
    if (fromPlayer && !m_recovery.reextracted) {
        m_recovery.reextracted = true;
        if (!server.isEmpty()) {
            logWarn() << "Player" << label << "failed (" + why + "); asking" << server << "again";
            forgetSource(server);
            resolveServer(m_serverListModel.currentIndex(), m_recovery.at, m_recovery.fraction, true);
        } else if (!online) {
            logWarn() << "Player" << label << "failed (" + why + "); opening it again";
            reopen(item, m_openedInfo);
        } else {
            m_streamInstead = item->link;
            m_resume = {item->link, m_recovery.at, m_recovery.fraction};
            setLoadingItem({});
            m_recovering = false;
            loadItem(item);
        }
        return;
    }
    if (!server.isEmpty()) {
        m_recovery.triedServers.insert(server);
        forgetSource(server);
        // the same audio's other servers first, as the list puts every Sub above the Dubs
        const auto translation = m_serverListModel.at(m_serverListModel.currentIndex()).translation;
        QList<int> rows(m_serverListModel.count());
        std::iota(rows.begin(), rows.end(), 0);
        std::ranges::stable_partition(rows, [&](int row) { return m_serverListModel.at(row).translation == translation; });
        for (const int i : std::as_const(rows)) {
            const QString name = m_serverListModel.at(i).name;
            if (m_recovery.triedServers.contains(name)) continue;
            m_recovery.triedServers.insert(name);
            logWarn() << "Player" << label << "failed (" + why + "); switching to" << name;
            if (auto *mpv = MpvPlayer::instance()) mpv->showText(tr("%1 stopped. Trying %2…").arg(server, name), QStringLiteral("layers"));
            resolveServer(i, m_recovery.at, m_recovery.fraction, false);
            return;
        }
    }

    m_recovering = false;
    logError() << "Player" << label << "could not be recovered:" << why;
    if (m_loadingItem) keepLoadingItem();
    // one still playing what it holds counts as loaded now
    if (auto *mpv = MpvPlayer::instance(); mpv && mpv->progressing()) { m_recovery.loadedMs = now; return; }
    m_recovery.loadedMs = -1;
    m_retry = [this] { this->reload(); };
    const auto list = item->parent();
    MainWindow::instance().reportError(m_recovery.reason.isEmpty() ? tr("Every server was tried.")
                                                                   : tr("Playback stopped: %1. Every server was tried.").arg(m_recovery.reason),
                                       list && !list->name.isEmpty() ? list->name + " · " + label : label, QStringLiteral("play"));
}

// current, so Reload and a server pick try it again; nothing played, so the show's place stays
void Playlist::keepLoadingItem() {
    const auto item = m_loadingItem;
    setLoadingItem({});
    const auto list = item->parent();
    const int place = list ? list->placeIndex() : -1;
    if (m_currentItem != item) m_playPrivate = m_private;
    setCurrentItem(item);
    if (list && place >= 0) list->keepPlace(place);
}

void Playlist::tellFinished() {
    const auto item = m_currentItem.toStrongRef();
    // what follows the current one, not the one already loading
    if (!item || item == m_finishedTold || item->preview || item->extra || item->markedUnwatched || m_playPrivate
        || !m_currentCompleted || upNext()) return;
    m_finishedTold = item;
    tickWatch();
    flushWatch();
    emit showFinished(countedAs(item).link);
}

void Playlist::stop() {
    saveProgress(true);
    keepFrame();
    tellFinished();
    m_held = false;
    cancel();
    if (auto *mpv = MpvPlayer::instance()) mpv->stop();
    if (const auto current = m_currentItem.toStrongRef()) m_stoppedItem = current;
    const QString watched = watchedFile();
    setCurrentItem({});
    if (!watched.isEmpty()) emit watchedFileLeft(watched);
    // counted now under its show, which a migration may move before mpv reports the stop
    tickWatch();
    flushWatch();
    m_watch = {};
    m_watchClock.invalidate();
    m_watchFlush.stop();
}

void Playlist::dropAsked() {
    m_linkCheck.cancel();
    m_playAppend.cancel();
    if (m_checking.isEmpty() && m_appendAsked.isEmpty() && m_awaited.isEmpty()) {
        // no next step of what was hushed, but a request of its own
        m_openPaused = false;
        return;
    }
    m_checking.clear();
    m_appendAsked.clear();
    m_awaited.clear();
    emit isLoadingChanged();
}

void Playlist::dropLoading() {
    for (const auto &item : {m_pendingItem, m_loadingItem})
        if (item) m_subtitlesFor.remove(item->link);
    // what was clicked during the load would start once it ends
    m_pendingItem.clear();
    m_pendingServer = {};
    m_recovering = false;
    if (m_resolving) m_cancel.cancel();
    if (auto *mpv = MpvPlayer::instance(); mpv && mpv->isLoading()) {
        mpv->stop();
        setLoadingItem({});
    }
    m_failed.clear();
}

void Playlist::cancel() {
    dropAsked();
    dropLoading();
    if (auto *mpv = MpvPlayer::instance(); mpv && m_held) mpv->play();
    emit isLoadingChanged();
}

// the list may hold the servers of the one that failed
void Playlist::takeBackServers() {
    const auto current = m_currentItem.toStrongRef();
    if (!current || m_serversFor == current->link) return;
    if (m_previous.itemLink == current->link) {
        Prefetch own = std::exchange(m_previous, {});
        applyServers(own.itemLink, own.servers, own.provider, own.chosen, std::move(own.sources));
    } else {
        m_serverListModel.clear();
        m_serversFor.clear();
    }
}

void Playlist::hush() {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    mpv->pause();
    m_openPaused = isLoading() || mpv->isLoading();
}

// what was to open paused did not come
void Playlist::settleHush() {
    const auto *mpv = MpvPlayer::instance();
    if (!isLoading() && !(mpv && mpv->isLoading())) m_openPaused = false;
}

void Playlist::cacheRemainingServers() {
    if (m_bgCacheFuture.isRunning()) { m_bgCachePending = true; return; }
    Provider *provider = m_serverListModel.provider();
    if (!provider) return;

    QList<VideoServer> toCheck;
    for (int i = 0; i < m_serverListModel.count(); ++i) {
        const auto &server = m_serverListModel.at(i);
        if (!m_serverListModel.cachedSource(server.name))
            toCheck.append(server);
    }
    if (toCheck.isEmpty()) return;

    // a fresh token, not reset(), which would write old probes into the new list
    m_bgCacheCancel = CancelToken{};
    const int maxHeight = Settings::instance().maxHeight();
    m_bgCacheFuture = QtConcurrent::run([this, toCheck, provider, maxHeight, cancel = m_bgCacheCancel]() {
        for (const VideoServer &server : toCheck) {
            if (cancel.isCancelled()) return;
            auto verdict = ServerSelector::Playability::Unknown;
            Source source;
            try {
                Client client(cancel);
                source = provider->extractSource(&client, server);
                source.keepTrustedTracks();
                if (!cancel.isCancelled())
                    verdict = ServerSelector::bestPlayable(&client, source, maxHeight, server.name, ServerSelector::Background);
            } catch (const std::exception &e) {
                logWarn() << "Player" << server.name << "background cache failed:" << e.what();
            }
            if (cancel.isCancelled()) return;
            QMetaObject::invokeMethod(this, [this, name = server.name, source = std::move(source), verdict, cancel]() mutable {
                if (cancel.isCancelled()) return;
                if (verdict == ServerSelector::Playability::Broken)
                    m_serverListModel.markBroken(name);
                else if (verdict != ServerSelector::Playability::Unknown)
                    m_serverListModel.cacheSource(name, std::move(source));
            }, Qt::QueuedConnection);
        }
    });
    m_bgCacheWatcher.setFuture(m_bgCacheFuture);
}

static QVariantMap askedOf(const ShowData &show) {
    return {{QStringLiteral("provider"), show.provider ? show.provider->name() : QString()}, {QStringLiteral("title"), show.title},
            {QStringLiteral("link"), show.link}, {QStringLiteral("cover"), show.coverUrl}};
}

void Playlist::appendShow(const ShowData &show, QSharedPointer<PlaylistItem> cached, const ShowData::WatchState &watch,
                          bool play, bool namedEpisode) {
    if (!play && m_queueLoading) {
        m_pendingAppends.append({show, watch, namedEpisode});
        emit comingChanged();
        return;
    }
    if (!cached) cached = find(show.link);

    const bool replace = play && show.provider && show.provider->playsDirectly(show.link);
    auto commit = [this, replace, namedEpisode](QSharedPointer<PlaylistItem> pl, const ShowData::WatchState &state,
                                                bool doPlay) {
        const auto listed = find(pl->link);
        const auto began = listed ? listed->startsAt(Settings::instance().watchedFraction()) : nullptr;
        if (listed && listed != pl) {
            if (pl->currentIndex() >= 0) listed->setCurrentIndex(pl->currentIndex());
            pl = listed;
        }
        if (m_episodeResume) m_episodeResume(pl);
        int last = state.lastWatchedRow(*pl);
        // a saved place past the end means the site dropped episodes since
        const bool gone = last >= pl->count();
        if (gone) {
            if (namedEpisode) {
                if (doPlay) dropAsked();
                MainWindow::instance().reportError(tr("That episode does not exist."), tr("Playback"));
                return;
            }
            last = int(pl->count()) - 1;
        }
        // queued into the list that plays, it leaves that where it is
        if (last >= 0 && (doPlay || !isPlaying(pl->link))) {
            pl->setCurrentIndex(last);
            // the episode's own progress goes first, as a look back leaves the show's at 100%
            if (auto item = pl->currentItem(); item && state.progress > 0 && !gone && item->progress() <= 0)
                item->setProgress(state.progress);
        }
        int idx = append(pl);
        if (!doPlay) emit queued(pl->name, listed && (!namedEpisode || began == pl->startsAt(Settings::instance().watchedFraction())));
        if (doPlay && replace) m_replacePending = pl;
        // a named episode plays even if watched; a show resumes at its next unwatched one
        if (doPlay && namedEpisode && last >= 0) tryPlay(pl->at(last));
        else if (doPlay) playAt(idx);
    };

    if (cached) { commit(cached, watch, play); return; }

    const CancelToken cancel;
    if (play) {
        dropAsked();
        dropLoading();
        m_playAppend = cancel;
        m_appendAsked = askedOf(show);
    } else {
        m_queueAppend = cancel;
        m_queueLoading = true;
        m_queueAsked = askedOf(show);
        emit comingChanged();
        emit queueing(show.title.isEmpty() ? show.link : show.title);
    }
    auto load = m_appends.add(QtConcurrent::run([this, show, watch, play, namedEpisode, commit, cancel]() {
        Client client(cancel);
        ShowData loaded = show;
        const QString site = show.provider->name();
        QString failure;
        try {
            show.provider->loadShow(&client, loaded);
            if (!loaded.playlist() || loaded.playlist()->isEmpty()) failure = client.lastError();
        } catch (const std::exception &e) {
            failure = QString::fromUtf8(e.what());
        }
        if (cancel.isCancelled()) return;
        auto playlist = loaded.playlist();
        if (!playlist || playlist->isEmpty()) {
            const QString name = show.title.isEmpty() ? show.link : show.title;
            logWarn() << "Sources" << "could not load" << name << failure;
            const QString message = failure.isEmpty() ? tr("%1 has no episodes for %2.").arg(site, name)
                                                      : tr("%1 could not load %2.\n\n%3").arg(site, name, failure);
            QMetaObject::invokeMethod(this, [this, message, show, watch, play, namedEpisode, cancel] {
                if (cancel.isCancelled()) return;
                if (!play) {
                    MainWindow::instance().reportWarning(message, tr("Could not load show"));
                    return;
                }
                giveUp(message, tr("Could not load show"), [this, show, watch, namedEpisode] { appendShow(show, {}, watch, true, namedEpisode); });
            }, Qt::QueuedConnection);
            return;
        }
        QMetaObject::invokeMethod(this, [this, asked = show.link, playlist, loaded, site, watch, play, namedEpisode, commit, cancel]() {
            if (cancel.isCancelled()) return;
            const ShowData::WatchState saved = m_relink && loaded.link != asked ? m_relink(asked, loaded.link) : watch;
            emit metadataLoaded(loaded.link, loaded.title, loaded.coverUrl, site, playlist->episodeCount(),
                                loaded.type, loaded.airs(QDate::currentDate()) ? 0 : loaded.ended());
            commit(playlist, namedEpisode ? watch : saved, play);
        }, Qt::QueuedConnection);
    }));
    if (play) {
        goToPlayer();
        emit isLoadingChanged();
        return;
    }
    load.then(this, [this] {
        m_queueLoading = false;
        m_queueAsked.clear();
        // an already listed show commits at once without a load, so take the next one too
        while (!m_queueLoading && !m_pendingAppends.isEmpty()) {
            const PendingAppend next = m_pendingAppends.takeFirst();
            appendShow(next.show, {}, next.watch, false, next.namedEpisode);
        }
        emit comingChanged();
    });
}

Playlist::Counted Playlist::countedAs(const QSharedPointer<PlaylistItem> &item) const {
    if (!item) return {};
    if (m_countedAs.itemLink != item->link) {
        const auto list = item->parent();
        const Counted own{item->link, list ? list->link : QString(), item->link, item->row(), item->number, item->extra};
        return list && list->isLocalDir() && m_keptLookup ? countedAs(own, m_keptLookup(item->link)) : own;
    }
    // a reload of the show can move the episode's row
    Counted counted = m_countedAs;
    if (const auto show = find(counted.link))
        if (const int row = show->indexOf(counted.episodeLink); row >= 0) counted.row = row;
    return counted;
}

// one whose episode the site dropped counts as any file of its folder
Playlist::Counted Playlist::countedAs(const Counted &own, const KeptEpisode &kept) const {
    int row = kept.valid ? kept.episodeIndex : -1;
    if (const auto show = kept.valid ? find(kept.showLink) : nullptr)
        if (const int at = show->indexOf(kept.episodeLink); at >= 0) row = at;
    return row < 0 ? own : Counted{own.itemLink, kept.showLink, kept.episodeLink, row, kept.number, kept.extra};
}

QString Playlist::fileOf(const PlaylistItem &item, const PlaylistItem &list) const {
    return list.isLocalDir() ? item.link : m_downloaded.itemLink == item.link ? m_downloaded.file : QString();
}

// downloads report as local files, in any list
void Playlist::reportLocalProgress(const PlaylistItem &item, const PlaylistItem &list, double progress) const {
    if (const QString file = fileOf(item, list); !file.isEmpty())
        emit localProgressUpdated(file, list.isLocalDir() ? list.link : QFileInfo(file).absolutePath(), progress);
}

bool Playlist::playDownloaded(const QSharedPointer<PlaylistItem> &item, const QString &file) {
    if (m_resolving) {
        m_pendingItem = item;
        m_pendingServer = {};
        m_cancel.cancel();
        return false;
    }
    m_downloadFor = {item->link, file};
    m_cancel = CancelToken{};
    m_pendingItem.clear();
    m_pendingServer = {};
    m_recovering = false;
    m_bgCacheCancel.cancel();
    leaveCurrent(item);
    m_serverListModel.clear();
    m_serversFor.clear();
    setLoadingItem(item);
    ensureMpvProgressConnection();
    Source source = localSource(file);
    source.progress = resumePoint(*item);
    logInfo() << "Player" << "Playing the download of" << item->displayName.simplified();
    openResolved(source);
    return true;
}

void Playlist::queueDownloaded(const QString &path) {
    if (const KeptEpisode kept = m_keptLookup ? m_keptLookup(path) : KeptEpisode{}; kept.valid) {
        if (const auto show = find(kept.showLink)) {
            if (const int row = show->indexOf(kept.episodeLink); row >= 0 && canRemove(show.data())) {
                // a pick, as Queue in Details makes one; the show's place moves only once it plays
                const auto episode = show->at(row);
                const bool already = show->queued == episode;
                show->queued = episode;
                refreshPath(episode.data());
                emit queued(episode->displayName.simplified(), already);
                return;
            }
        }
    }
    openUrl(QUrl::fromLocalFile(path), false);
}

QString Playlist::playingList() const {
    const auto current = m_currentItem.toStrongRef();
    const auto list = current ? current->parent() : nullptr;
    return list ? list->link : QString();
}

QSharedPointer<PlaylistItem> Playlist::mergeEpisodes(QSharedPointer<PlaylistItem> list,
                                                     const QSharedPointer<PlaylistItem> &fresh) {
    // a site that answers no episodes empties no list
    if (!fresh || fresh->isEmpty()) return list;
    const auto queued = find(fresh->link);
    if (queued) list = queued;
    if (!list || list == fresh) return fresh;
    if (!fresh->spoken.isEmpty()) list->spoken = fresh->spoken;
    if (!fresh->native.isEmpty()) list->native = fresh->native;
    if (fresh->year > 0) list->year = fresh->year;
    if (fresh->kind > 0) list->kind = fresh->kind;
    const bool inTree = queued != nullptr;
    const QModelIndex parent = inTree ? indexFor(list.data()) : QModelIndex();

    QSet<QString> freshLinks;
    for (const auto &item : fresh->children()) freshLinks.insert(item->link);
    const auto current = m_currentItem.toStrongRef();
    int removed = 0, added = 0;
    for (int i = list->count() - 1; i >= 0; --i) {
        const auto item = list->at(i);
        if (item->isList() || freshLinks.contains(item->link) || item == current || item == m_loadingItem) continue;
        if (inTree) beginRemoveRows(parent, i, i);
        list->removeAt(i);
        if (inTree) endRemoveRows();
        ++removed;
    }

    const auto items = fresh->children();
    fresh->clear();
    int at = 0;
    for (const auto &item : items) {
        // the row playing stays in its place after the site dropped it
        while (at < list->count() && !freshLinks.contains(list->at(at)->link)) ++at;
        int from = at;
        while (from < list->count() && list->at(from)->link != item->link) ++from;
        if (from == list->count()) {
            if (inTree) beginInsertRows(parent, at, at);
            list->insert(at, item);
            if (inTree) endInsertRows();
            ++added;
        } else {
            list->at(from)->describeAs(*item);
            if (from > at) {
                if (inTree) beginMoveRows(parent, from, from, parent, at);
                list->move(from, at);
                if (inTree) endMoveRows();
            }
        }
        ++at;
    }
    if (inTree) emit dataChanged(index(0, 0, parent), index(list->count() - 1, 0, parent));
    if (added || removed)
        logInfo() << "Library" << list->name << "gained" << added << "and lost" << removed << "episode(s)";
    return list;
}

void Playlist::setCurrentItem(const QSharedPointer<PlaylistItem> &item) {
    const auto previous = m_currentItem.toStrongRef();
    if (const auto list = m_playingList.toStrongRef()) list->playing = false;
    m_playingList = item && !item->isList() ? item->parent() : nullptr;
    if (const auto list = m_playingList.toStrongRef()) list->playing = true;
    if (!item || item->isList()) {
        m_currentItem = QWeakPointer<PlaylistItem>();
        refreshPath(previous.data());
        emit currentItemChanged(QModelIndex());
        if (item && item->isList())
            logWarn() << "Player" << "Cannot set current item to a list" << item->link;
        return;
    }
    m_currentItem = item;
    m_stoppedItem.clear();
    // a reload, server switch or recovery sets the same item again and counts nothing twice
    if (previous != item) {
        m_finishedTold.clear();
        m_currentCompleted = false;
        item->markedWatched = item->markedUnwatched = false;
    }
    m_lastProgressSaveMs = QDateTime::currentMSecsSinceEpoch();
    ensureMpvProgressConnection();

    // a file still opening was told whose it is, and loads its picks by that
    if (!m_loadingGeneration) tellPlayer(*item);

    int row = item->row();
    auto parent = item->parent();
    while (parent) {
        parent->setCurrentIndex(row);
        row = parent->row();
        parent = parent->parent();
    }
    if (previous != item) refreshPath(previous.data());
    refreshPath(item.data());
    emit currentItemChanged(indexFor(item.data()));
}

void Playlist::setLoadingItem(const QSharedPointer<PlaylistItem> &item) {
    if (m_loadingItem == item) return;
    m_loadingGeneration = 0;
    const auto previous = std::exchange(m_loadingItem, item);
    refreshPath(previous.data());
    refreshPath(item.data());
    emit stepsChanged();
    emit askedChanged();
}

void Playlist::refreshPath(const PlaylistItem *item) {
    for (auto list = item ? item->parent() : nullptr; list; list = list->parent()) {
        if (list->isEmpty()) continue;
        const QModelIndex parent = indexFor(list.data());
        emit dataChanged(index(0, 0, parent), index(list->count() - 1, 0, parent),
                         {IsCurrentIndexRole, IsDeletableRole, IsWatchedRole, ProgressRole, IsLoadingRole});
    }
}

// a look back watched past the mark takes the place back, unwatching the rows after it
void Playlist::reportProgress(const QSharedPointer<PlaylistItem> &item, const Counted &counted, double progress,
                              double duration) {
    const auto list = item->parent();
    const int place = list ? list->placeIndex() : -1;
    emit progressUpdated(counted.link, counted.row, progress, duration, counted.extra);
    if (list && list->placeIndex() != place) refreshPath(item.data());
}

QSharedPointer<PlaylistItem> Playlist::episodeAt(const QModelIndex &index) const {
    if (!index.isValid()) return m_loadingItem ? nullptr : m_currentItem.toStrongRef();
    const auto *item = static_cast<PlaylistItem *>(index.internalPointer());
    const auto list = item->isList() ? nullptr : item->parent();
    return list ? list->at(item->row()) : nullptr;
}

void Playlist::markFile(const QString &folder, const QString &file, double mark) {
    const auto list = find(folder);
    const auto item = list ? list->at(list->indexOf(file)) : nullptr;
    if (!item) return;
    item->setMark(mark);
    item->markedWatched = mark >= 1;
    item->markedUnwatched = mark <= 0;
    reportLocalProgress(*item, *list, item->mark());
    refreshPath(item.data());
}

double Playlist::fileMark(const QString &folder, const QString &file) const {
    const auto list = find(folder);
    const auto item = list ? list->at(list->indexOf(file)) : nullptr;
    return item ? item->mark() : 0;
}

static double playedFraction(const MpvPlayer &mpv, const PlaylistItem &item) {
    const double duration = mpv.preciseDuration();
    if (duration <= 0) return 0;
    if (item.markedWatched) return 1;
    const double played = mpv.endSkipped() ? 1.0 : qBound(0.0, mpv.preciseTime() / duration, 1.0);
    return item.markedUnwatched && played >= Settings::instance().watchedFraction() ? 0 : played;
}

void Playlist::setPrivateViewing(bool on) {
    if (m_private == on) return;
    if (on && !m_playPrivate) {
        // what was watched until now still counts
        saveProgress(true);
        tickWatch();
        flushWatch();
        m_watch = {};
        m_playPrivate = !m_currentItem.isNull();
    }
    m_private = on;
    emit privateViewingChanged();
}

void Playlist::saveProgress(bool quiet) {
    auto currentItem = m_currentItem.toStrongRef();
    if (!currentItem || currentItem->preview || m_playPrivate || m_loadingGeneration) return;
    auto playlist = currentItem->parent();
    if (!playlist || !playlist->isList()) return;

    int row = currentItem->row();
    auto *mpv = MpvPlayer::instance();
    if (!mpv || mpv->state() == MpvPlayer::Stopped) return;

    const double duration = mpv->preciseDuration();
    const double progress = playedFraction(*mpv, *currentItem);
    // a stream just opened reads 0 until it reports its position
    if (progress <= 0) return;
    if (!quiet)
        logDebug() << "Library" << playlist->name << "saving row" << row << "at"
                   << QString::number(progress * 100, 'f', 1) + "%";

    currentItem->setProgress(progress);
    const QModelIndex shown = indexFor(currentItem.data());
    emit dataChanged(shown, shown, {ProgressRole});
    reportLocalProgress(*currentItem, *playlist, progress);
    const Counted counted = countedAs(currentItem);
    reportProgress(currentItem, counted, progress, duration);
    if (mpv->endSkipped() && !std::exchange(m_currentCompleted, true) && counted.number > 0)
        emit episodeCompleted(counted.link, int(counted.number), counted.episodeLink);
    if (duration > 0) m_progressSync.push(currentItem, mpv->preciseTime(), duration);
}

void Playlist::keepFrame(bool now) {
    const auto item = m_currentItem.toStrongRef();
    auto *mpv = MpvPlayer::instance();
    if (!item || item->preview || m_playPrivate || m_loadingGeneration || !mpv || !Settings::instance().keepHistory()) return;
    const double progress = playedFraction(*mpv, *item);
    if (progress > 0.01 && progress < Settings::instance().watchedFraction()) mpv->takeFrame(countedAs(item).link, now);
}

static void openSubtitles(const QList<QUrl> &urls);

void Playlist::ensureMpvProgressConnection() {
    auto *mpv = MpvPlayer::instance();
    // a reload of the QML makes a new player
    if (!mpv || std::exchange(m_heard, mpv) == mpv) return;
    connect(mpv, &MpvPlayer::isLoadingChanged, this, &Playlist::settleHush, Qt::QueuedConnection);
    connect(mpv, &MpvPlayer::fileLoaded, this, [this, mpv]() {
        if (std::exchange(m_openPaused, false)) mpv->pause();
        // the file of an earlier pick can still load while the next one resolves
        if (auto item = m_loadingItem; item && m_loadingGeneration && m_loadingGeneration == mpv->openGeneration()) {
            setLoadingItem({});
            finalizePlayback(item);
            openSubtitles(m_subtitlesFor.take(item->link));
        } else if (m_recovering && mpv->openGeneration() == m_openedGeneration) {
            // a re-asked or switched server loads with no loading item, so its round's clock starts here
            if (m_recovery.loadedMs == 0) m_recovery.loadedMs = QDateTime::currentMSecsSinceEpoch();
            m_recovering = false;
        }
    });
    connect(mpv, &MpvPlayer::streamFailed, this, [this](const QString &reason, double at, quint64 generation) {
        if (generation != m_openedGeneration) {
            logInfo() << "Player" << "a failure of the previous file, ignored:" << reason;
            return;
        }
        recoverStream(reason, at);
    }, Qt::QueuedConnection);
    connect(mpv, &MpvPlayer::timeChanged,     this, &Playlist::onPlaybackProgress);
    connect(mpv, &MpvPlayer::durationChanged, this, &Playlist::onPlaybackProgress);
    connect(mpv, &MpvPlayer::frameTaken, this, &Playlist::frameLeft);
    connect(mpv, &MpvPlayer::photoTaken, this, [this, mpv](const QString &file) {
        const auto item = m_currentItem.toStrongRef();
        const Counted counted = countedAs(item);
        // local files have no show page to keep a screenshot on
        if (!item || m_playPrivate || counted.link.isEmpty() || LocalMedia::onThisPc(counted.link)) return;
        const QString episode = item->titled || item->number < 0 ? item->displayName.simplified()
                                                                 : QStringLiteral("E%1").arg(item->number, item->number < 10 ? 2 : 0, 'g', -1, QLatin1Char('0'));
        emit photoTaken(file, counted.link, episode, mpv->preciseTime());
    });
    for (const auto signal : {&MpvPlayer::mpvStateChanged, &MpvPlayer::bufferingChanged, &MpvPlayer::speedChanged})
        connect(mpv, signal, this, &Playlist::tickWatch);
    connect(mpv, &MpvPlayer::skipped, this, [this](double seconds) { m_watch.skipped += seconds; });
    connect(mpv, &MpvPlayer::playNext, this, [this] {
        // with no next episode, no pick would save the skipped ending as watched
        if (!upNext()) saveProgress(true);
        tellFinished();
    });

    connect(mpv, &MpvPlayer::mpvStateChanged, this, [this]() {
        auto *player = MpvPlayer::instance();
        // by Space, by a click on its episode or by Cancel
        if (player && player->state() == MpvPlayer::Playing && std::exchange(m_held, false)) takeBackServers();
        if (!player || player->state() != MpvPlayer::Paused || player->buffering()) return;
        keepFrame();
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (now - m_lastPauseSyncMs < kPauseSyncIntervalMs) return;
        m_lastPauseSyncMs = now;
        saveProgress(true);
    });
}

void Playlist::onPlaybackProgress() {
    auto currentItem = m_currentItem.toStrongRef();
    if (!currentItem || currentItem->preview || m_loadingGeneration) return;
    auto playlist = currentItem->parent();
    if (!playlist || !playlist->isList()) return;
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    const double duration = mpv->preciseDuration();
    if (duration <= 0) return;
    // the saved place, as the player reads 0 until the file starts
    if (!m_playPrivate && !m_loadingItem) m_progressSync.reconcile(currentItem, m_openedProgress * duration, mpv->preciseTime(), duration);
    // a prefetch can be twenty minutes old by the end
    if (!m_prefetchRefreshed && !m_loadingItem && duration - mpv->preciseTime() < 180) {
        m_prefetchRefreshed = true;
        const bool stale = m_prefetch.valid && QDateTime::currentMSecsSinceEpoch() - m_prefetch.resolvedAtMs > 10 * 60 * 1000;
        const bool failed = !m_prefetch.valid && !m_prefetchFuture.isRunning() && !m_prefetchTimer.isActive();
        if (stale || failed) {
            m_prefetchCancel.cancel();
            m_prefetch = {};
            prefetchNextEpisode();
        }
    }
    if (m_playPrivate) return;
    // a mark made while it plays pushes on its own, once its Undo has passed
    if (currentItem->markedWatched) m_currentCompleted = true;
    const double progress = playedFraction(*mpv, *currentItem);
    // one marked unwatched counts again once played from before the watched mark
    if (progress > 0) currentItem->markedUnwatched = false;
    if (progress <= 0) return;
    const bool completed = progress >= Settings::instance().watchedFraction();

    const Counted counted = countedAs(currentItem);
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (now - m_lastProgressSaveMs >= kProgressSaveIntervalMs) {
        m_lastProgressSaveMs = now;
        const bool crossed = completed && !m_currentCompleted;
        m_currentCompleted = completed;
        saveProgress(true);
        if (crossed && counted.number > 0)
            emit episodeCompleted(counted.link, int(counted.number), counted.episodeLink);
        return;
    }

    if (completed == m_currentCompleted) return;
    m_currentCompleted = completed;
    currentItem->setProgress(progress);
    reportProgress(currentItem, counted, progress, duration);
    if (completed && counted.number > 0)
        emit episodeCompleted(counted.link, int(counted.number), counted.episodeLink);
}

bool Playlist::tryPlay(const QSharedPointer<PlaylistItem> &item) {
    auto *mpv = MpvPlayer::instance();
    // the one that is open goes on where it stands, unless its stream has died
    if (const auto target = resolveToPlayableItem(item); target && mpv && !m_resolving && !m_loadingItem
        && m_currentItem.toStrongRef() == target && mpv->state() != MpvPlayer::Stopped
        && (m_recovery.link != target->link || m_recovery.loadedMs >= 0)) {
        dropAsked();
        m_quickPlayPending.clear();
        mpv->play();
        MainWindow::instance().navigateTo(MainWindow::Player);
        emit isLoadingChanged();
        return true;
    }
    // before the older request goes, so the wait never seems to end between the two
    m_playRequested = true;
    dropAsked();
    // emitted before the load, as a file opens at once without asking anybody
    emit isLoadingChanged();
    const bool started = loadItem(item);
    if (started || m_pendingItem) goToPlayer();
    if (!m_resolving) m_playRequested = false;
    emit isLoadingChanged();
    return started;
}

void Playlist::goToPlayer() {
    if (auto *mpv = MpvPlayer::instance(); mpv && isLoading() && !mpv->isLoading() && mpv->state() == MpvPlayer::Playing) {
        mpv->pause();
        m_held = true;
    }
    MainWindow::instance().navigateTo(MainWindow::Player);
}

void Playlist::awaitShow(const ShowData &show) {
    dropAsked();
    dropLoading();
    m_openPaused = false;
    m_awaited = askedOf(show);
    goToPlayer();
    emit isLoadingChanged();
}

void Playlist::giveUp(const QString &message, const QString &header, std::function<void()> again) {
    dropAsked();
    m_retry = std::move(again);
    MainWindow::instance().reportError(message, header, QStringLiteral("play"));
}

bool Playlist::loadItem(const QSharedPointer<PlaylistItem> &item) {
    if (!item) return false;

    auto resolvedItem = item;

    auto parent = resolvedItem->isList() ? nullptr : resolvedItem->parent();
    auto owner = resolvedItem->isList() ? resolvedItem : parent;
    if (!owner) {
        logError() << "Player" << resolvedItem->link << "has no parent playlist";
        return false;
    }
    QString link = owner->link;
    auto playlist = find(link);
    if (!playlist) {
        logError() << "Player" << link << "is not registered";
        return false;
    }

    if (!resolvedItem->isList() && parent != playlist) {
        logWarn() << "Player" << "Item does not belong to registered playlist";
        int itemIndex = playlist->indexOf(resolvedItem->link);
        if (itemIndex != -1) {
            resolvedItem = playlist->at(itemIndex);
        } else {
            logError() << "Player" << "Item does not belong to registered playlist";
            return false;
        }
    }

    resolvedItem = resolveToPlayableItem(resolvedItem);
    if (!resolvedItem) return false;

    auto playlistRef = resolvedItem->parent();
    if (!playlistRef) return false;

    // a downloaded episode goes on where the show stands, a finished one from its own place
    if (playlistRef->isLocalDir() && m_keptLookup)
        if (const KeptEpisode kept = m_keptLookup(resolvedItem->link);
            kept.valid && kept.progress >= 0 && kept.progress < Settings::instance().watchedFraction())
            resolvedItem->setProgress(kept.progress);

    m_downloadFor = {};
    if ((resolvedItem->type & PlaylistItem::Online) && m_downloadLookup
        && std::exchange(m_streamInstead, {}) != resolvedItem->link) {
        if (const QString file = m_downloadLookup(*playlistRef, *resolvedItem); !file.isEmpty())
            return playDownloaded(resolvedItem, file);
    }

    if (tryUsePrefetch(resolvedItem)) return true;

    if (m_resolving) {
        m_pendingItem = resolvedItem;
        m_pendingServer = {};
        m_cancel.cancel();
        return false;
    }

    m_recovering = false;
    if (m_prefetchFuture.isRunning()) m_prefetchCancel.cancel();

    m_pendingItem.clear();
    m_pendingServer = {};
    m_cancel = CancelToken{};

    leaveCurrent(resolvedItem);
    m_bgCacheCancel.cancel();

    m_serversTried = 0;
    m_failed.clear();
    // set before the stop, so the loading never seems to end between the two
    m_resolving = true;
    // the earlier pick's file would otherwise play on under the item before it
    if (m_loadingItem && m_loadingItem != resolvedItem)
        if (auto *mpv = MpvPlayer::instance(); mpv && mpv->isLoading()) mpv->stop();
    setLoadingItem(resolvedItem);
    ensureMpvProgressConnection();
    m_watcher.setFuture(QtConcurrent::run([this, resolvedItem, playlistRef, cancel = m_cancel]() {
        return this->resolvePlayback(resolvedItem, playlistRef, cancel);
    }));
    emit isLoadingChanged();
    return true;
}

Source Playlist::resolvePlayback(const QSharedPointer<PlaylistItem> &item,
                                   const QSharedPointer<PlaylistItem> &playlist, const CancelToken &cancel) {
    if (!playlist || !playlist->isList()) {
        logError() << "Player" << item->name << "does not belong to any playlist!";
        return {};
    }

    Source source;
    try {
        source = loadSource(item, playlist, cancel);
    } catch (const AppException &) {
        if (item->availableAt > QDateTime::currentSecsSinceEpoch())
            throw AppException(tr("Higher membership tiers get %1 early. It opens to you on %2.")
                                   .arg(item->displayName.simplified(),
                                        // Ui.dateText's weekdayTime, which each language orders its way
                                        QLocale().toString(QDateTime::fromSecsSinceEpoch(item->availableAt),
                                                           QCoreApplication::translate("Ui", "ddd d MMM, HH:mm").replace(QStringLiteral("HH:mm"), Settings::clockForm()))),
                               tr("Early access"));
        throw;
    }
    if (source.videos.isEmpty() || cancel.isCancelled())
        return {};

    source.progress = resumePoint(*item);
    return source;
}

double Playlist::resumePoint(const PlaylistItem &item) {
    const double progress = item.progress();
    return progress >= Settings::instance().watchedFraction() ? item.replayedTo : progress;
}

QSharedPointer<PlaylistItem> Playlist::resolveToPlayableItem(QSharedPointer<PlaylistItem> item) {
    while (item && item->isList()) {
        if (item->isEmpty()) return {};

        auto currentItem = item->currentItem();
        if (currentItem) {
            item = currentItem;
            continue;
        }

        QSharedPointer<PlaylistItem> firstPlayable;
        for (const auto &child : item->children())
            if (!child->isList()) { firstPlayable = child; break; }
        item = firstPlayable ? firstPlayable : item->first();
    }
    return item;
}

Source Playlist::loadSource(const QSharedPointer<PlaylistItem> &item,
                                const QSharedPointer<PlaylistItem> &playlist, const CancelToken &cancel) {
    switch (item->type) {
    case PlaylistItem::Pasted: return pastedSource(item->link);
    case PlaylistItem::Online: return loadOnlineSource(item, playlist, cancel);
    case PlaylistItem::Local:  return loadLocalSource(item);
    default: return {};
    }
}

Source Playlist::pastedSource(const QString &link) {
    // a name is one HTTP token, so text after a "|" in the link's own query adds no header
    static const QRegularExpression token(QStringLiteral("^[!#$%&'*+.^_`|~0-9A-Za-z-]+$"));
    Source source;
    if (link.contains('|')) {
        QStringList parts = link.split('|');
        source.videos.emplaceBack(parts.takeFirst());
        // a value may hold ": " itself (a Referer's query, a cookie)
        for (const QString &headerLine : std::as_const(parts)) {
            const qsizetype colon = headerLine.indexOf(QLatin1Char(':'));
            if (colon <= 0) continue;
            const QString name = headerLine.left(colon).trimmed();
            if (token.match(name).hasMatch()) source.headers.insert(name, headerLine.mid(colon + 1).trimmed());
        }
    } else {
        source.videos.emplaceBack(link);
    }
    return source;
}

namespace {

QString staleYtdlpHint() {
    const QString version = YtDlp::version();
    const QDate released = QDate::fromString(version.left(10), QStringLiteral("yyyy.MM.dd"));
    if (!released.isValid() || released.daysTo(QDate::currentDate()) <= 60) return {};
    return QStringLiteral("\n\n") + Playlist::tr("yt-dlp %1 is out of date. Update it in Settings > Sites.").arg(version);
}

YtDlp::Verdict checkPastedLink(Source info, bool useYtdlp, const QString &runtime, const CancelToken &cancel) {
    const QUrl url = info.videos.first().url;
    Client client(cancel, false);
    client.setBypassEnabled(false).setMaxBodyBytes(64 * 1024).setTimeout(15000);
    auto headers = info.headers;
    headers.insert(QStringLiteral("Range"), QStringLiteral("bytes=0-2047"));
    const Client::Response response = client.get(url.toString(), headers);
    if (cancel.isCancelled()) return {};
    if (QString showLink; response.finalUrl.isValid() && response.finalUrl.host() != url.host()) {
        int episode = -1;
        if (ProviderList::forUrl(response.finalUrl, showLink, episode)) {
            YtDlp::Verdict verdict;
            verdict.providerUrl = response.finalUrl;
            return verdict;
        }
    }

    const QString type = response.header(QStringLiteral("Content-Type")).toLower();
    const QString start = response.body.left(512).trimmed().toLower();
    const bool page = type.contains(QLatin1String("html")) || start.startsWith(QLatin1String("<!doctype html"))
                      || start.startsWith(QLatin1String("<html"));
    if (response.code >= 200 && response.code < 400 && !page) {
        switch (ServerSelector::playability(&client, info)) {
        case ServerSelector::Playability::Playable:
        case ServerSelector::Playability::Holed: return {true, {}};
        case ServerSelector::Playability::Broken: return {false, Playlist::tr("The video at this link does not load.")};
        case ServerSelector::Playability::Unknown: return {false, Playlist::tr("The link timed out.")};
        }
    }
    if (useYtdlp) {
        YtDlp::Verdict verdict = YtDlp::check(url.toString(), info.headers,
                                              YtDlp::runtimeArguments(runtime), cancel);
        if (!verdict.playable && !cancel.isCancelled())
            verdict.error = Playlist::tr("yt-dlp could not play this link: %1").arg(verdict.error) + staleYtdlpHint();
        return verdict;
    }
    if (page)
        return {false, Playlist::tr("This is a web page, not a video. Turn on Use yt-dlp in Settings > Sites to play "
                                    "it.")};
    if (response.code <= 0) return {false, Playlist::tr("Could not reach %1.").arg(url.host())};
    return {false, Playlist::tr("The link answered HTTP %1.").arg(response.code)};
}

}

// sorted by name, so the playing episode and the next prefetch race servers in one order
static QList<VideoServer> sortedServers(Client *client, Provider *provider, const PlaylistItem *item) {
    QList<VideoServer> servers = provider->loadServers(client, item);
    std::sort(servers.begin(), servers.end(), [](const VideoServer &a, const VideoServer &b) { return a.name < b.name; });
    return servers;
}

Source Playlist::loadOnlineSource(const QSharedPointer<PlaylistItem> &item,
                                      const QSharedPointer<PlaylistItem> &playlist, const CancelToken &cancel) {
    auto provider = playlist->provider();
    if (!provider)
        throw AppException(tr("The playlist has no provider."), tr("Provider"));

    QString label = item->displayName;
    label.replace('\n', " - ");
    if (!playlist->name.isEmpty()) label = playlist->name + " " + label;
    label += " (" + provider->name() + ")";

    Client client(cancel);
    QList<VideoServer> servers = sortedServers(&client, provider, item.data());
    if (servers.isEmpty())
        throw AppException(tr("No servers found for %1.").arg(label), tr("Server"));
    QMetaObject::invokeMethod(this, [this, count = int(servers.size()), cancel] {
        if (cancel.isCancelled()) return;
        m_serversTried = count;
        emit askedChanged();
    }, Qt::QueuedConnection);

    auto result = ServerSelector::findWorkingServer(&client, provider, servers);
    if (!result.found()) {
        // any of them can still be tried by hand
        QMetaObject::invokeMethod(this, [this, link = item->link, servers, provider, cancel] {
            if (!cancel.isCancelled()) applyServers(link, servers, provider, {}, {});
        }, Qt::QueuedConnection);
        if (!result.failure.isEmpty())
            throw AppException(result.failure, result.failureHeader);
        throw AppException(tr("No working server found for %1 (tried %2).")
                               .arg(label).arg(servers.size()), tr("Server"));
    }

    if (cancel.isCancelled()) return {};

    const QString chosen = servers[result.index].name;
    QMetaObject::invokeMethod(this, [this, link = item->link, servers, provider, chosen, cancel,
                                     cache = ServerListModel::stamped(std::move(result.cachedSources))]() mutable {
        if (cancel.isCancelled()) return;
        applyServers(link, servers, provider, chosen, std::move(cache));
    }, Qt::QueuedConnection);

    return result.source;
}

void Playlist::applyServers(const QString &episodeLink, const QList<VideoServer> &servers,
                            Provider *provider, const QString &chosen, ServerListModel::SourceCache cache) {
    if (!m_serversFor.isEmpty() && m_serversFor != episodeLink && m_serverListModel.count() > 0)
        m_previous = Prefetch{true, QDateTime::currentMSecsSinceEpoch(), m_serversFor,
                              m_serverListModel.servers(), m_serverListModel.provider(),
                              m_serverListModel.currentName(), m_serverListModel.sources()};
    m_serversFor = episodeLink;
    m_serverListModel.setServers(servers, provider);
    m_serverListModel.setCachedSources(std::move(cache));
    m_serverListModel.setCurrentServer(chosen);
    cacheRemainingServers();
}

QSharedPointer<PlaylistItem> Playlist::nextItem() const {
    auto cur = m_currentItem.toStrongRef();
    if (!cur) return {};
    auto pl = cur->parent();
    return pl ? pl->at(pl->stepRow(cur->row(), 1)) : nullptr;
}

bool Playlist::isDownloaded(const PlaylistItem &item) const {
    const auto list = item.parent();
    return m_downloadLookup && list && !m_downloadLookup(*list, item).isEmpty();
}

void Playlist::prefetchNextEpisode() {
    auto next = nextItem();
    if (!next || next->isList() || next->type != PlaylistItem::Online || isDownloaded(*next)) {
        m_prefetchTimer.stop();
        return;
    }
    if (m_prefetch.itemLink == next->link && m_prefetch.chosenSource()) return;
    m_prefetchCancel.cancel();
    m_prefetch = {};
    m_prefetchTimer.start();
}

void Playlist::startNextEpisodePrefetch() {
    // assigning drops the running future the destructor waits on
    if (m_resolving || m_prefetchFuture.isRunning()) {
        m_prefetchTimer.start();
        return;
    }
    auto next = nextItem();
    if (!next || next->isList() || next->type != PlaylistItem::Online || isDownloaded(*next)) return;
    if (m_prefetch.itemLink == next->link && m_prefetch.chosenSource()) return;
    auto pl = next->parent();
    Provider *provider = pl ? pl->provider() : nullptr;
    if (!provider) return;

    m_prefetchCancel = CancelToken{};
    const QString link = next->link;
    const QString label = next->displayName.isEmpty() ? next->name : next->displayName;
    m_prefetchFuture = QtConcurrent::run([this, next, provider, link, label, cancel = m_prefetchCancel]() {
        if (cancel.isCancelled()) return;
        try {
            Client client(cancel);
            QList<VideoServer> servers = sortedServers(&client, provider, next.data());
            if (servers.isEmpty() || cancel.isCancelled()) return;
            auto result = ServerSelector::findWorkingServer(&client, provider, servers, ServerSelector::Background);
            if (!result.found() || cancel.isCancelled()) return;
            QMetaObject::invokeMethod(this, [this, link, label, servers, provider, cancel,
                                             chosen = servers[result.index].name,
                                             cache = ServerListModel::stamped(std::move(result.cachedSources))]() mutable {
                if (cancel.isCancelled()) return;
                m_prefetch = Prefetch{true, QDateTime::currentMSecsSinceEpoch(), link, servers, provider,
                                      chosen, std::move(cache)};
                logInfo() << "Player" << "Prefetched the next episode:" << label;
            }, Qt::QueuedConnection);
        } catch (const std::exception &e) {
            logWarn() << "Player" << "Next-episode prefetch failed:" << e.what();
        }
    });
}

bool Playlist::tryUsePrefetch(const QSharedPointer<PlaylistItem> &item) {
    if (item->type != PlaylistItem::Online || m_resolving) return false;
    const bool next = m_prefetch.itemLink == item->link && m_prefetch.chosenSource();
    const bool back = !next && m_previous.itemLink == item->link && m_previous.chosenSource();
    if (!next && !back) return false;

    Prefetch pf = std::exchange(next ? m_prefetch : m_previous, Prefetch{});
    Source source = *pf.chosenSource();
    m_cancel.cancel();
    if (next && !m_prefetchFuture.isRunning()) {
        m_cancel = m_prefetchCancel;
        m_prefetchCancel = CancelToken{};
    } else {
        m_cancel = CancelToken{};
    }
    m_prefetchTimer.stop();
    m_recovering = false;
    leaveCurrent(item);

    m_pendingItem.clear();
    m_pendingServer = {};
    m_bgCacheCancel.cancel();

    applyServers(item->link, pf.servers, pf.provider, pf.chosen, std::move(pf.sources));
    setLoadingItem(item);
    ensureMpvProgressConnection();

    source.progress = resumePoint(*item);
    source.startSeconds = 0;
    logInfo() << "Player" << "Using" << (next ? "prefetched" : "remembered") << "source for" << item->displayName;
    openResolved(source);
    return true;
}

Source Playlist::loadLocalSource(const QSharedPointer<PlaylistItem> &item) {
    if (!QFile::exists(item->link)) {
        logWarn() << "Player" << item->link << "does not exist";
        QMetaObject::invokeMethod(this, [this, item]() {
            MainWindow::instance().reportWarning(tr("%1 was moved or deleted.").arg(QFileInfo(item->link).fileName()),
                                                 tr("Playback"));
            auto playlist = item->parent();
            if (!playlist) return;
            int itemRow = item->row();
            if (itemRow < 0) return;
            bool wasCurrent = playlist->currentIndex() == itemRow;
            beginRemoveRows(indexFor(playlist.data()), itemRow, itemRow);
            playlist->removeAt(itemRow);
            endRemoveRows();
            if (wasCurrent) playlist->setCurrentIndex(-1);
        }, Qt::QueuedConnection);
        return {};
    }
    return localSource(item->link);
}

Source Playlist::localSource(const QString &path) {
    Source source;
    source.videos.emplaceBack(QUrl::fromLocalFile(path));
    if (path.endsWith(QLatin1String(".mkv"), Qt::CaseInsensitive)) {
        const QFileInfo file(path);
        source.danmakuKey = QStringLiteral("local-%1").arg(
            QString::fromLatin1(QCryptographicHash::hash((file.absoluteFilePath() + QString::number(file.size())).toUtf8(),
                                                         QCryptographicHash::Md5).toHex().left(16)));
        source.danmakuSource = [path = file.absoluteFilePath(), ffmpeg = Settings::toolPath(QStringLiteral("ffmpeg.exe")),
                                  cache = Settings::tempDir() + QStringLiteral("/danmaku/kept"),
                                  started = std::make_shared<std::optional<QFuture<QList<DanmakuComment>>>>()]() {
            if (!*started)
                *started = QtConcurrent::run([path, ffmpeg, cache] { return DanmakuAss::fromVideoFile(path, ffmpeg, cache); });
            return **started;
        };
    }
    return source;
}

void Playlist::finalizePlayback(const QSharedPointer<PlaylistItem> &item) {
    auto playlist = item->parent();
    if (!playlist) return;
    playlist->queued.clear();

    const QString watched = m_currentItem != item ? watchedFile() : QString();
    if (m_currentItem != item) m_remoteAheadLink.clear();
    // turning private viewing off while its episode reloads still leaves it private
    m_playPrivate = m_private || (m_playPrivate && m_currentItem == item);
    const bool counts = !item->preview && !m_playPrivate;
    const int itemRow = item->row();
    const int place = playlist->placeIndex();
    playlist->setCurrentIndex(itemRow);
    // Library places looks back, ahead and extras; all else moves it here, even after a failed load
    const bool ahead = place >= 0 && itemRow > place && !playlist->isLocalDir()
                       && !playlist->passedOver(place, itemRow, Settings::instance().watchedFraction()).isEmpty();
    if (m_playPrivate && place < 0) playlist->keepNoPlace();
    else playlist->keepPlace(place > itemRow || ahead || item->extra || !counts ? place : -1);
    m_countedAs = {item->link, playlist->link, item->link, itemRow, item->number, item->extra};
    m_downloaded = std::exchange(m_downloadFor, {});
    if (m_downloaded.itemLink != item->link) m_downloaded = {};
    if (playlist->isLocalDir()) {
        const KeptEpisode kept = m_keptLookup ? m_keptLookup(item->link) : KeptEpisode{};
        m_countedAs = countedAs(m_countedAs, kept);
        if (m_countedAs.link != playlist->link) {
            emit metadataLoaded(kept.showLink, kept.showTitle, kept.cover, kept.provider, 0, 0, -1);
        } else {
            // a folder holds all it will, and the library needs its list to know its last file
            if (m_episodeResume) m_episodeResume(playlist);
            emit metadataLoaded(playlist->link, playlist->name, QString(), QString(), playlist->episodeCount(), 0, 1);
        }
    }
    if (counts) {
        reportLocalProgress(*item, *playlist, item->mark());
        m_openedProgress = item->progress();
        m_progressSync.opened(item);
        emit episodeStarted(m_countedAs.link, m_countedAs.row, item->name);
        const auto *mpv = MpvPlayer::instance();
        emit progressUpdated(m_countedAs.link, m_countedAs.row, item->progress(), mpv ? mpv->preciseDuration() : 0.0,
                             m_countedAs.extra);
    }
    // the time so far belongs to the episode before
    tickWatch();
    flushWatch();
    m_watch = {counts ? m_countedAs.link : QString()};
    setCurrentItem(item);
    if (!watched.isEmpty()) emit watchedFileLeft(watched);
    // the round's own load starts its clock
    if (m_recovery.link == item->link && m_recovery.loadedMs == 0) m_recovery.loadedMs = QDateTime::currentMSecsSinceEpoch();
    m_recovering = false;
    m_prefetchRefreshed = false;
    if (!(item->type & PlaylistItem::Online)) {
        m_serverListModel.clear();
        m_serversFor.clear();
    }
    if (const auto started = std::exchange(m_quickPlayPending, {}); started) {
        const auto queued = find(started->link);
        if (queued && isPlaying(queued->link))
            dropOtherQuickPlayRows(queued->link);
    }
    // a one-off video replaces the other one-offs; queued shows stay
    if (const auto started = std::exchange(m_replacePending, {}); started && isPlaying(started->link)) {
        const auto rows = m_root->children();
        for (const auto &row : rows)
            if (row != started && canRemove(row.data()) && row->provider() && row->provider()->playsDirectly(row->link))
                remove(indexFor(row.data()));
    }
    prefetchNextEpisode();
}

static bool isSubtitleFile(const QUrl &url) {
    static const QStringList extensions = {"srt", "ass", "ssa", "vtt", "sub", "idx", "sup", "smi", "ttml", "lrc", "mks"};
    return extensions.contains(QFileInfo(url.path()).suffix(), Qt::CaseInsensitive);
}

// line 0 is the one in its language
static void openSubtitle(const QUrl &url, int line) {
    auto *mpv = MpvPlayer::instance();
    if (!mpv || mpv->state() == MpvPlayer::Stopped) {
        MainWindow::instance().reportInfo(QObject::tr("Play something first."));
        return;
    }
    const QFileInfo file(url.isLocalFile() ? url.toLocalFile() : url.path());
    if (url.isLocalFile() && file.size() <= 0) {
        MainWindow::instance().reportError(QObject::tr("Could not read %1.").arg(file.fileName()), QObject::tr("Subtitles"));
        return;
    }
    // the same file again leaves it on
    if (mpv->subtitles()->isOn(url, line)) mpv->subtitles()->setVisible(true);
    else
        mpv->subtitles()->open(url, file.completeBaseName(), TrackLanguage::ofFile(file.completeBaseName()), {}, line);
    mpv->showText(QObject::tr("Subtitles: %1").arg(file.fileName()), QStringLiteral("captions"));
}

static void openSubtitles(const QList<QUrl> &urls) {
    // two at once are the two lines
    for (int i = 0; i < qMin<qsizetype>(2, urls.size()); ++i) openSubtitle(urls[i], urls.size() > 1 ? i + 1 : 0);
}

void Playlist::takeSubtitles(const QList<QUrl> &urls) {
    auto *mpv = MpvPlayer::instance();
    if (const auto coming = m_pendingItem ? m_pendingItem : m_loadingItem) m_subtitlesFor[coming->link] = urls;
    // another server of the same episode opens without a loading item
    else if (mpv && mpv->isLoading()) connect(mpv, &MpvPlayer::fileLoaded, this, [urls, mpv, episode = mpv->episodeKey()] {
        if (mpv->episodeKey() == episode) openSubtitles(urls);
    }, Qt::SingleShotConnection);
    else openSubtitles(urls);
}

bool Playlist::openUrl(QUrl url, bool play) {
    LocalMedia::ParsedUrl parsed = LocalMedia::parse(url);

    if (!parsed.valid) {
        logError() << "Player" << "Invalid url:" << parsed.raw;
        MainWindow::instance().reportError(tr("Not a file, folder or web address:\n%1").arg(parsed.raw),
                                         tr("Could not open"));
        return false;
    }
    if (isSubtitleFile(parsed.url)) {
        takeSubtitles({parsed.url});
        return false;
    }

    if (parsed.url.isLocalFile()) return openLocalPath(parsed.url, play);

    QString showLink;
    int episodeIndex = -1;
    if (Provider *provider = ProviderList::forUrl(parsed.url, showLink, episodeIndex)) {
        logInfo() << "Player" << "Opening" << parsed.raw << "on" << provider->name();
        ShowData::WatchState watch;
        watch.lastWatchedIndex = episodeIndex;
        appendShow({{}, showLink, {}, provider}, {}, watch, play, true);
        return true;
    }
    return openRemoteUrl(parsed.raw, parsed.url, play);
}

void Playlist::openDropped(QList<QUrl> urls, bool play) {
    // subtitles wait for the video dropped with them, whichever comes first
    const auto last = std::ranges::stable_partition(urls, [](const QUrl &url) { return !isSubtitleFile(url); });
    const QList<QUrl> subtitles(last.begin(), last.end());
    urls.resize(urls.size() - subtitles.size());
    for (qsizetype i = 0; i < urls.size(); ++i) openUrl(urls.at(i), play && i == 0);
    if (subtitles.isEmpty()) return;
    if (play || urls.isEmpty()) takeSubtitles(subtitles);
    else if (urls.first().isLocalFile()) m_subtitlesFor[QFileInfo(urls.first().toLocalFile()).absoluteFilePath()] = subtitles;
}

static bool isUnder(const QSharedPointer<PlaylistItem> &item, const QString &path) {
    for (auto node = item ? item->parent() : nullptr; node; node = node->parent())
        if (node->link == path) return true;
    return false;
}

bool Playlist::openLocalPath(const QUrl &url, bool play) {
    QFileInfo pathInfo(url.toLocalFile());
    QString dirPath = pathInfo.isDir() ? pathInfo.absoluteFilePath() : pathInfo.dir().absolutePath();
    logInfo() << "Player" << "Opening local file" << dirPath;

    auto playlist = find(dirPath);
    bool listed = true;
    const QString file = pathInfo.isDir() ? QString() : pathInfo.absoluteFilePath();
    const bool there = !playlist.isNull();
    const auto began = there ? playlist->startsAt(Settings::instance().watchedFraction()) : nullptr;
    if (playlist) {
        int row = file.isEmpty() ? -1 : playlist->indexOf(file);
        // added since the last scan, or of a type a folder does not list
        if (!file.isEmpty() && row < 0 && pathInfo.exists() && !isUnder(m_loadingItem, dirPath)) {
            rescanFolder(dirPath, file);
            row = playlist->indexOf(file);
        }
        listed = file.isEmpty() || row >= 0;
        if (!listed && play) {
            MainWindow::instance().reportError(tr("%1 was moved or deleted.").arg(pathInfo.fileName()), tr("Could not open"));
            return false;
        }
        if (row >= 0 && (play || canRemove(playlist.data()))) {
            playlist->setCurrentIndex(row);
            refreshPath(playlist->at(row).data());
        }
    } else {
        playlist = QSharedPointer<PlaylistItem>::create();
        if (LocalMedia::loadFolder(url, playlist, [this](const QString &p) { return m_byLink.contains(p); }, 0, 5)) {
            applyLocalResume(playlist);
            append(playlist);
            logInfo() << "Player" << "Loaded folder" << dirPath;
        } else {
            logInfo() << "Player" << "Failed to load folder" << dirPath;
            MainWindow::instance().reportError(
                pathInfo.exists() ? tr("Nothing playable in %1.").arg(QDir::toNativeSeparators(dirPath))
                                  : tr("%1 was moved or deleted.").arg(pathInfo.fileName()),
                tr("Could not open"));
            playlist = nullptr;
        }
    }

    if (playlist && play) {
        const QString shown = pathInfo.isDir() ? playlist->displayName : pathInfo.fileName();
        if (auto *mpv = MpvPlayer::instance()) mpv->showText(tr("Playing: %1").arg(shown), QStringLiteral("link"));
        tryPlay(playlist);
    } else if (playlist && listed) {
        const auto named = playlist->at(playlist->indexOf(file));
        // a file asked for by name plays even if it was watched; the list that plays goes on where it is
        if (named && !isPlaying(dirPath)) playlist->queued = named;
        emit queued(named ? pathInfo.completeBaseName() : playlist->name, there && (!named || isPlaying(dirPath) || began == named));
    }
    return playlist && listed;
}

// false while a web link is still being checked, which says for itself when it is in
bool Playlist::openRemoteUrl(const QString &urlString, const QUrl &url, bool play) {
    if (url.scheme() != QLatin1String("http") && url.scheme() != QLatin1String("https")) {
        addPastedUrl(urlString, url, play);
        return true;
    }
    if (play) {
        dropAsked();
        dropLoading();
        m_openPaused = false;
        m_linkCheck = CancelToken{};
    }
    const CancelToken cancel = play ? m_linkCheck : m_queueCheck;
    logInfo() << "Player" << "Checking" << urlString;
    if (auto *mpv = MpvPlayer::instance()) mpv->showText(tr("Checking %1…").arg(url.host()), QStringLiteral("globe"));
    const bool useYtdlp = Settings::instance().mpvYtdlEnabled();
    const QString runtime = Settings::instance().get(Config::YtdlpJsRuntime);

    if (play) {
        m_checking = url.host();
        goToPlayer();
        emit isLoadingChanged();
    }
    auto *watcher = new QFutureWatcher<YtDlp::Verdict>(this);
    connect(watcher, &QFutureWatcher<YtDlp::Verdict>::finished, this, [this, watcher, cancel, urlString, url, play] {
        watcher->deleteLater();
        if (cancel.isCancelled()) return;
        const YtDlp::Verdict verdict = watcher->result();
        if (verdict.providerUrl.isValid()) {
            logInfo() << "Player" << urlString << "leads to" << verdict.providerUrl.toString();
            openUrl(verdict.providerUrl, play);
        } else if (verdict.playable) {
            addPastedUrl(urlString, url, play);
        } else {
            logWarn() << "Player" << "Not playable:" << urlString << verdict.error;
            if (play) {
                dropAsked();
                m_retry = [this, urlString, url] { openRemoteUrl(urlString, url, true); };
            }
            MainWindow::instance().reportError(verdict.error, tr("Could not play the link"), play ? QStringLiteral("play") : QString());
        }
    });
    watcher->setFuture(QtConcurrent::run([info = pastedSource(urlString), useYtdlp, runtime, cancel] {
        return checkPastedLink(info, useYtdlp, runtime, cancel);
    }));
    return false;
}

void Playlist::addPastedUrl(const QString &urlString, const QUrl &url, bool play) {
    logInfo() << "Player" << "Opening online video" << urlString;

    Provider *owner = ProviderList::ownerOfHost(url);
    const QString listLink = owner ? QStringLiteral("paste/") + owner->name()
                                   : QStringLiteral("videos");
    const QString listName = owner ? owner->name() : tr("Videos");

    auto playlist = find(listLink);
    if (!playlist) {
        playlist = QSharedPointer<PlaylistItem>::create(listName, nullptr, listLink);
        append(playlist);
    }

    int itemIndex = playlist->indexOf(urlString);
    const bool there = itemIndex >= 0;
    if (itemIndex == -1) {
        beginInsertRows(indexFor(playlist.data()), playlist->count(), playlist->count());
        playlist->emplaceBack(0, playlist->count() + 1, urlString, url.toString(), false);
        endInsertRows();
        playlist->last()->type = PlaylistItem::Pasted;
        itemIndex = playlist->count() - 1;
    }
    if (play || !isPlaying(listLink)) playlist->setCurrentIndex(itemIndex);

    // without its query, which can be long and hold a sign-in
    const QString shown = url.host() + url.path();
    if (!play) {
        emit queued(shown, there);
        return;
    }
    if (auto *mpv = MpvPlayer::instance()) mpv->showText(tr("Playing: %1").arg(shown), QStringLiteral("link"));
    tryPlay(playlist);
}

void Playlist::onLocalDirectoryChanged(const QString &path) {
    m_changedFolders.insert(path);
    m_rescanTimer.start();
}

void Playlist::rescanChangedFolders() {
    for (auto it = m_changedFolders.begin(); it != m_changedFolders.end();) {
        // the rebuild would free the item under the worker
        if (isUnder(m_loadingItem, *it)) { ++it; continue; }
        const QString path = *it;
        it = m_changedFolders.erase(it);
        rescanFolder(path);
    }
    if (!m_changedFolders.isEmpty()) m_rescanTimer.start();
}

void Playlist::rescanFolder(const QString &path, const QString &file) {
    auto playlist = find(path);
    if (!playlist) return;
    auto currentItem = m_currentItem.toStrongRef();
    const bool holdsCurrent = isUnder(currentItem, path);
    const QString prevLink = holdsCurrent ? currentItem->link : QString();
    const auto stopped = m_stoppedItem.toStrongRef();
    const bool wasStopped = isUnder(stopped, path);

    if (holdsCurrent) saveProgress(true);
    // the file playing or asked for stays listed whatever its type
    const QString named = !file.isEmpty() ? file
                          : holdsCurrent && QFileInfo(prevLink).absolutePath() == path && QFile::exists(prevLink) ? prevLink : path;

    logInfo() << "Player" << "Directory" << path << "has changed";
    deregisterPlaylist(playlist);
    beginResetModel();
    const bool loaded = LocalMedia::loadFolder(QUrl::fromLocalFile(named), playlist,
                                                [this](const QString &p) { return !find(p).isNull(); }, 0, 5);
    if (loaded) applyLocalResume(playlist);
    endResetModel();
    if (loaded) {
        registerPlaylist(playlist);
        if (m_episodeResume) m_episodeResume(playlist);
        const auto rebuilt = [this, &playlist](const QString &link) {
            QSharedPointer<PlaylistItem> again;
            visitListNodes(playlist, [&](const QSharedPointer<PlaylistItem> &node) {
                if (const int i = again ? -1 : node->indexOf(link); i >= 0 && !node->at(i)->isList())
                    again = node->at(i);
            });
            return again;
        };
        if (wasStopped) m_stoppedItem = rebuilt(stopped->link);
        if (holdsCurrent) {
            if (const auto again = rebuilt(prevLink)) {
                // a rebuilt same episode keeps what it counted, or crossing the mark counts twice
                const bool completed = m_currentCompleted;
                setCurrentItem(again);
                m_currentCompleted = completed;
                again->markedWatched = currentItem->markedWatched;
                again->markedUnwatched = currentItem->markedUnwatched;
            } else {
                m_playPrivate = m_private;
                setCurrentItem(playlist->currentItem());
                loadItem(playlist);
            }
        } else {
            setCurrentItem(m_currentItem.toStrongRef());
        }
        return;
    }

    logInfo() << "Player" << "Failed to reload folder" << playlist->link;
    if (auto *mpv = MpvPlayer::instance(); mpv && holdsCurrent) mpv->pause();
    auto parent = playlist->parent();
    if (!parent) return;
    int plRow = playlist->row();
    beginRemoveRows(indexFor(parent.data()), plRow, plRow);
    parent->removeOne(playlist);
    endRemoveRows();
    setCurrentItem(m_currentItem.toStrongRef());
}

void Playlist::applyLocalResume(const QSharedPointer<PlaylistItem> &playlist) {
    if (!m_localResume || !playlist) return;
    visitListNodes(playlist, [this](const QSharedPointer<PlaylistItem> &node) {
        if (!node->isLocalDir()) return;
        const auto rows = m_localResume(node->link);
        if (rows.isEmpty()) return;

        QHash<QString, int> indexByPath;
        const auto &children = node->children();
        for (int i = 0; i < children.size(); ++i)
            if (!children[i]->isList()) indexByPath.insert(children[i]->link, i);
        if (indexByPath.isEmpty()) return;

        QStringList stale;
        int resumeIndex = -1;
        for (const auto &[path, progress] : rows) {
            const auto it = indexByPath.constFind(path);
            if (it == indexByPath.constEnd()) { stale << path; continue; }
            children[*it]->setMark(progress);
            if (resumeIndex < 0) resumeIndex = *it;
        }
        if (resumeIndex >= 0) {
            const int next = node->continueFrom(resumeIndex, Settings::instance().watchedFraction());
            if (!children[next]->isList()) resumeIndex = next;
        }

        if (node->currentIndex() == -1 && resumeIndex >= 0) node->setCurrentIndex(resumeIndex);
        if (!stale.isEmpty()) emit localProgressStale(stale);
    });
}

void Playlist::visitListNodes(const QSharedPointer<PlaylistItem> &root, const PlaylistVisitor &visitor) {
    QList<QSharedPointer<PlaylistItem>> queue{root};
    for (int front = 0; front < queue.size(); ++front) {
        const auto item = queue.at(front);
        visitor(item);
        for (const auto &child : item->children())
            if (child->isList())
                queue.append(child);
    }
}

void Playlist::registerPlaylist(const QSharedPointer<PlaylistItem> &playlist) {
    if (!playlist || !playlist->isList() || find(playlist->link)) return;
    visitListNodes(playlist, [this](const QSharedPointer<PlaylistItem> &item) {
        m_byLink.insert(item->link, QWeakPointer<PlaylistItem>(item));
        if (item->isLocalDir())
            m_folderWatcher.addPath(item->link);
    });
}

void Playlist::deregisterPlaylist(const QSharedPointer<PlaylistItem> &playlist) {
    if (!playlist || !m_byLink.contains(playlist->link)) return;
    visitListNodes(playlist, [this](const QSharedPointer<PlaylistItem> &item) {
        m_byLink.remove(item->link);
        item->queued.clear();
        if (item->isLocalDir())
            m_folderWatcher.removePath(item->link);
    });
}

QModelIndex Playlist::currentChild(const QModelIndex &idx) const {
    auto currentPlaylist = static_cast<PlaylistItem*>(idx.internalPointer());
    if (!currentPlaylist) return QModelIndex();
    int index = currentPlaylist->currentIndex();
    if (!currentPlaylist->isValidIndex(index)) index = 0;
    if (!currentPlaylist->isValidIndex(index)) return QModelIndex();
    return createIndex(index, 0, currentPlaylist->at(index).data());
}

QString Playlist::currentShowName() const {
    auto cur = m_currentItem.toStrongRef();
    auto parent = cur ? cur->parent() : nullptr;
    return parent ? parent->name : QString();
}

QString Playlist::currentItemName() const {
    auto cur = m_currentItem.toStrongRef();
    return cur ? cur->displayName : QString();
}

QString Playlist::currentItemLink() const {
    auto cur = m_currentItem.toStrongRef();
    return cur ? cur->link : QString();
}

QString Playlist::currentFile() const {
    const auto item = m_currentItem.toStrongRef();
    const auto list = item ? item->parent() : nullptr;
    return list ? fileOf(*item, *list) : QString();
}

QString Playlist::watchedFile() const {
    const auto item = m_currentItem.toStrongRef();
    // a mark can be undone after the last look at the time
    const bool still = item && (item->markedWatched || (m_currentCompleted && item->progress() >= Settings::instance().watchedFraction()));
    return still ? currentFile() : QString();
}

bool Playlist::uses(const QString &file) const {
    const auto same = [&file](const QString &other) { return file.compare(other, Qt::CaseInsensitive) == 0; };
    return same(currentFile()) || same(m_downloadFor.file) || (m_loadingItem && same(m_loadingItem->link))
           || (m_pendingItem && same(m_pendingItem->link));
}

QSharedPointer<PlaylistItem> Playlist::upNext() const {
    const auto current = m_currentItem.toStrongRef();
    const auto list = current ? current->parent() : nullptr;
    if (!list) return {};
    return beside(*current, 1);
}

QString Playlist::nextItemName() const {
    const auto next = upNext();
    return !next ? QString() : next->isList() ? next->name : next->displayName.simplified();
}

QString Playlist::nextItemLink() const {
    const auto next = upNext();
    return next ? next->link : QString();
}

static PlaylistItem *providerShowOf(PlaylistItem *item) {
    for (PlaylistItem *p = item; p; p = p->parent().data())
        if (p->isList() && p->provider()) return p;
    return nullptr;
}

QVariantList Playlist::stills(const QString &link) const {
    QVariantList shots;
    const auto list = find(link);
    for (int row = 0; list && row < list->count(); ++row)
        if (const auto item = list->at(row); item && !item->isList() && !item->extra && !item->preview && !item->thumbnail.isEmpty())
            shots << QVariantMap{{"row", row}, {"number", item->number}, {"name", item->name}, {"image", item->thumbnail}};
    return shots;
}

static QVariantMap factsOf(PlaylistItem &item, const PlaylistItem &list) {
    const PlaylistItem *show = providerShowOf(&item);
    const QString name = item.number > -1 ? item.name : item.displayName;
    return {{"title", list.name}, {"provider", show ? show->provider()->name() : QString()},
            {"number", item.titled ? -1 : item.number}, {"season", item.season},
            {"count", int(std::count_if(list.children().cbegin(), list.children().cend(), [](const auto &row) { return !row->preview && !row->extra; }))},
            {"extra", item.extra}, {"name", name == list.name ? QString() : name}, {"aired", item.titled ? item.airedAt : 0}};
}

QVariantMap Playlist::asked() const {
    // newer than an episode still being cancelled
    if (!m_appendAsked.isEmpty()) return m_appendAsked;
    if (!m_awaited.isEmpty()) return m_awaited;
    if (!m_checking.isEmpty()) return {{"title", m_checking}};
    const auto item = m_loadingItem ? m_loadingItem : m_pendingItem;
    if (!item) return {};
    const auto list = item->parent() && !item->isList() ? item->parent() : item;
    QVariantMap facts = item->isList() ? QVariantMap{{"title", list->name}} : factsOf(*item, *list);
    facts.insert(QStringLiteral("link"), list->link);
    facts.insert(QStringLiteral("servers"), m_serversTried);
    return facts;
}

QVariantMap Playlist::nowPlaying() const {
    const auto item = m_currentItem.toStrongRef();
    const auto list = item ? item->parent() : nullptr;
    if (!list) return {};
    QStringList path;
    for (auto p = list->parent(); p && p != m_root; p = p->parent()) path.prepend(p->name);
    QVariantMap facts = factsOf(*item, *list);
    facts.insert(QStringLiteral("path"), path.join(QStringLiteral(" / ")));
    facts.insert(QStringLiteral("server"), m_serverListModel.currentName());
    return facts;
}

QVariantMap Playlist::rowAt(const QModelIndex &index) const {
    auto *item = index.isValid() ? static_cast<PlaylistItem *>(index.internalPointer()) : nullptr;
    if (!item) return {};
    PlaylistItem *show = providerShowOf(item);
    const bool list = item->isList();
    return {{"name", data(index, Qt::DisplayRole)}, {"list", list}, {"local", item->isLocalDir()}, {"link", item->link},
            {"watched", data(index, IsWatchedRole)}, {"removable", canRemove(item)},
            {"pageUrl", !show ? QString() : list ? show->provider()->showUrl(show->link) : show->provider()->episodeUrl(*item)},
            {"showLink", show ? show->link : QString()}, {"provider", show ? show->provider()->name() : QString()},
            {"title", show ? show->name : QString()}};
}

// the list right under the root that holds it
static QSharedPointer<PlaylistItem> topOf(QSharedPointer<PlaylistItem> item, const QSharedPointer<PlaylistItem> &root) {
    while (item && item->parent() != root) item = item->parent();
    return item;
}

int Playlist::homeRow() const {
    for (const auto &item : {m_currentItem.toStrongRef(), stepOrigin()})
        if (const auto list = topOf(item, m_root)) return list->row();
    return m_root->isEmpty() ? -1 : 0;
}

QVariantMap Playlist::listAt(int row) const {
    const auto list = m_root->at(row);
    if (!list) return {};
    auto at = m_currentItem.toStrongRef();
    for (const auto &item : {at, stepOrigin(), list})
        if (at = item; at && topOf(at, m_root) == list) break;
    while (at && at->isList() && !at->isEmpty()) at = at->startsAt(Settings::instance().watchedFraction());
    const PlaylistItem *show = providerShowOf(list.data());
    QVariantMap facts = at && at->parent() ? factsOf(*at, *at->parent()) : QVariantMap{};
    facts.insert({{"row", row}, {"title", list->name}, {"link", show ? show->link : QString()}, {"provider", show ? show->provider()->name() : QString()},
                  {"key", list->link}, {"local", list->isLocalDir()}, {"removable", canRemove(list.data())}});
    return facts;
}

QVariantList Playlist::coming() const {
    QVariantList shows;
    if (!m_queueAsked.isEmpty()) shows << m_queueAsked;
    for (const auto &next : m_pendingAppends) shows << askedOf(next.show);
    return shows;
}

QString Playlist::currentShowLink() const {
    auto cur = m_currentItem.toStrongRef();
    PlaylistItem *show = cur ? providerShowOf(cur.data()) : nullptr;
    return show ? show->link : QString();
}

static QString filmName(const QString &file) {
    static const QRegularExpression separators(QStringLiteral("[._]+"));
    static const QRegularExpression rest(QStringLiteral("[\\s(\\[]+(?:(?:19|20)\\d{2}|%1)\\b.*$").arg(LocalMedia::kReleaseTags),
                                         QRegularExpression::CaseInsensitiveOption);
    return QFileInfo(file).completeBaseName().replace(separators, QStringLiteral(" ")).remove(rest).simplified();
}

static SubDl::Hints localSubtitleHints(const PlaylistItem &item) {
    static const QRegularExpression seasonFolder(QStringLiteral(R"(^(?:season|s)\s*(\d+)$)"),
                                                 QRegularExpression::CaseInsensitiveOption);
    auto folder = item.parent();
    int season = item.season;
    if (const auto match = seasonFolder.match(folder ? folder->name : QString()); match.hasMatch() && folder->parent()) {
        if (season <= 0) season = match.captured(1).toInt();
        folder = folder->parent();
    }
    const int episode = int(item.number);
    const bool numbered = episode > 0 && QRegularExpression(QStringLiteral(R"((?<!\d)0*%1(?!\d))").arg(episode))
                                             .match(QFileInfo(item.link).fileName()).hasMatch();
    if (!numbered) return {.show = filmName(item.link), .episodeTitle = item.name};
    // the folder may be Downloads, so the name in the file comes first
    const SubDl::Query named = SubDl::ofFile(QFileInfo(item.link).completeBaseName(), episode);
    return {.show = !named.title.isEmpty() ? named.title : folder ? folder->name : QString(), .episodeTitle = item.name,
            .season = season > 0 ? season : named.season, .episode = episode};
}

static SubDl::Hints subtitleHintsOf(PlaylistItem &item) {
    if (item.isList()) return {};
    const PlaylistItem *show = providerShowOf(&item);
    if (!show) return localSubtitleHints(item);
    const QString tmdb = show->provider()->tmdbRef(show->link);
    // one episode out so far does not make a series a film where its number says so
    const bool film = tmdb.startsWith(QLatin1String("movie/")) || (show->episodeCount() <= 1 && !tmdb.startsWith(QLatin1String("tv/")));
    const bool whole = item.number >= 0 && item.number == std::floor(item.number);
    return {show->name, tmdb, item.name, film ? 0 : item.season, film || !whole ? 0 : int(item.number),
            TrackLanguage::of(show->spoken.isEmpty() ? show->provider()->spokenLanguage() : show->spoken)};
}

QVariantMap Playlist::subtitleHints() const {
    const auto current = m_currentItem.toStrongRef();
    if (!current) return {};
    const SubDl::Hints hints = subtitleHintsOf(*current);
    return {{"show", hints.show}, {"title", hints.episodeTitle}, {"tmdb", hints.tmdb}, {"season", hints.season},
            {"episode", hints.episode}, {"spoken", hints.spoken}, {"issue", danmakuVideoOf(*current).variety.label}};
}

DanmakuFind::Wanted Playlist::danmakuVideoOf(PlaylistItem &item) {
    DanmakuFind::Wanted video;
    video.hints = subtitleHintsOf(item);
    const PlaylistItem *show = providerShowOf(&item);
    if (show) {
        video.native = show->native;
        video.year = show->year;
        video.kind = show->kind;
    }
    const auto list = item.parent();
    if (!list) return video;
    video.malId = Settings::instance().choice(list->link, Choice::SkipShow).toInt();
    for (const auto &row : list->children()) {
        if (row->extra || row->preview || row->season != item.season || row->number < 1 || row->number != std::floor(row->number)) continue;
        const int number = int(row->number);
        video.first = video.last == 0 ? number : qMin(video.first, number);
        video.last = qMax(video.last, number);
    }
    if (!item.titled) return video;
    // 高糖纯享 is of a variety show only beside its issues
    const bool issues = item.extra && std::any_of(list->children().cbegin(), list->children().cend(), [](const auto &row) {
        return !row->extra && row->titled && VarietyTitle::parse(row->name).variety;
    });
    video.variety = VarietyTitle::parse(item.name, issues);
    if (item.airedAt > 0) {
        video.variety.variety = true;
        video.variety.label = item.name;
        video.variety.date = QDateTime::fromSecsSinceEpoch(item.airedAt, QTimeZone::UTC).date();
    }
    // an extra that names no issue (加更版) belongs to the one it follows
    if (video.variety.variety && video.variety.issue < 0 && item.extra)
        for (int i = item.row() - 1; i >= 0 && video.variety.issue < 0; --i)
            if (const auto &before = list->at(i); !before->extra) video.variety.issue = VarietyTitle::parse(before->name).issue;
    return video;
}

void Playlist::tellPlayer(PlaylistItem &item) {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    const auto parent = item.parent();
    mpv->setShowKey(parent ? parent->link : item.link);
    mpv->setEpisodeKey(item.link);
    const PlaylistItem *show = providerShowOf(&item);
    mpv->subtitles()->setHints(subtitleHintsOf(item), show ? !show->provider()->burnsSubtitles() : (item.type & PlaylistItem::Local) != 0);
    // the platforms have anime and Chinese shows, and whatever was found there by hand
    static const QStringList kKnown{QString(), QStringLiteral("ja"), QStringLiteral("zh")};
    const DanmakuFind::Wanted video = danmakuVideoOf(item);
    mpv->danmakuFinder()->setVideo(video, (show || (item.type & PlaylistItem::Local)) && (!item.extra || video.variety.variety) && !item.preview
                                              && (kKnown.contains(video.hints.spoken) || !mpv->subtitles()->prefs().comments.isEmpty()),
                                    show ? show->provider()->name() : QString());
}

QString Playlist::currentShowProvider() const {
    auto cur = m_currentItem.toStrongRef();
    PlaylistItem *show = cur ? providerShowOf(cur.data()) : nullptr;
    return show && show->provider() ? show->provider()->name() : QString();
}

int Playlist::rowCount(const QModelIndex &parent) const {
    if (parent.column() > 0) return 0;
    PlaylistItem *parentItem = parent.isValid()
                                   ? static_cast<PlaylistItem*>(parent.internalPointer())
                                   : m_root.data();
    return parentItem->count();
}

QModelIndex Playlist::index(int row, int column, const QModelIndex &parent) const {
    if (!hasIndex(row, column, parent)) return QModelIndex();
    PlaylistItem *parentItem = parent.isValid()
                                   ? static_cast<PlaylistItem*>(parent.internalPointer())
                                   : m_root.data();
    auto childItem = parentItem->at(row).data();
    return childItem ? createIndex(row, column, childItem) : QModelIndex();
}

QModelIndex Playlist::parent(const QModelIndex &childIndex) const {
    if (!childIndex.isValid()) return QModelIndex();
    auto *childItem = static_cast<PlaylistItem*>(childIndex.internalPointer());
    auto parentItem = childItem ? childItem->parent() : nullptr;
    if (!parentItem || parentItem.get() == m_root.data())
        return QModelIndex();
    return createIndex(parentItem->row(), 0, parentItem.data());
}

QVariant Playlist::data(const QModelIndex &index, int role) const {
    if (!index.isValid()) return QVariant();
    auto *item = static_cast<PlaylistItem*>(index.internalPointer());
    if (!item) return QVariant();

    switch (role) {
    case Qt::DisplayRole:
        return item->isList() ? item->name : item->displayName;
    case IndexRole:
        return index;
    case IsLoadingRole:
        return m_loadingItem && m_loadingItem.data() == item;
    case IsCurrentIndexRole: {
        auto parent = item->parent();
        if (!parent || parent->currentIndex() == -1) return false;
        return parent->currentIndex() == item->row();
    }
    case IsDeletableRole:
        return canRemove(item);
    case IsLocalRole:
        return item->isLocalDir();
    case ProgressRole:
        return item->progress();
    case LinkRole:
        return item->link;
    case LineRole: {
        // an extra that names no issue (加更版) says the one of the episode it follows
        if (const auto list = item->parent(); list && item->extra && item->titled && VarietyTitle::parse(item->name, true).issue < 0)
            for (int i = item->row() - 1; i >= 0; --i)
                if (const auto before = list->at(i); !before->extra && !before->preview && before->titled) {
                    const VarietyTitle issue = VarietyTitle::parse(before->name, true);
                    if (issue.issue < 0) break;
                    return QString(issue.head() + QLatin1Char(' ') + item->name);
                }
        if (item->upTo > 0) return tr("Episode %1").arg(item->name);
        if (item->isList() || item->titled || item->number < 0) return item->isList() ? item->name : item->displayName;
        return item->name.isEmpty() ? tr("Episode %1").arg(item->number) : QStringLiteral("%1. %2").arg(item->number).arg(item->name);
    }
    case StillRole:
        return item->isList() ? QString() : item->thumbnail;
    case PicturedRole: {
        const auto list = item->parent();
        return list && !item->isList()
               && std::any_of(list->children().cbegin(), list->children().cend(), [](const auto &row) { return !row->thumbnail.isEmpty(); });
    }
    case AiredRole:
        return item->airedAt;
    case SeasonRole: {
        const auto list = item->parent();
        if (!list || item->isList() || item->season <= 0 || item->extra) return 0;
        if (item->row() > 0) return list->at(item->row() - 1)->season != item->season ? item->season : 0;
        const auto &rows = list->children();
        return std::any_of(rows.cbegin(), rows.cend(), [item](const auto &row) { return row->season > 0 && !row->extra && row->season != item->season; })
                   ? item->season : 0;
    }
    case IsWatchedRole: {
        if (item->isList()) return false;
        auto parent = item->parent();
        return parent && parent->isWatched(item->row(), parent->placeIndex(), Settings::instance().watchedFraction());
    }
    default:
        return QVariant();
    }
}

bool Playlist::isFilteredOut(const QModelIndex &index, const QString &filter) const {
    auto *item = index.isValid() ? static_cast<PlaylistItem*>(index.internalPointer()) : nullptr;
    if (!item || item->isList()) return false;
    if (item->extra && !Settings::instance().showExtras() && m_currentItem.toStrongRef().data() != item && m_loadingItem.data() != item) return true;
    if (filter.isEmpty()) return false;
    const QString text = Hans::fold(filter.trimmed());
    bool numeric = false;
    const float asked = text.toFloat(&numeric);
    // a number finds that episode alone, or titles holding it; an unnumbered row carries -1
    if (numeric && item->number >= 0 && item->number == asked) return false;
    return !Hans::fold(numeric ? item->name : item->displayName).contains(text, Qt::CaseInsensitive);
}

QHash<int, QByteArray> Playlist::roleNames() const {
    return {
        {IndexRole, "index"},
        {Qt::DisplayRole, "display"},
        {IsCurrentIndexRole, "isCurrentIndex"},
        {IsDeletableRole, "isDeletable"},
        {LinkRole, "link"},
        {IsWatchedRole, "isWatched"},
        {IsLocalRole, "isLocal"},
        {ProgressRole, "progress"},
        {IsLoadingRole, "isLoading"},
        {LineRole, "line"},
        {StillRole, "still"},
        {PicturedRole, "pictured"},
        {AiredRole, "aired"},
        {SeasonRole, "newSeason"},
    };
}
void Playlist::openResolved(Source &info) {
    auto *mpv = MpvPlayer::instance();
    if (!mpv) return;
    const auto current = m_currentItem.toStrongRef();
    const auto target = m_loadingItem ? m_loadingItem : current;
    if (m_loadingItem) tellPlayer(*m_loadingItem);
    if (const Resume resume = std::exchange(m_resume, {}); target && resume.link == target->link) {
        if (resume.at > 0) {
            info.startSeconds = resume.at;
            info.progress = 0;
        } else if (resume.fraction >= 0) {
            info.startSeconds = 0;
            info.progress = resume.fraction;
        }
    }
    // the old server plays on while the new one resolves, so resume at its time
    if (target && target == current && info.startSeconds > 0 && mpv->progressing())
        info.startSeconds = mpv->preciseTime();
    // it plays on while the next one resolves, so save where it is now
    if (target != current) {
        saveProgress(true);
        keepFrame();
    }
    m_held = m_playRequested = false;
    mpv->open(info, std::exchange(m_openPaused, false));
    if (info.holed && target && std::exchange(m_holedTold, target->link) != target->link)
        MainWindow::instance().reportWarning(tr("%1 has lost parts of this video, so playback may skip. Another provider "
                                                "may have it whole.").arg(m_serverListModel.currentName()), tr("Servers"));
    m_openedInfo = info;
    m_openedGeneration = mpv->openGeneration();
    if (m_loadingItem) m_loadingGeneration = m_openedGeneration;
}
