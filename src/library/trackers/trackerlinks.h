#pragma once
#include "library/library.h"
#include "library/trackers/tracker.h"
#include <QObject>
#include <QVariantMap>
#include <functional>
#include <optional>

class TrackerLinks : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString inView MEMBER m_inView)
public:
    using Row = Library::TrackerRow;
    using Rows = QList<Row>;

    // counted through all seasons
    struct Show {
        QString link, title;
        // 0 while its list is not there
        int first = 0, last = 0;
        QList<int> starts;
        Tracker::Place watched;
        // neither where the site does not say, as for most anime
        bool film = false, series = false;
        int year = 0;
        QString tmdb;
    };

    TrackerLinks(Library &library, TrackerList &trackers, QObject *parent = nullptr);
    std::function<Show(const QString &link)> showOf;
    std::function<bool(const QString &link, int through)> isUnmarked;
    QString inView() const { return m_inView; }

    Q_INVOKABLE QVariantList rows(const QString &show, const QString &service) const;
    Q_INVOKABLE QVariantMap entry(const QString &show, const QString &service) const;
    Q_INVOKABLE int missing(const QString &show, const QString &service) const;
    Q_INVOKABLE int numberIn(const QString &show, const QVariantMap &entry, const QString &service) const;
    Q_INVOKABLE bool busy(const QString &show, const QString &service) const { return m_busy.contains(key(show, service)) || m_picked.contains(key(show, service)); }

    Q_INVOKABLE void load(const QString &service, const QString &show, const QString &remoteId) { m_trackers.load(service, show, remoteId); }
    Q_INVOKABLE void link(const QString &service, const QString &show, const QString &remoteId, const QString &instead = {});
    Q_INVOKABLE void add(const QString &service, const QString &show, const QString &remoteId);
    Q_INVOKABLE void remove(const QString &service, const QString &show, const QString &remoteId);
    Q_INVOKABLE void unlink(const QString &service, const QString &show);
    // drops every link to the entry; it leaves the site only with erase, once the Undo has passed
    Q_INVOKABLE int takeOff(const QString &service, const QString &remoteId);
    Q_INVOKABLE void erase(int change);
    Q_INVOKABLE void setBegins(const QString &service, const QString &show, const QString &remoteId, int episode);
    Q_INVOKABLE void undo(int change);

    // the likeliest of a search's results as at, and as sure whether it needs no look
    Q_INVOKABLE QVariantMap choose(const QString &show, const QVariantList &results) const;

    Q_INVOKABLE int unfinished(const QString &show, const QString &service) const;
    Q_INVOKABLE void complete(const QString &show, const QString &service);

    Q_INVOKABLE void sync(const QString &service, const QString &show, const QString &remoteId);
    Q_INVOKABLE void replay(const QString &show);
    Q_INVOKABLE void letBe(const QString &show);

    void settle(const QString &show);
    void push(const QString &show, const Tracker::Place &episode);
    void moved(const Show &show);

    struct Placed { qsizetype at; int begins; bool operator==(const Placed &) const = default; };
    static QList<Placed> lineUp(const QList<Tracker::Season> &series, const Row &linked, const Show &show);
    static std::pair<QString, int> beside(const QString &first, const QString &whole);

signals:
    void changed(const QString &show);
    void busyChanged(const QString &show);
    // emitted once what the same TrackerList signal says is stored
    void entryLoaded(const QString &tracker, const QString &show, const QVariantMap &entry);
    void pushFinished(const QString &tracker, const QString &show, bool ok, const QString &error, const QVariantMap &entry, bool automatic);
    void told(const QString &message, int change);
    void seenAgain(const QString &show, const QString &title);

private:
    static QString key(const QString &show, const QString &service) { return service + QLatin1Char('\n') + show; }
    struct Before { QString show, service; Rows rows; bool unlinked = false; std::optional<Rows> along; Row gone; };
    Before stateOf(const QString &show, const QString &service) const;
    int remember(const QString &show, const QString &service, bool alone = false);
    void restore(const Before &before);
    void store(const QString &show, const QString &service, const Rows &rows, bool unlinked = false);
    // take links the picked entry and returns whether others may follow from it
    void pick(const QString &service, const QString &show, const QString &remoteId, std::function<bool(const Tracker::Entry &)> take);
    Rows toComplete(const QString &show, const QString &service) const;
    bool follows(const QString &show, const QString &service) const;
    void follow(const QString &show);
    void settle(const Show &show);
    void send(const QString &show, const QString &service, const Tracker::Place &episode);
    void sendWaiting(const QString &show);
    void letGo(const QString &show, const QString &service);
    static int placeOf(const Rows &rows, int episode);
    struct Pick { int at = -1; bool sure = false; };
    static Pick choose(const TrackerList &list, const Show &show, const QVariantList &results);
    static QString titleFor(const QString &show, const QString &title, const QString &original);
    static Row rowOf(const Tracker::Entry &entry, const Show &show, int begins);

    Library &m_library;
    TrackerList &m_trackers;
    QHash<int, QList<Before>> m_before;
    int m_changes = 0;
    QSet<QString> m_busy;
    struct Waiting { QString show, service; Tracker::Place episode; };
    QList<Waiting> m_waiting;
    bool m_quitting = false;
    QString m_inView;
    QHash<QString, int> m_tried;
    // the entry asked for last by hand, as an older answer may come after it
    QHash<QString, QString> m_picked;
    QHash<QString, int> m_seenAgain;
};
