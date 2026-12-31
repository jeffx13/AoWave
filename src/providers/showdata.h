#pragma once
#include <QDateTime>
#include <QList>
#include <QSharedPointer>
#include <QString>
#include <QWeakPointer>
#include <QEnableSharedFromThis>
#include <QFuture>
#include <QUrl>
#include <QMap>
#include <QHash>
#include <QRegularExpression>
#include <algorithm>
#include <functional>

class PlaylistItem;
class Provider;

// a variety show's episode title, by the rules in dev/episodes.md
struct VarietyTitle
{
    static VarietyTitle parse(const QString &title, bool varietyList = false);
    // a count in digits, or in Chinese up to the hundreds (十二, 一百零二); -1 for neither
    static int countOf(const QString &text);

    QString kind() const;
    // an episode box's name without the part (第3期, 先导片, 1128期); extras add their kind
    QString head() const;

    bool variety = false;
    bool extra = false;
    int issue = -1;  // 0 for the pilot; an extra's is the issue it belongs to
    QString part;    // 上, 中 or 下
    QDate date;
    QString label;
};

// role is who an actor plays, or a crew member's job
struct Credit
{
    QString name;
    QString role;
    QString photo;
};

// without a link it is not on the site
struct RelatedShow
{
    QString title;
    QString link;
    QString cover;
    QString note;  // how it relates (Sequel) or what it is (TV · 12 eps)
    bool alike = false;  // the site only recommends it
};

struct ShowData
{
    ShowData(const QString &title = "", const QString &link = "", const QString &coverUrl = "",
             Provider *provider = nullptr, const QString &latestTxt = "", int type = 0)
        : title(title), link(link), coverUrl(coverUrl), provider(provider), latestTxt(latestTxt), type(type) {}

    QString title;
    QString link;
    QString coverUrl;
    // a wide picture of the show, without its name on it
    QString wideCover;
    double coverAspect = 0;
    Provider *provider = nullptr;
    QString latestTxt;
    QString subtitle;
    QString description;  // HTML, as Details shows it; a site's plain text goes through Html::fromPlainText
    QString releaseDate;
    QString status;
    QList<QString> genres;
    QString updateTime;
    QDateTime nextEpisodeAt;
    // the day it should come, where the site gives no time
    QDate nextEpisodeDay;
    QString score;
    QString figure;  // a list's own words for the figure it is sorted by (554万追番)
    QString views;
    qint64 viewCount = -1;  // -1 when the site gives none
    qint64 uploadedAt = 0;  // epoch seconds
    QString uploaderId;
    int duration = 0;  // a single video's, in seconds
    QString siteUrl;
    int type = None;
    bool siteEnded = false;  // the site's own flag for a finished show, which beats its wording
    QList<Credit> cast;
    QList<Credit> crew;
    // keys Details knows (names, type, season, region, studio…), in the site's words and order
    QList<std::pair<QString, QString>> facts;
    // tallies by key (favourites followers likes dislikes comments danmaku coins shares ratings reviews)
    QList<std::pair<QString, qint64>> counts;
    QList<RelatedShow> related;
    // one line of a site's words, empty for non-answers such as ?, N/A, 暂无评分, 其它
    static QString known(const QString &said);
    void addFact(const char *key, const QString &value);
    void addCount(const char *key, qint64 count);
    static void addPeople(QList<Credit> &people, const QString &line, const QString &role = {});
    // known() for every short text, run once by whoever asks a site for shows
    void tidy();
    // of its release, 0 when the site does not say
    int year() const;

    enum ShowType { None = 0, Anime = 1, Movie = 2, TvSeries = 3, Variety = 4, Documentary = 5, Video = 6 };

    struct WatchState {
        int lastWatchedIndex = -1;
        QString lastWatchedLink;
        double progress = 0.0;
        QSharedPointer<PlaylistItem> playlist;
        // the saved row, moved with its episode when the site added or dropped some before it
        int lastWatchedRow(const PlaylistItem &list) const;
    };
    // moves saved data when a load gives another link (a Bilibili chart names only the season)
    using Relink = std::function<WatchState(const QString &asked, const QString &link)>;

    void setPlaylist(QSharedPointer<PlaylistItem> playlist);
    QSharedPointer<PlaylistItem> playlist() const { return m_playlist; }
    // 1 when the site says no more are coming, 0 when it says more are, -1 when neither
    int ended() const;
    bool airs(QDate today) const { return ended() == 0 || nextEpisodeAt > QDateTime::currentDateTime() || nextDay(today).isValid(); }
    // the next episode's day, the site's own else guessed from the list's dates
    QDate nextDay(QDate today) const;
    // the same from past episode days, or from weekdays a site names such as 周三、周六
    static QDate dayAfter(QList<QDate> days, QDate today, const QString &weekdays = {});

    void addEpisode(int seasonNumber, float number, const QString &episodeLink, const QString &name,
                    bool preview = false);
    void addNumberedEpisode(int seasonNumber, const QString &episodeLink, const QString &said);
    // a site's word for the picture (720P, 超清) or for all there is (正片), where a name would stand
    static bool namesPicture(const QString &said);
    // a film's one part goes by the film's name and counts as episode 1
    void addFilm(const QString &episodeLink, const QString &name);
    QSharedPointer<PlaylistItem> addVarietyEpisode(int seasonNumber, const QString &episodeLink,
                                                   const VarietyTitle &variety, const QString &more = {});
    bool hasVarietyEpisodes() const;
    // once the list is whole, each extra after its issue, else its day, else where the site put it
    void orderVarietyEpisodes();

private:
    // a show of one part that is a film goes by its own name
    void nameFilm();
    QSharedPointer<PlaylistItem> m_playlist;
    // what each variety row's title said, until the list is put in order
    QHash<const PlaylistItem *, VarietyTitle> m_variety;
};

class PlaylistItem : public QEnableSharedFromThis<PlaylistItem> {
public:
    enum Type { List = 1, Online = 2, Local = 4, Pasted = 8 };

    PlaylistItem(const QString& name = "", Provider* provider = nullptr, const QString &link = "");
    PlaylistItem(int seasonNumber, float number, const QString &link, const QString &name,
                 QSharedPointer<PlaylistItem> parent, bool isLocal = false, bool preview = false);
    ~PlaylistItem();

    PlaylistItem(const PlaylistItem&) = delete;
    PlaylistItem& operator=(const PlaylistItem&) = delete;

    QString name;
    QString displayName;
    QString link;
    int     season = 0;
    float   number = -1;
    // the second episode of a row that holds two, -1 for one
    float   upTo = -1;
    float   lastNumber() const { return qMax(number, upTo); }
    bool    holds(float episode) const { return episode >= number && episode <= lastNumber(); }
    // a film's copies by name and link, its own first
    QList<std::pair<QString, QString>> copies;
    // "season:number" finds an episode re-hosted under a new link; empty without a number
    QString seasonNumber() const { return seasonNumber(season, number); }
    static QString seasonNumber(int season, float number) {
        return number >= 0 ? QStringLiteral("%1:%2").arg(season).arg(number) : QString();
    }
    int     type;
    bool    preview = false;
    bool    extra = false;
    bool    titled = false;  // the name is the label, so no "Episode N" stands for it
    bool    playing = false;  // a list with the player on one of its episodes
    // marked watched since its play began, so the player's saves keep it watched
    bool    markedWatched = false;
    // marked unwatched, so its end does not count until it has played from before that
    bool    markedUnwatched = false;
    // marked unwatched while the place is after it, which then does not count it as watched
    bool    unmarked = false;
    // unmarked because a jump ahead passed it over, until the one jumped to is watched
    bool    skipped = false;
    // how far a replay of a watched episode got, where its next play starts
    double  replayedTo = 0;
    QWeakPointer<PlaylistItem> queued;
    // the ISO 639 code of what a show is spoken in, empty when the site does not say
    QString spoken;
    // the show's title in that language, where the site tells it beside another
    QString native;
    // the year the site gives a show and its ShowData::ShowType, 0 where it says neither
    int     year = 0, kind = 0;
    QString thumbnail;
    qint64  airedAt = 0;
    qint64  availableAt = 0;

    bool isList()     const { return type & Type::List; }
    bool isLocalDir() const { return (type & Type::Local) && (type & Type::List); }

    QSharedPointer<PlaylistItem> at(int i)     const { return isValidIndex(i) ? m_children.at(i) : nullptr; }
    QSharedPointer<PlaylistItem> first()       const { return at(0); }
    QSharedPointer<PlaylistItem> last()        const { return at(count() - 1); }
    QSharedPointer<PlaylistItem> parent()      const { return m_parent.toStrongRef(); }
    bool  isEmpty()       const { return m_children.isEmpty(); }
    int   count()         const { return m_children.size(); }
    // episodeCount is the main ones; extraCount covers extras and trailers
    int   episodeCount()  const;
    int   extraCount()    const;
    int   row()           const { return m_row; }
    bool  isValidIndex(int index) const;
    int   indexOf(const QString &childLink) const;
    int   indexOf(const QSharedPointer<PlaylistItem> &child) const { return m_children.indexOf(child); }
    const QList<QSharedPointer<PlaylistItem>> &children() const { return m_children; }

    void emplaceBack(int seasonNumber, float episodeNumber, const QString &episodeLink, const QString &episodeName,
                     bool isLocal = false, bool isPreview = false);
    void append(QSharedPointer<PlaylistItem> value);
    void insert(int index, QSharedPointer<PlaylistItem> value);
    void move(int from, int to);
    // the same rows in another order; the current row and a kept place stay with their rows
    void reorder(QList<QSharedPointer<PlaylistItem>> rows);
    void removeAt(int index);
    void removeOne(const QSharedPointer<PlaylistItem> &value);
    void clear();
    void sort();

    bool setCurrentIndex(int index);
    int  currentIndex() const { return m_currentIndex; }
    QSharedPointer<PlaylistItem> currentItem() const { return at(m_currentIndex); }
    // the saved place, the pointer's or one a look back keeps, never an extra or a trailer
    int  placeIndex() const;
    // a look back at an older episode keeps the place until the pointer moves again
    void keepPlace(int row);
    // the pointer plays what counts for nothing, in a list that has no place yet
    void keepNoPlace();
    // where its next play starts; resumeItem also lets go of a Queue pick
    QSharedPointer<PlaylistItem> startsAt(double watched) const;
    QSharedPointer<PlaylistItem> resumeItem(double watched);
    int  resumeIndex(double watched) const;
    int  continueFrom(int row, double watched) const;
    int  nextUnwatched(int row, double watched) const;
    int  stepRow(int row, int offset) const;
    bool isWatched(int row, int place, double watched) const;
    bool allWatched(double watched) const;
    // unwatched mains a play of row to leaves behind, from the place on or skipped earlier
    QVariantList passedOver(int place, int to, double watched) const;
    // main episodes watched, the place among them whatever its own progress
    int  placeCount(int place, double watched) const;
    // another site's place, by air date, issue and part, number, else position among the mains
    int  matchingRow(int placeNumber, qint64 placeAired, const QString &placeName) const;
    // another site's episode (place counts from 1 among total), or -1 unless it is here for certain
    struct Asked { int season = 0; float number = -1; int place = 0, total = 0; bool extra = false; QDate day; QString name; };
    int  sameEpisode(const Asked &asked) const;
    // its main episodes numbered on through all seasons
    struct Count {
        int first = 0, last = 0;
        // the number each season begins at, empty where the site tells no seasons apart
        QList<int> starts;
        // 0 for an extra, a trailer and an episode without a number
        int of(const PlaylistItem &episode) const;

    private:
        friend class PlaylistItem;
        QHash<int, int> m_added;
    };
    Count counted() const;

    void   setProgress(double fraction);
    double progress() const;
    // the store keeps progress, or -1 minus it when unmarked, -2 minus it when skipped
    void   setMark(double saved) { unmarked = saved < 0; skipped = saved <= -2; setProgress(skipped ? -2 - saved : unmarked ? -1 - saved : saved); }
    double mark() const { return skipped ? -2 - progress() : unmarked ? -1 - progress() : progress(); }
    // takes the site's details of the episode, keeping how far it was watched
    void   describeAs(const PlaylistItem &fresh);

    Provider *provider() const { return m_provider; }

private:
    void updateRowIndices(int startIndex = 0);

    Provider* m_provider = nullptr;
    QWeakPointer<PlaylistItem> m_parent;
    QList<QSharedPointer<PlaylistItem>> m_children;
    int m_currentIndex = -1;
    QWeakPointer<PlaylistItem> m_keptPlace;
    bool m_placeless = false;
    double m_progress = 0.0;
    int m_row = -1;
};

// who counted a comment's likes, since ten are many on one site and few on another
enum class DanmakuSite : quint8 { None, Bilibili, Tencent, Iqiyi, Mango, Youku, Acfun, Douyin, Sohu };
inline constexpr int kDanmakuSites = 9;

struct DanmakuComment {
    int     timeMs   = 0;
    int     mode     = 1;
    quint32 color    = 0xFFFFFFu;
    // -1 where nobody counts them
    int     likes    = -1;
    DanmakuSite site = DanmakuSite::None;
    // Bilibili's own rating, 1 to 11, 0 without one
    int     weight   = 0;
    int     fontSize = 25;
    int     pool     = 0;
    int     attr     = 0;
    bool    colorful = false;
    // which of the enabled sources it came from
    quint8  part     = 0;
    QString text;
};

struct VideoServer {
    enum Translation { Unknown, Sub, Dub };

    QString name;
    QString link;
    Translation translation = Unknown;
    int resolution = 0;

    VideoServer(const QString& name, const QString& link, Translation translation = Unknown)
        : name(name), link(link), translation(translation)
    {
        static const QRegularExpression re(QStringLiteral("(\\d{3,4})\\s*[pP]"));
        if (const auto match = re.match(this->name); match.hasMatch())
            resolution = match.captured(1).toInt();
    }
};

struct Track {
    QUrl url;
    QString title;
    QString lang;
    int bitrate = 0;
    int height = 0;
    int rank = 0;
    double fps = 0;
    QList<QUrl> alternates;

    Track(const QUrl& url, const QString& title = "", const QString& lang = "", int bitrate = 0)
        : url(url), title(title), lang(lang), bitrate(bitrate) {}

    static QString formatBitrate(int bps) {
        if (bps <= 0) return {};
        if (bps >= 1000000)
            return QString("%1 Mbps").arg(bps / 1000000.0, 0, 'f', 1);
        return QString("%1 kbps").arg(bps / 1000);
    }

};

struct Video : public Track {
    Video(const QUrl& url, const QString& title = "", int resolution = 0,
          int bitrate = 0, const QString& lang = "")
        : Track(url, title, lang, bitrate) { height = resolution; }
    // HDR and Dolby Vision play only when picked, since a normal screen tone-maps them dull
    bool hdr = false;
};

struct Source {
    QList<Video> videos;
    // clarities this account cannot play, listed greyed in the quality menu
    QList<Video> lockedVideos;
    QList<Track> audios;
    QList<Track> subtitles;
    // the language to start in, where one playlist holds a dub beside the original
    QString audioLang;
    bool holed = false;  // pieces of the video are lost, as its probe found
    QString ifSilent;    // what to tell the user when none of it plays

    // never an mpv protocol (av://, edl://, ytdl://) nor a share, whose server Windows would offer the user's sign-in
    static bool trusted(const QUrl &url) {
        return url.scheme() == QLatin1String("https") || url.scheme() == QLatin1String("http")
               || (url.isLocalFile() && url.toLocalFile().mid(1, 1) == QLatin1String(":"));
    }
    void keepTrustedTracks() {
        const auto keep = [](auto &tracks) {
            tracks.removeIf([](const Track &track) { return !trusted(track.url); });
            // a mirror takes a track's place when its host fails
            for (Track &track : tracks) track.alternates.removeIf([](const QUrl &url) { return !trusted(url); });
        };
        keep(videos);
        keep(audios);
        keep(subtitles);
    }
    // the first plays; normal beats HDR even past the cap, and maxHeight 0 is no cap
    void sortTracks(int maxHeight) {
        // Bilibili lists its best audio last
        std::stable_sort(audios.begin(), audios.end(), [](const Track &a, const Track &b) { return a.bitrate > b.bitrate; });
        const auto within = [maxHeight](const Video &video) { return maxHeight <= 0 || video.height <= maxHeight; };
        std::stable_sort(videos.begin(), videos.end(), [&within](const Video &a, const Video &b) {
            if (a.hdr != b.hdr) return !a.hdr;
            if (within(a) != within(b)) return within(a);
            if (a.height != b.height) return within(a) ? a.height > b.height : a.height < b.height;
            if (a.rank != b.rank) return a.rank > b.rank;
            return a.bitrate > b.bitrate;
        });
    }
    QMap<QString, QString> headers;
    // how much its host takes from a download, 0 for any number
    int connections = 0;
    int piecesPerSecond = 0;
    double progress = 0.0;
    double startSeconds = 0.0;

    std::function<QUrl()> refreshPrimaryVideoUrl;

    std::function<QFuture<QList<DanmakuComment>>()> danmakuSource;
    QString danmakuKey;

    void addHeader(const QString& key, const QString& value) {
        headers.insert(key, value);
    }

    void clear() {
        videos.clear();
        lockedVideos.clear();
        audios.clear();
        subtitles.clear();
        audioLang.clear();
        holed = false;
        headers.clear();
        connections = piecesPerSecond = 0;
        refreshPrimaryVideoUrl = {};
        danmakuSource = {};
        danmakuKey.clear();
        progress = 0.0;
        startSeconds = 0.0;
    }
};
