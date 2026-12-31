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
    QString native;
    int malId = 0;
    // the site's episode numbers, which may count on from last season; last 0 is unknown
    int first = 1, last = 0;
    VarietyTitle variety;
    // 0 while nobody knows, and then nothing is sure to fit
    int seconds = 0;
    // of its release, and its ShowData::ShowType, 0 where the site says neither
    int year = 0, kind = 0;
    // Episode::from of shows that never come on by themselves
    QStringList refused;
    bool byHand = false;
};

struct Episode {
    // empty where a show's episodes do not tell which one is meant
    QString site, id;
    QString show, name;
    // the show there, in the form TrackPrefs keeps to find its next episode
    QString from;
    int number = 0;
    int seconds = 0;
    bool fits = false;
    bool stray = false;
    int place = 0;
    bool alone = false;
    bool isSet() const { return !id.isEmpty(); }
};

struct Part {
    Episode episode;
    QList<DanmakuComment> comments;
};

struct Found {
    QList<Episode> episodes;
    QList<Part> taken;
    QStringList unread, empty;
    QStringList silent;
    bool failed = false;
};

struct Asked {
    QString title;
    int season = 0, episode = 0;
    VarietyTitle variety;
};
Asked read(const QString &text);

QString siteName(const QString &site);

// called on a thread of its own
using Tell = std::function<void(const Episode &)>;
using Take = std::function<void(const Episode &, const QList<DanmakuComment> &)>;

// an empty only asks every platform
Found search(Client &client, const Wanted &video, const Tell &tell = {}, const QStringList &only = {});
QList<Episode> episodes(Client &client, const QString &from);
// length is the video's, in seconds, for a platform that tells none
QList<DanmakuComment> comments(Client &client, const Episode &episode, int length);
// unset where the show has no such episode
Part ofShow(Client &client, const Wanted &video, const TrackPrefs::Comments &picked);
Found forVideo(Client &client, const Wanted &video, const Tell &tell = {}, const Take &take = {}, const QStringList &only = {});

}

class DanmakuFinder : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool    searching READ searching NOTIFY changed)
    Q_PROPERTY(QString message   READ message   NOTIFY changed)
    Q_PROPERTY(QString inside    READ inside    NOTIFY changed)
    // which of them the video is, or -1
    Q_PROPERTY(int     here      READ here      NOTIFY changed)
    Q_PROPERTY(QStringList silent READ silent   NOTIFY changed)
    Q_PROPERTY(int     stray     READ stray     NOTIFY changed)
    Q_PROPERTY(bool    unfolded  READ unfolded WRITE setUnfolded NOTIFY changed)
public:
    // Fits has this video's episode, Opens has others to show, Part is on, found or stray
    enum { SiteRole = Qt::UserRole, ShowRole, NameRole, SecondsRole, OnRole, CountRole, LoadingRole, FitsRole, OpensRole, PartRole };

    explicit DanmakuFinder(QObject *parent = nullptr);
    ~DanmakuFinder() override;

    void setVideo(const DanmakuFind::Wanted &video, bool fetches, const QString &site = {});
    bool fetches() const { return m_fetches; }
    void open(bool ahead);
    void reopen();
    // the site's own comments once here; a count of none removes their row
    void setOwn(int count, bool on);
    // once per video, when its length is known
    void look(double seconds, const QList<TrackPrefs::Comments> &picked, const QStringList &refused = {});
    void setLength(double seconds) { m_video.seconds = qRound(seconds); }
    Q_INVOKABLE void searchIfNew(const QString &text);
    Q_INVOKABLE void search(const QString &text);
    Q_INVOKABLE void retry();
    Q_INVOKABLE void toggle(int row);
    Q_INVOKABLE void count(int row);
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
    const QList<DanmakuFind::Part> &on() const { return m_on; }
    QString site() const { return m_site; }
    TrackPrefs::Comments keptAs(const DanmakuFind::Episode &episode) const;

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : m_inside.isEmpty() ? int(m_rows.size() - (m_unfolded ? 0 : m_stray)) : int(m_episodes.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void changed();
    void opened();
    void mixed();
    // the user switched one; an unset episode stands for the site's own
    void switched(const DanmakuFind::Episode &episode, bool on);
    void foundNone();
    void strayed();

private:
    const QList<DanmakuFind::Episode> &rows() const { return m_inside.isEmpty() ? m_rows : m_episodes; }
    void setRows(const QList<DanmakuFind::Episode> &found);
    QList<DanmakuFind::Episode> ordered(const QList<DanmakuFind::Episode> &found);
    void addRow(const DanmakuFind::Episode &episode);
    void rowsChanged();
    bool isOn(const QString &key) const;
    void putOn(const DanmakuFind::Episode &episode, const QList<DanmakuComment> &comments);
    void load(const DanmakuFind::Episode &episode, bool counting);
    void lookAround(const QStringList &only = {});
    void searchFor(const DanmakuFind::Wanted &video, const QStringList &only = {});
    void say(const QString &message, bool searching = false);
    // on this thread, and a look's finds are dropped once the user searches
    DanmakuFind::Tell teller(const CancelToken &cancel, bool byHand);

    DanmakuFind::Wanted m_video, m_asked;
    QString m_site;
    bool m_fetches = false, m_looked = false, m_lookFailed = false, m_searching = false, m_ownOn = true;
    bool m_listed = false, m_byHand = false;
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
