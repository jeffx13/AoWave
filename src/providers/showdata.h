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

    bool variety = false;
    bool extra = false;
    int issue = -1;  // 0 for the pilot; an extra's is the issue it belongs to
    QString part;    // 上, 中 or 下
    QDate date;
    QString label;
};

// one of the cast or crew; role is who an actor plays, or a crew member's job
struct Credit
{
    QString name;
    QString role;
    QString photo;
};

// a show the site names beside this one; one without a link is not on the site
struct RelatedShow
{
    QString title;
    QString link;
    QString cover;
    QString note;  // how it relates (Sequel) or what it is (TV · 12 eps)
};

struct ShowData
{
    ShowData(const QString &title = "", const QString &link = "", const QString &coverUrl = "",
             Provider *provider = nullptr, const QString &latestTxt = "", int type = 0)
        : title(title), link(link), coverUrl(coverUrl), provider(provider), latestTxt(latestTxt), type(type) {}

    QString title;
    QString link;
    QString coverUrl;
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
    // the site's tallies by key (favourites, followers, likes, dislikes, comments, danmaku, coins, shares,
    // ratings, reviews)
    QList<std::pair<QString, qint64>> counts;
    QList<RelatedShow> related;
    // an empty value, or a count below 1, is left out
    void addFact(const char *key, const QString &value);
    void addCount(const char *key, qint64 count);

    enum ShowType { None = 0, Anime = 1, Movie = 2, TvSeries = 3, Variety = 4, Documentary = 5, Video = 6 };

    struct WatchState {
        int libraryType = -1;
        int lastWatchedIndex = -1;
        QString lastWatchedLink;
        double progress = 0.0;
        QSharedPointer<PlaylistItem> playlist;
        // the saved row, moved with its episode when the site added or dropped some before it
        int lastWatchedRow(const PlaylistItem &list) const;
    };

    void setPlaylist(QSharedPointer<PlaylistItem> playlist);
    QSharedPointer<PlaylistItem> playlist() const { return m_playlist; }
    // 1 when the site says no more episodes are coming, 0 when it says more are, -1 when it says neither
    int ended() const;

    void addEpisode(int seasonNumber, float number, const QString &episodeLink, const QString &name,
                    bool preview = false);
    void addNumberedEpisode(int seasonNumber, const QString &episodeLink, const QString &label);
    QSharedPointer<PlaylistItem> addVarietyEpisode(int seasonNumber, const QString &episodeLink,
                                                   const VarietyTitle &variety, const QString &more = {});
    bool hasVarietyEpisodes() const;
    // once the list is whole, each extra after its issue, else its day, else where the site put it
    void orderVarietyEpisodes();

private:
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
    // season and number, which find an episode a site re-hosted under a new link; empty without a number
    QString seasonNumber() const { return number >= 0 ? QStringLiteral("%1:%2").arg(season).arg(number) : QString(); }
    int     type;
    bool    preview = false;
    bool    extra = false;
    bool    titled = false;  // the name is the label, so no "Episode N" stands for it
    bool    solo = false;
    // marked watched since its play began, so the player's saves keep it watched
    bool    markedWatched = false;
    // how far a replay of a watched episode got, where its next play starts
    double  replayedTo = 0;
    QWeakPointer<PlaylistItem> queued;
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
    int   episodeCount()  const;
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
    // the saved place, never an extra or a trailer: the pointer's, or the one a look back keeps
    int  placeIndex() const;
    // a look back at an older episode keeps the place until the pointer moves again
    void keepPlace(int row);
    QSharedPointer<PlaylistItem> resumeItem(double watched);
    int  resumeIndex(double watched) const;
    int  continueFrom(int row, double watched) const;
    int  nextUnwatched(int row, double watched) const;
    int  stepRow(int row, int offset) const;
    bool isWatched(int row, int place, double watched) const;
    bool allWatched(double watched) const;
    // rows watched, the place among them whatever its own progress
    int  placeCount(int place, double watched) const;
    // another site's place, by air date, issue and part, number, else position among the mains
    int  matchingRow(int placeNumber, qint64 placeAired, const QString &placeName) const;

    void   setProgress(double fraction);
    double progress() const;

    Provider *provider() const { return m_provider; }

private:
    void updateRowIndices(int startIndex = 0);

    Provider* m_provider = nullptr;
    QWeakPointer<PlaylistItem> m_parent;
    QList<QSharedPointer<PlaylistItem>> m_children;
    int m_currentIndex = -1;
    QWeakPointer<PlaylistItem> m_keptPlace;
    double m_progress = 0.0;
    int m_row = -1;
};

struct DanmakuComment {
    int     timeMs   = 0;
    int     mode     = 1;
    quint32 color    = 0xFFFFFFu;
    int     weight   = 10;
    bool    rated    = false;
    int     fontSize = 25;
    int     pool     = 0;
    int     attr     = 0;
    bool    colorful = false;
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

    // never an mpv protocol (av://, edl://, ytdl://)
    static bool trusted(const QUrl &url) {
        return url.scheme() == QLatin1String("https") || url.scheme() == QLatin1String("http") || url.isLocalFile();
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
    // the one to play first: normal before HDR even past the cap, within the cap (0 is none) the tallest
    // and an unknown height after those, above it the nearest, then the site's rank and the bitrate
    void sortVideos(int maxHeight) {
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
        headers.clear();
        refreshPrimaryVideoUrl = {};
        danmakuSource = {};
        danmakuKey.clear();
        progress = 0.0;
        startSeconds = 0.0;
    }
};
