#pragma once
#include "app/async.h"
#include "providers/showdata.h"
#include "providers/provider.h"
#include <QObject>
#include <functional>
#include <QFutureWatcher>
#include <qqmlintegration.h>
#include <QAbstractListModel>
#include <QSharedPointer>
#include <QWeakPointer>
#include <QVariant>
#include <QVector>

class EpisodeListModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool    reversed   READ isReversed  WRITE setReversed NOTIFY reversedChanged)
    Q_PROPERTY(QString filterText READ filterText  WRITE setFilterText  NOTIFY filterTextChanged)
    Q_PROPERTY(int     season     READ season      WRITE setSeason      NOTIFY seasonChanged)
    Q_PROPERTY(QVariantList seasons READ seasons NOTIFY seasonsChanged)
    Q_PROPERTY(int seasonFirst READ seasonFirst NOTIFY rangeChanged)
    Q_PROPERTY(int seasonLast  READ seasonLast  NOTIFY rangeChanged)
    // trailers and extras of the season, and those that belong to none
    Q_PROPERTY(int extraCount  READ extraCount  NOTIFY rangeChanged)
    // narrows the season to "all" or "unwatched"
    Q_PROPERTY(QString only    READ only    WRITE setOnly    NOTIFY onlyChanged)
    // a long list shows a hundred rows at a time; part is -1 for all
    Q_PROPERTY(QStringList parts READ parts NOTIFY partsChanged)
    Q_PROPERTY(int       part  READ part    WRITE setPart    NOTIFY partsChanged)
    Q_PROPERTY(int count READ count NOTIFY rangeChanged)
    Q_PROPERTY(int shown READ visibleCount NOTIFY shownChanged)
    // how many the season has under each choice of only, whatever is searched for
    Q_PROPERTY(int all       READ allCount       NOTIFY tallyChanged)
    Q_PROPERTY(int unwatched READ unwatchedCount NOTIFY tallyChanged)
    // shot for one with pictures, issue for a variety show, line for one with names, else box
    Q_PROPERTY(QString form READ form NOTIFY rangeChanged)
    // the episodes' pictures, trailers left out
    Q_PROPERTY(QStringList stills READ stills NOTIFY rangeChanged)
    // rows go by their labels, as a variety show's issue numbers repeat across parts
    Q_PROPERTY(bool titled READ titled NOTIFY rangeChanged)
    Q_PROPERTY(bool issues READ issues NOTIFY rangeChanged)

public:
    explicit EpisodeListModel(QObject *parent = nullptr) : QAbstractListModel(parent) {
        connect(this, &QAbstractItemModel::modelReset, this, &EpisodeListModel::shownChanged);
        connect(this, &QAbstractItemModel::modelReset, this, &EpisodeListModel::tallyChanged);
    }

    void setPlaylist(const QSharedPointer<PlaylistItem> &playlist);
    int placeSeason() const;
    bool isReversed() const { return m_isReversed; }
    void setReversed(bool isReversed);
    QString filterText() const { return m_filterText; }
    void setFilterText(const QString &text);
    int season() const { return m_season; }
    void setSeason(int season);
    QString only() const { return m_only; }
    void setOnly(const QString &only);
    QStringList parts() const;
    int part() const { return m_part < 0 || !m_isReversed ? m_part : m_parts - 1 - m_part; }
    void setPart(int part);
    Q_INVOKABLE void showPlace();
    // clears whatever hides a row and gives the place it shows at
    Q_INVOKABLE int reveal(int sourceIdx);
    QVariantList seasons() const { return m_seasons; }
    int seasonFirst() const;
    int seasonLast() const;
    int extraCount() const;
    int allCount() const { return int(matches({}, false).size()); }
    int unwatchedCount() const { return int(matches({}, true).size()); }
    bool titled() const;

    Q_INVOKABLE int sourceIndex(int visibleRow) const;
    Q_INVOKABLE int visibleIndex(int sourceIdx) const;
    Q_INVOKABLE double episodeNumber(int sourceIdx) const;
    Q_INVOKABLE QString episodeLabel(int sourceIdx) const;
    int count() const;
    int visibleCount() const { return m_parts > 0 && m_part >= 0 ? qMin(kPart, int(m_rows.size()) - m_part * kPart) : int(m_rows.size()); }
    QString form() const;
    QStringList stills() const;
    // a row's number, or a variety show's issue and part, as its tile shows it, or nothing
    Q_INVOKABLE QString tagOf(int sourceIdx) const;
    // Settings::showExtras has changed
    void showExtras();
    bool issues() const;
    Q_INVOKABLE int seasonOf(int sourceIdx) const;
    // the rows from first to last to download, trailers left out and watched ones too unless asked for
    Q_INVOKABLE QList<int> episodeRows(int first, int last, int count, bool watchedToo = false) const;
    Q_INVOKABLE void refreshProgress();

signals:
    void reversedChanged();
    void filterTextChanged();
    void seasonChanged();
    void seasonsChanged();
    void rangeChanged();
    void onlyChanged();
    void partsChanged();
    void shownChanged();
    void tallyChanged();

private:
    QWeakPointer<PlaylistItem> m_playlist;
    bool    m_isReversed = false;
    QString m_filterText;
    int     m_season = 0;
    QVariantList m_seasons;
    QString m_only = QStringLiteral("all");
    // rows that pass every filter but the part, oldest first
    QVector<int> m_rows;
    int m_parts = 0, m_part = -1;

    static constexpr int kPart = 100;
    int  firstShown() const { return m_parts > 0 && m_part >= 0 ? m_part * kPart : 0; }
    QString showLink() const;
    QVector<int> matches(const QString &sought, bool unwatched) const;
    QVector<int> matches() const { return matches(m_filterText, m_only == QLatin1String("unwatched")); }
    void layOut();
    void toPlace();

    enum {
        TitleRole = Qt::UserRole,
        EpisodeNumberRole,
        SeasonNumberRole,
        ProgressRole,
        ThumbnailRole,
        AiredAtRole,
        PreviewRole,
        AvailableAtRole,
        ExtraRole,
        TitledRole,
        PlacedRole,
        HeadRole,
        PartRole,
    };
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;
};

class CurrentShow : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString      title        READ title        NOTIFY showChanged)
    Q_PROPERTY(QString      coverUrl     READ coverUrl     NOTIFY showChanged)
    Q_PROPERTY(QString      detailCover  READ detailCover  NOTIFY showChanged)
    Q_PROPERTY(double       coverAspect  READ coverAspect  NOTIFY showChanged)
    Q_PROPERTY(QString      wideCover    READ wideCover    NOTIFY wideCoverChanged)
    // six pictures of different episodes, spread over all of them; empty where a site has fewer than three
    Q_PROPERTY(QStringList  scenes       READ scenes       NOTIFY showChanged)
    Q_PROPERTY(QString      description  READ description  NOTIFY showChanged)
    Q_PROPERTY(QString      releaseDate  READ releaseDate  NOTIFY showChanged)
    Q_PROPERTY(QString      status       READ status       NOTIFY showChanged)
    Q_PROPERTY(QString      link         READ link         NOTIFY showChanged)
    Q_PROPERTY(QString      updateTime   READ updateTime   NOTIFY showChanged)
    Q_PROPERTY(QString      uploaderId   READ uploaderId   NOTIFY showChanged)
    Q_PROPERTY(QString      rating       READ rating       NOTIFY showChanged)
    Q_PROPERTY(QString      views        READ views        NOTIFY showChanged)
    Q_PROPERTY(QString      genresString READ genresString NOTIFY showChanged)
    Q_PROPERTY(bool         exists       READ exists       NOTIFY showChanged)
    Q_PROPERTY(Provider *provider    READ provider     NOTIFY showChanged)
    Q_PROPERTY(QDateTime    nextEpisodeAt READ nextEpisodeAt NOTIFY showChanged)
    // rows of cast and crew {name, role, photo}, facts {key, value}, counts {key, count},
    // related {title, link, cover, note, alike}
    Q_PROPERTY(QVariantList cast    READ cast    NOTIFY showChanged)
    Q_PROPERTY(QVariantList crew    READ crew    NOTIFY showChanged)
    Q_PROPERTY(QVariantList facts   READ facts   NOTIFY showChanged)
    Q_PROPERTY(QVariantList counts  READ counts  NOTIFY showChanged)
    Q_PROPERTY(QVariantList related READ related NOTIFY showChanged)

    Q_PROPERTY(bool              isLoading        READ isLoading        NOTIFY isLoadingChanged)
    Q_PROPERTY(bool              isRefreshing     READ isRefreshing     NOTIFY isLoadingChanged)
    // the page shows what was known where it was opened, while the rest is on its way
    Q_PROPERTY(bool              arriving         READ arriving         NOTIFY arrivingChanged)
    // why the rest did not come, empty otherwise
    Q_PROPERTY(QString           failure          READ failure          NOTIFY arrivingChanged)
    Q_PROPERTY(EpisodeListModel *episodes         READ episodes         CONSTANT)
    Q_PROPERTY(QString           continueText     READ continueText     NOTIFY lastWatchedIndexChanged)
    // the widest tag of any episode, to size the play button
    Q_PROPERTY(QString           longestTag       READ longestTag       NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(QString           continueTitle    READ continueTitle    NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(int               lastWatchedIndex READ lastWatchedIndex WRITE setLastWatchedIndex NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(int               continueIndex    READ continueIndex    NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(int               episodeCount     READ episodeCount     NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(int               extraCount       READ extraCount       NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(int               watchedCount     READ watchedCount     NOTIFY lastWatchedIndexChanged)
    Q_PROPERTY(int               lastWatchedNumber READ lastWatchedNumber NOTIFY lastWatchedIndexChanged)
    // caught up with an airing show, its next episode's {tag, at in ms or 0, exact}, else empty
    Q_PROPERTY(QVariantMap       coming           READ coming           NOTIFY lastWatchedIndexChanged)

public:
    explicit CurrentShow(QObject *parent = nullptr);
    ~CurrentShow();

    QString       title()        const { return m_show.title; }
    QString       coverUrl()     const { return m_show.coverUrl; }
    QString       detailCover()  const { return m_show.provider ? m_show.provider->detailCover(m_show.coverUrl) : m_show.coverUrl; }
    double        coverAspect()  const { return m_show.coverAspect; }
    QStringList   scenes()       const;
    QString       wideCover()    const { return m_show.wideCover.isEmpty() ? m_wideCovers.value(m_show.link) : m_show.wideCover; }
    QString       description()  const { return m_show.description; }
    QString       releaseDate()  const { return m_show.releaseDate; }
    QString       updateTime()   const { return m_show.updateTime; }
    QString       uploaderId()   const { return m_show.uploaderId; }
    QString       rating()       const { return m_show.score; }
    QString       genresString() const { return m_show.genres.join(','); }
    QString       views()        const { return m_show.views; }
    QString       status()       const { return m_show.status; }
    QString       link()         const { return m_show.link; }
    Provider *provider()     const { return m_show.provider; }
    bool          exists()       const { return !m_show.link.isEmpty(); }
    QDateTime     nextEpisodeAt() const { return m_show.nextEpisodeAt; }
    QVariantList  cast() const;
    QVariantList  crew() const;
    QVariantList  facts() const;
    QVariantList  counts() const;
    QVariantList  related() const;

    const ShowData &show() const { return m_show; }
    QSharedPointer<PlaylistItem> playlist() const { return m_show.playlist(); }

    void setShow(const ShowData &show, const ShowData::WatchState &watchState, bool navigate = true);
    using EpisodeMerger = std::function<QSharedPointer<PlaylistItem>(const QSharedPointer<PlaylistItem> &list,
                                                                     const QSharedPointer<PlaylistItem> &fresh)>;
    void setEpisodeMerger(EpisodeMerger merge) { m_merge = std::move(merge); }
    void setRelink(ShowData::Relink relink) { m_relink = std::move(relink); }
    // the player's list of this show, made while the page had its own
    void useList(const QSharedPointer<PlaylistItem> &list);
    // fetches the shown show again behind its page; quiet only logs a failure
    bool reload(const ShowData::WatchState &watchState, bool quiet = false);

    QString continueText()     const { return m_continueText; }
    QString longestTag()       const { return m_longestTag; }
    QString continueTitle()    const { return m_continueTitle; }
    int     continueIndex()    const { return m_continueIndex; }
    int     lastWatchedIndex() const;
    int     episodeCount() const;
    int     watchedCount() const;
    int     extraCount() const { const auto list = playlist(); return list ? list->extraCount() : 0; }
    // extras too
    Q_INVOKABLE int watchedRows() const;
    // the number trackers get, of the last main episode watched up to the place
    int     lastWatchedNumber() const;
    QVariantMap coming() const { return m_coming; }
    void    setLastWatchedIndex(int index);
    void    onPlaybackIndexChanged() { updateContinueEpisode(); emit lastWatchedIndexChanged(); }

    Q_INVOKABLE QVariantList markRange(int first, int last, bool watched, int season = 0);
    static QVariantList mark(PlaylistItem &list, int first, int last, bool watched, int season = 0);
    void emitPlace(const PlaylistItem &list);
    Q_INVOKABLE QVariantMap watchState() const;
    // the link of a list's only episode, whose thread stands for the show's
    Q_INVOKABLE QString soleEpisodeLink() const {
        const auto list = playlist();
        return list && list->count() == 1 ? list->first()->link : QString();
    }
    // every row as {label, link}, for a box that picks an episode
    Q_INVOKABLE QVariantList episodeChoices() const;
    Q_INVOKABLE QString episodeLink(int row) const {
        const auto list = playlist();
        const auto item = list ? list->at(row) : nullptr;
        return item ? item->link : QString();
    }
    Q_INVOKABLE int rowOfLink(const QString &link) const {
        const auto list = playlist();
        return list && !link.isEmpty() ? list->indexOf(link) : -1;
    }
    Q_INVOKABLE QVariantList restoreWatchState(const QVariantMap &state, const QVariantList &rows);
    Q_SIGNAL void episodeMarked(QString link, int index, double progress);
    bool isLoading() const { return m_watcher.isRunning(); }
    bool isRefreshing() const { return m_reloading && m_watcher.isRunning(); }
    bool arriving() const { return m_arriving; }
    QString failure() const { return m_failure; }
    Q_INVOKABLE void retry() { if (!m_show.link.isEmpty()) setShow(m_show, m_askedWatch, true); }
    // a show loaded longer ago than this loads again when it comes back; tests shorten it
    static inline int staleAfterSecs = 10 * 60;
    bool isStale() const { return QDateTime::currentSecsSinceEpoch() - m_loadedAt > staleAfterSecs; }
    bool isLoaded() const { return m_loadedAt > 0; }

    Q_SIGNAL void showChanged();
    Q_SIGNAL void wideCoverChanged();
    Q_SIGNAL void lastWatchedIndexChanged();
    Q_SIGNAL void isLoadingChanged();
    Q_SIGNAL void arrivingChanged();
    // for a show that was to play, which has no page to say what went wrong
    Q_SIGNAL void notLoaded(const QString &link, const QString &message);

private:
    EpisodeListModel *episodes() { return &m_episodes; }
    void updateContinueEpisode();
    void load(ShowData show, ShowData::WatchState watchState, bool page, bool reloading, bool quiet, CancelToken cancel);
    void start(const ShowData &show, const ShowData::WatchState &watchState, bool page);
    void arrive(const ShowData &show, const ShowData::WatchState &watchState);
    void setArriving(bool arriving, const QString &failure = {});
    void onLoadFinished();
    void present(const ShowData &show, const QSharedPointer<PlaylistItem> &list, qint64 loadedAt);
    bool showRecent(const ShowData &show, const ShowData::WatchState &watchState, bool navigate);
    void findWideCover();

    ShowData                 m_show;
    EpisodeListModel         m_episodes;
    EpisodeMerger            m_merge;
    ShowData::Relink         m_relink;
    QFutureWatcher<void>     m_watcher;
    CancelToken              m_cancel;
    int                      m_continueIndex = -1;
    QString                  m_continueText;
    QString                  m_longestTag;
    QString                  m_continueTitle;
    QVariantMap              m_coming;
    qint64                   m_loadedAt = 0;
    QString                  m_loadingLink;
    ShowData::WatchState     m_askedWatch;
    bool                     m_arriving = false;
    QString                  m_failure;

    // AniList's wide pictures by the show's link, empty where it has none
    QHash<QString, QString>  m_wideCovers;
    CancelToken              m_wideCancel;
    RunSet                   m_runs;

    // the shows Details had before, newest first, so going back shows one again at once
    struct Recent { ShowData show; qint64 loadedAt = 0; };
    QList<Recent>            m_recent;

    ShowData                 m_pendingShow;
    ShowData::WatchState     m_pendingInfo;
    bool                     m_pendingPage = true;
    bool                     m_hasPending = false;
    bool                     m_reloading = false;
};
