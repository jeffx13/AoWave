#include "library/progresssync.h"
#include "app/logger.h"
#include "app/settings.h"
#include "net/client.h"
#include "providers/showdata.h"
#include "providers/provider.h"
#include <QDateTime>
#include <QTimer>
#include <QtConcurrent/QtConcurrentRun>
#include <cmath>

// reads of the account's place before pushes go ahead without one
static constexpr int kReadTries = 3;

ProgressSync::ProgressSync(QObject *parent) : QObject(parent) {
    connect(&m_watcher, &QFutureWatcher<Outcome>::finished, this, [this]() {
        apply(m_watcher.result());
        const FollowUp next = std::exchange(m_followUp, {});
        if (const auto item = next.item.toStrongRef()) push(item, next.seconds, next.duration);
    });
}

ProgressSync::~ProgressSync() {
    m_cancel.cancel();
    m_reconciles.waitAll("Progress reconcile");
    disconnect(&m_watcher, nullptr, this, nullptr);
    waitFor(m_watcher, "Progress sync");
    if (m_watcher.future().resultCount() > 0) apply(m_watcher.result());
}

void ProgressSync::push(const QSharedPointer<PlaylistItem> &item, double seconds, double duration) {
    auto playlist = item->parent();
    Provider *provider = playlist ? playlist->provider() : nullptr;
    WatchHistory *history = provider ? provider->watchHistory() : nullptr;
    if (!history || !(item->type & PlaylistItem::Online) || !Settings::instance().bilibiliSync()) return;

    const QString service = provider->name();
    const QString link = item->link;
    Library::SyncState state = m_hooks.read ? m_hooks.read(link, service) : Library::SyncState{};
    if (state.valid && seconds + 5.0 < state.pushedPos) return;
    // the account's place is read again first, so an older one here does not overwrite it
    if (const int tries = m_unanswered.value(link); tries > 0 && tries < kReadTries) {
        if (m_hooks.queue) m_hooks.queue(link, service, seconds, duration);
        m_queuedSince.insert(link);
        return;
    }
    // the outbox keeps it across a quit; the follow-up sends it once the running push ends
    if (m_watcher.isRunning()) {
        if (m_hooks.queue) m_hooks.queue(link, service, seconds, duration);
        m_queuedSince.insert(link);
        m_followUp = {item, seconds, duration};
        return;
    }
    m_queuedSince.clear();

    const QList<Library::OutboxEntry> pending =
        m_hooks.pending ? m_hooks.pending(service) : QList<Library::OutboxEntry>{};

    m_watcher.setFuture(QtConcurrent::run(
        [history, service, link, seconds, duration, state, pending, cancel = m_cancel]() {
            Outcome outcome{service, {}, link, seconds, duration, false, state};
            Client client(cancel, false);
            try {
                constexpr int kReplayPerPush = 3;
                int replayed = 0;
                for (const Library::OutboxEntry &entry : pending) {
                    if (cancel.isCancelled()) return outcome;
                    if (entry.episodeLink == link) continue;
                    if (replayed++ == kReplayPerPush) break;
                    if (!history->reportProgress(&client, entry.episodeLink, entry.seconds, entry.duration)) break;
                    outcome.delivered.append(entry);
                }
                if (cancel.isCancelled()) return outcome;

                outcome.pushed = history->reportProgress(&client, link, seconds, duration);
            } catch (const std::exception &e) {
                logWarn() << "Sync" << "progress sync failed:" << e.what();
                return outcome;
            }
            if (outcome.pushed) {
                for (const Library::OutboxEntry &entry : pending)
                    if (entry.episodeLink == link) outcome.delivered.append(entry);
                outcome.state.pushedPos = seconds;
                outcome.state.basePos = seconds;
                outcome.state.baseServerAt = QDateTime::currentSecsSinceEpoch() + history->clockSkew();
                outcome.state.valid = true;
            }
            return outcome;
        }));
}

void ProgressSync::apply(const Outcome &outcome) {
    if (m_hooks.delivered)
        for (const Library::OutboxEntry &entry : outcome.delivered)
            m_hooks.delivered(outcome.service, entry);
    if (outcome.pushed) {
        if (m_hooks.write) m_hooks.write(outcome.link, outcome.service, outcome.state);
    } else if (m_hooks.queue && !m_queuedSince.contains(outcome.link)) {
        // one not tried, cancelled by a quit, waits in the outbox too; a place queued for it since is newer
        m_hooks.queue(outcome.link, outcome.service, outcome.seconds, outcome.duration);
    }
}

void ProgressSync::opened(const QSharedPointer<PlaylistItem> &item) {
    auto playlist = item->parent();
    if (!playlist || !(item->type & PlaylistItem::Online)) return;
    // each opening reads the account's place again, since another device may have moved it
    m_reconciled.remove(item->link);
    m_unanswered.remove(item->link);
    ++m_opens[item->link];
    if (m_hooks.playedAt) m_playedAt.insert(item->link, m_hooks.playedAt(playlist->link, item->row()));
}

void ProgressSync::readUnanswered(const QString &link) {
    if (++m_unanswered[link] >= kReadTries) {
        m_playedAt.remove(link);
        return;
    }
    QTimer::singleShot(std::chrono::seconds(30), this, [this, link]() { m_reconciled.remove(link); });
}

void ProgressSync::reconcile(const QSharedPointer<PlaylistItem> &item, double openedPos, double nowPos, double duration) {
    auto playlist = item->parent();
    Provider *provider = playlist ? playlist->provider() : nullptr;
    WatchHistory *history = provider ? provider->watchHistory() : nullptr;
    if (!history || !(item->type & PlaylistItem::Online)
        || duration <= 0 || !Settings::instance().bilibiliSync() || !m_hooks.read) return;

    const QString service = provider->name();
    const QString link = item->link;
    if (m_reconciled.contains(link)) return;
    m_reconciled.insert(link);

    const double localPos = m_unanswered.value(link) > 0 ? nowPos : openedPos;
    const int open = m_opens.value(link);
    const qint64 playedAt = m_playedAt.value(link);
    const Library::SyncState state = m_hooks.read(link, service);
    const double watched = Settings::instance().watchedFraction() * duration;

    m_reconciles.add(QtConcurrent::run(
        [this, history, service, link, localPos, open, playedAt, duration, state, watched,
         cancel = m_cancel]() mutable {
        Client client(cancel, false);
        const WatchHistory::RemoteProgress remote = history->fetchProgress(&client, link);
        if (cancel.isCancelled()) return;
        const bool answered = remote.answered || remote.valid;
        QMetaObject::invokeMethod(this, [this, link, open, answered]() {
            if (m_opens.value(link) != open) return;
            if (!answered) return readUnanswered(link);
            m_unanswered.remove(link);
            m_playedAt.remove(link);
        }, Qt::QueuedConnection);
        if (!remote.valid) return;

        constexpr double kEpsilon = 5.0;
        const bool localMoved  = std::abs(localPos - state.basePos) > kEpsilon;
        const bool remoteMoved = std::abs(remote.seconds - state.basePos) > kEpsilon;
        if (!localMoved && !remoteMoved) return;

        double winner = localPos;
        if (!localMoved)       winner = remote.seconds;
        else if (!remoteMoved) winner = localPos;
        else {
            const bool localDone = localPos >= watched, remoteDone = remote.seconds >= watched;
            if (localDone != remoteDone) {
                winner = localDone ? localPos : remote.seconds;
            } else {
                const qint64 localAt = playedAt > 0 ? playedAt + history->clockSkew() : 0;
                const bool remoteNewer = remote.serverAt > localAt + 60;
                const bool localNewer  = localAt > remote.serverAt + 60;
                if (remoteNewer && remote.seconds < localPos)      winner = remote.seconds;
                else if (localNewer && localPos < remote.seconds)  winner = localPos;
                else winner = std::max(localPos, remote.seconds);
            }
        }

        const bool reported = std::abs(winner - remote.seconds) <= kEpsilon
                              || history->reportProgress(&client, link, winner, duration);

        Library::SyncState next = state;
        next.basePos = winner;
        next.baseServerAt = remote.serverAt;
        next.pushedPos = winner;
        next.valid = true;
        QMetaObject::invokeMethod(this, [this, link, open, service, next, winner, localPos, duration, reported]() {
            if (m_opens.value(link) != open) return;
            if (reported) {
                if (m_hooks.write) m_hooks.write(link, service, next);
            } else if (m_hooks.queue) {
                m_hooks.queue(link, service, winner, duration);
            }
            if (std::abs(winner - localPos) > 5.0) emit remoteResumeResolved(link, winner);
        }, Qt::QueuedConnection);
    }));
}
