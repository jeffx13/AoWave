#pragma once
#include "app/async.h"
#include "media/player/subtitlesearch.h"
#include "media/player/tracks.h"
#include "providers/showdata.h"
#include <QAbstractListModel>
#include <QHash>
#include <QList>
#include <QSet>
#include <QString>
#include <QThreadPool>
#include <functional>

class Client;

namespace DanmakuFind {

struct Wanted {
    SubDl::Hints hints;
    // the show's title in its own language, where the site tells
    QString native;
    // the show at MyAnimeList, as picked in the Skip tab
    int malId = 0;
    // the site's episode numbers, which may count on from last season; last 0 is unknown
    int first = 1, last = 0;
    VarietyTitle variety;
    // 0 while nobody knows, and then nothing is sure to fit
    int seconds = 0;
    // of its release, and its ShowData::ShowType, 0 where the site says neither
    int year = 0, kind = 0;
    // shows there (Episode::from) that never come on by themselves
    QStringList refused;
    // a search by the user, who chooses among all that comes near
    bool byHand = false;
};

struct Episode {
    // no id for a show whose episodes do not tell which one is meant
    QString site, id;
    QString show, name;
    // the show there, in the form TrackPrefs keeps to find its next episode
    QString from;
    int number = 0;
    int seconds = 0;
    // surely the same episode, by the show's name, the number or the day, and the length
    bool fits = false;
    // surely another one, by its length, its year, its kind or its name
    bool stray = false;
    // its sort rank, lowest first
    int place = 0;
    // a film, or a show of one episode, which leaves nothing to choose
    bool alone = false;
    bool isSet() const { return !id.isEmpty(); }
};

struct Part {
    Episode episode;
    QList<DanmakuComment> comments;
};

struct Found {
    // what came near, those that fit first
    QList<Episode> episodes;
    // the sure ones with comments, as many as it takes to have plenty
    QList<Part> taken;
    // sites with a sure one whose comments did not load, or that has none
    QStringList unread, empty;
    // the platforms that did not answer
    QStringList silent;
    bool failed = false;
};

// typed searches such as 火旺 E06, 后会友期 第十一期 加更 or a name alone
struct Asked {
    QString title;
    int season = 0, episode = 0;
    VarietyTitle variety;
};
Asked read(const QString &text);

QString siteName(const QString &site);

// hears of each find as it comes, on a thread of its own
using Tell = std::function<void(const Episode &)>;
using Take = std::function<void(const Episode &, const QList<DanmakuComment> &)>;

// only names the platforms to ask, none for all of them
Found search(Client &client, const Wanted &video, const Tell &tell = {}, const QStringList &only = {});
QList<Episode> episodes(Client &client, const QString &from);
// length is the video's, in seconds, for a platform that tells none
QList<DanmakuComment> comments(Client &client, const Episode &episode, int length);
// the video's episode at a show picked for it before, an unset one where it has none
Part ofShow(Client &client, const Wanted &video, const TrackPrefs::Comments &picked);
// take gets each one's comments while slower platforms are still waited for
Found forVideo(Client &client, const Wanted &video, const Tell &tell = {}, const Take &take = {}, const QStringList &only = {});

}

class DanmakuFinder : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool    searching READ searching NOTIFY changed)
    Q_PROPERTY(QString message   READ message   NOTIFY changed)
    // the show whose episodes are the rows instead, else empty
    Q_PROPERTY(QString inside    READ inside    NOTIFY changed)
    // which of them the video is, or -1
    Q_PROPERTY(int     here      READ here      NOTIFY changed)
    // the platforms that did not answer, by name
    Q_PROPERTY(QStringList silent READ silent   NOTIFY changed)
    // how many rows do not fit the video, which stand last and are folded away at first
    Q_PROPERTY(int     stray     READ stray     NOTIFY changed)
    Q_PROPERTY(bool    unfolded  READ unfolded WRITE setUnfolded NOTIFY changed)
public:
    // Fits has this video's episode, Opens has others to show, Part is on, found or stray
    enum { SiteRole = Qt::UserRole, ShowRole, NameRole, SecondsRole, OnRole, CountRole, LoadingRole, FitsRole, OpensRole, PartRole };

    explicit DanmakuFinder(QObject *parent = nullptr);
    ~DanmakuFinder() override;

    // fetches is off for a video nobody could name
    void setVideo(const DanmakuFind::Wanted &video, bool fetches, const QString &site = {});
    bool fetches() const { return m_fetches; }
    // ahead asks now for what a look will need
    void open(bool ahead);
    // the same video again, so a look that failed may be made once more
    void reopen();
    // the site's own comments once here; a count of none removes their row
    void setOwn(int count, bool on);
    // once per video, when its length is known, loads the shows left on or else the sure one
    void look(double seconds, const QList<TrackPrefs::Comments> &picked, const QStringList &refused = {});
    // the video's, also where nothing is looked for
    void setLength(double seconds) { m_video.seconds = qRound(seconds); }
    // searches by the show's name, unless there is something to show
    Q_INVOKABLE void searchIfNew(const QString &text);
    Q_INVOKABLE void search(const QString &text);
    // asks those that did not answer once more
    Q_INVOKABLE void retry();
    // on or off, or opens a show that has no row of its own for the video
    Q_INVOKABLE void toggle(int row);
    // takes the row's comments, which tells how many it has
    Q_INVOKABLE void count(int row);
    // what was switched goes to its part of the list, once the pointer is out of the way
    Q_INVOKABLE void settle();
    Q_INVOKABLE void enter(int row);
    Q_INVOKABLE void leave();

    bool searching() const { return m_searching; }
    QString message() const { return m_message; }
    QString inside() const { return m_inside; }
    int here() const { return m_here; }
    QStringList silent() const;
    int stray() const { return int(m_stray); }
    bool unfolded() const { return m_unfolded; }
    void setUnfolded(bool unfolded);
    // those that are on, but for the site's own
    const QList<DanmakuFind::Part> &on() const { return m_on; }
    QString site() const { return m_site; }
    TrackPrefs::Comments keptAs(const DanmakuFind::Episode &episode) const;

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : m_inside.isEmpty() ? int(m_rows.size() - (m_unfolded ? 0 : m_stray)) : int(m_episodes.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void changed();
    // another video, with nothing found for it yet
    void opened();
    // something came on by itself
    void mixed();
    // the user switched one; an unset episode stands for the site's own
    void switched(const DanmakuFind::Episode &episode, bool on);
    // none of the shows picked before has this episode, and no other surely fits
    void foundNone();
    // a row's comments showed that it does not fit
    void strayed();

private:
    const QList<DanmakuFind::Episode> &rows() const { return m_inside.isEmpty() ? m_rows : m_episodes; }
    // what is on stands first and stays through a search
    void setRows(const QList<DanmakuFind::Episode> &found);
    QList<DanmakuFind::Episode> ordered(const QList<DanmakuFind::Episode> &found);
    void addRow(const DanmakuFind::Episode &episode);
    void rowsChanged();
    bool isOn(const QString &key) const;
    void putOn(const DanmakuFind::Episode &episode, const QList<DanmakuComment> &comments);
    void load(const DanmakuFind::Episode &episode, bool counting);
    // every platform, for the one that surely fits
    void lookAround(const QStringList &only = {});
    void searchFor(const DanmakuFind::Wanted &video, const QStringList &only = {});
    void say(const QString &message, bool searching = false);
    // on this thread; a look's finds are dropped once the user searches
    DanmakuFind::Tell teller(const CancelToken &cancel, bool byHand);

    // the video, and what the last search by hand asked for
    DanmakuFind::Wanted m_video, m_asked;
    QString m_site;
    bool m_fetches = false, m_looked = false, m_lookFailed = false, m_searching = false, m_ownOn = true;
    // whether every platform was asked for the rows, and by the user's own words
    bool m_listed = false, m_byHand = false;
    // the user switched one, so nothing joins unasked any more
    bool m_touched = false, m_unfolded = false;
    int m_ownCount = 0;
    QString m_message, m_inside;
    int m_here = -1;
    // so many of them are the part that is on, which stands still while others are added
    qsizetype m_pinned = 0, m_stray = 0;
    QStringList m_silent;
    QList<DanmakuFind::Episode> m_rows, m_episodes;
    QList<DanmakuFind::Part> m_on;
    // keyed by site and id; m_counting is fetched for its number, m_wanted to be switched on
    QHash<QString, QList<DanmakuComment>> m_loaded;
    QSet<QString> m_loading, m_counting, m_wanted, m_failed;
    CancelToken m_searchCancel, m_lookCancel, m_fetchCancel, m_countCancel, m_enterCancel, m_aheadCancel;
    // two at a time, as each is a whole episode's comments
    QThreadPool m_counters;
    RunSet m_runs;
};
