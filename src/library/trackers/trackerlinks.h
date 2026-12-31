#pragma once
#include "library/library.h"
#include "library/trackers/tracker.h"
#include <QObject>
#include <QVariantMap>
#include <functional>
#include <optional>

// which episodes of a show each of its tracker entries has, what links them and what is sent to them
class TrackerLinks : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    // the show whose entries are on screen, empty otherwise
    Q_PROPERTY(QString inView MEMBER m_inView)
public:
    using Row = Library::TrackerRow;
    using Rows = QList<Row>;

    // a show's episodes as its site lists them, counted through all seasons
    struct Show {
        QString link, title;
        // 0 while its list is not there
        int first = 0, last = 0;
        QList<int> starts;
        Tracker::Place watched;
        bool film = false;
    };

    TrackerLinks(Library &library, TrackerList &trackers, QObject *parent = nullptr);
    std::function<Show(const QString &link)> showOf;
    // whether that episode no longer counts as watched
    std::function<bool(const QString &link, int through)> isUnmarked;
    QString inView() const { return m_inView; }

    // its entries there, each with its short name, its episodes and whether the user is in it (now)
    Q_INVOKABLE QVariantList rows(const QString &show, const QString &service) const;
    // the one the user is in, else the first; valid is false where there is none
    Q_INVOKABLE QVariantMap entry(const QString &show, const QString &service) const;
    // episodes past the last entry, 0 where that has room
    Q_INVOKABLE int missing(const QString &show, const QString &service) const;
    // the number an entry has for the last episode watched, as entryLoaded gave the entry
    Q_INVOKABLE int numberIn(const QString &show, const QVariantMap &entry, const QString &service) const;
    Q_INVOKABLE bool busy(const QString &show, const QString &service) const { return m_busy.contains(key(show, service)) || m_picked.contains(key(show, service)); }

    Q_INVOKABLE void load(const QString &service, const QString &show, const QString &remoteId) { m_trackers.load(service, show, remoteId); }
    // picked by hand: the show's only entry, or in the place of another
    Q_INVOKABLE void link(const QString &service, const QString &show, const QString &remoteId, const QString &instead = {});
    // one more, from the episode after the last one's
    Q_INVOKABLE void add(const QString &service, const QString &show, const QString &remoteId);
    Q_INVOKABLE void remove(const QString &service, const QString &show, const QString &remoteId);
    // with what other trackers took over from it
    Q_INVOKABLE void unlink(const QString &service, const QString &show);
    // the entries after it move along
    Q_INVOKABLE void setBegins(const QString &service, const QString &show, const QString &remoteId, int episode);
    Q_INVOKABLE void undo(int change);

    // how many before the one the user is in are not completed there
    Q_INVOKABLE int unfinished(const QString &show, const QString &service) const;
    Q_INVOKABLE void complete(const QString &show, const QString &service);

    Q_INVOKABLE void sync(const QString &service, const QString &show, const QString &remoteId);
    Q_INVOKABLE void replay(const QString &show);
    // the offer went by, so it is not made for the show again
    Q_INVOKABLE void letBe(const QString &show);

    // links what the site's names and numbers settle, once its list is there
    void settle(const QString &show);
    // an episode was watched
    void push(const QString &show, const Tracker::Place &episode);
    // the show moved to another site, whose list may be one season alone
    void moved(const Show &show);

    // the entries that cover the show from the linked one on, empty where they do not add up
    struct Placed { qsizetype at; int begins; bool operator==(const Placed &) const = default; };
    static QList<Placed> lineUp(const QList<Tracker::Season> &series, const Row &linked, const Show &show);
    // what a season's name adds to the first one's, and its number
    static std::pair<QString, int> beside(const QString &first, const QString &whole);

signals:
    // its entries or what is known of them
    void changed(const QString &show);
    void busyChanged(const QString &show);
    // of the same signals of TrackerList, once what they say is stored
    void entryLoaded(const QString &tracker, const QString &show, const QVariantMap &entry);
    void pushFinished(const QString &tracker, const QString &show, bool ok, const QString &error, const QVariantMap &entry, bool automatic);
    // something was linked or changed, which undo takes back
    void told(const QString &message, int change);
    void seenAgain(const QString &show, const QString &title);

private:
    static QString key(const QString &show, const QString &service) { return service + QLatin1Char('\n') + show; }
    // what a change of one tracker's entries takes back; along holds what MyAnimeList had from AniList
    struct Before { QString show, service; Rows rows; bool unlinked = false; std::optional<Rows> along; };
    int remember(const QString &show, const QString &service, bool alone = false);
    void store(const QString &show, const QString &service, const Rows &rows, bool unlinked = false);
    // take links the entry picked by hand, once its site has told it, and says whether others may follow from it
    void pick(const QString &service, const QString &show, const QString &remoteId, std::function<bool(const Tracker::Entry &)> take);
    // those before the one the user is in that are not completed there
    Rows toComplete(const QString &show, const QString &service) const;
    // MyAnimeList takes AniList's entries by their numbers, unless one was picked by hand
    bool follows(const QString &show, const QString &service) const;
    void follow(const QString &show);
    void settle(const Show &show);
    void send(const QString &show, const QString &service, const Tracker::Place &episode);
    void sendWaiting(const QString &show);
    void letGo(const QString &show, const QString &service);
    static int placeOf(const Rows &rows, int episode);
    static QString titleFor(const QString &show, const QString &title, const QString &original);
    static Row rowOf(const Tracker::Entry &entry, const Show &show, int begins);

    Library &m_library;
    TrackerList &m_trackers;
    QHash<int, Before> m_before;
    int m_changes = 0;
    QSet<QString> m_busy;
    // episodes watched while their tracker's entries are being looked up
    struct Waiting { QString show, service; Tracker::Place episode; };
    QList<Waiting> m_waiting;
    bool m_quitting = false;
    QString m_inView;
    // show and tracker to the last episode there was when nothing more could be linked
    QHash<QString, int> m_tried;
    // the entry asked for last by hand, as an older answer may come after it
    QHash<QString, QString> m_picked;
    // show to the first episode of the completed entry that was watched again
    QHash<QString, int> m_seenAgain;
};
