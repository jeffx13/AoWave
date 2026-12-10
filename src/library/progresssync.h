#pragma once
#include <QFutureWatcher>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QSharedPointer>
#include <functional>
#include "app/async.h"
#include "library/library.h"

class PlaylistItem;

// workers call the provider; hooks write the db on the GUI thread
class ProgressSync : public QObject {
    Q_OBJECT
public:
    struct Hooks {
        std::function<Library::SyncState(const QString &, const QString &)> read;
        std::function<void(const QString &, const QString &, const Library::SyncState &)> write;
        std::function<void(const QString &, const QString &, double, double)> queue;
        std::function<QList<Library::OutboxEntry>(const QString &)> pending;
        std::function<void(const QString &, const Library::OutboxEntry &)> delivered;
        std::function<qint64(const QString &, int)> playedAt;
    };

    explicit ProgressSync(QObject *parent = nullptr);
    ~ProgressSync() override;

    void setHooks(Hooks hooks) { m_hooks = std::move(hooks); }

    void push(const QSharedPointer<PlaylistItem> &item, double seconds, double duration);
    // before history stamps the episode as played now
    void opened(const QSharedPointer<PlaylistItem> &item);
    // the first read compares the place the episode opened at, a retried one the place now
    void reconcile(const QSharedPointer<PlaylistItem> &item, double openedPos, double nowPos, double duration);

signals:
    void remoteResumeResolved(QString episodeLink, double seconds);

private:
    struct Outcome {
        QString service;
        QList<Library::OutboxEntry> delivered;
        QString link;
        double seconds = 0, duration = 0;
        bool pushed = false;
        Library::SyncState state;
    };
    void apply(const Outcome &outcome);
    void readUnanswered(const QString &link);

    Hooks                   m_hooks;
    CancelToken             m_cancel;
    QFutureWatcher<Outcome> m_watcher;
    RunSet                  m_reconciles;
    QSet<QString>           m_reconciled;
    QHash<QString, qint64>  m_playedAt;
    QHash<QString, int>     m_unanswered;   // reads of an episode's place that got no answer
    QHash<QString, int>     m_opens;        // an answer for an earlier opening is stale
    struct FollowUp { QWeakPointer<PlaylistItem> item; double seconds = 0, duration = 0; };
    FollowUp                m_followUp;
    QSet<QString>           m_queuedSince;  // episodes queued while the running push went on
};
