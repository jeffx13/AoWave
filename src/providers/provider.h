#pragma once
#include "app/settings.h"
#include "net/client.h"
#include "providers/showdata.h"
#include <QDate>
#include <QDateTime>
#include <QMutex>
#include <QVariantMap>
#include <algorithm>
#include <qqmlintegration.h>

class Account : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QString label           READ label           NOTIFY changed)
    Q_PROPERTY(QString hint            READ hint            NOTIFY changed)
    Q_PROPERTY(QString offlineHint     READ offlineHint     NOTIFY changed)
    Q_PROPERTY(bool    syncsProgress   READ syncsProgress   CONSTANT)
    Q_PROPERTY(bool    signedIn        READ signedIn        NOTIFY changed)
    Q_PROPERTY(QString name            READ name            NOTIFY changed)
    Q_PROPERTY(QString membership      READ membership      NOTIFY changed)
    Q_PROPERTY(QString tone            READ tone            NOTIFY changed)
    Q_PROPERTY(QString expiry          READ expiry          NOTIFY changed)
    Q_PROPERTY(QString checked         READ checked         NOTIFY changed)
    Q_PROPERTY(QString problem         READ problem         NOTIFY changed)
    Q_PROPERTY(QString caution         READ caution         NOTIFY changed)
    Q_PROPERTY(bool    unreachable     READ unreachable     NOTIFY changed)
    Q_PROPERTY(QVariantList details    READ details         NOTIFY changed)
    Q_PROPERTY(bool    busy            READ busy            NOTIFY changed)
    Q_PROPERTY(QString loginQr         READ loginQr         NOTIFY loginChanged)
    Q_PROPERTY(QString loginStatus     READ loginStatus     NOTIFY loginChanged)
public:
    using Fields = QMap<QString, QString>;
    struct Standing {
        bool signedIn = false;
        QString name;
        bool asked = false;
        bool member = false;
        QString plan;
        QDate until;
        bool lifetime = false;
        QDateTime sessionEnds;
        QDateTime checkedAt;
        QString problem;
        // the problem is no answer from the site, which a new check may cure
        bool unreachable = false;
        QString caution;
        QList<QPair<QString, QString>> details;
    };

    Account(const Config::Section &store, QObject *parent = nullptr);

    virtual QString label() const = 0;
    virtual QString hint() const { return {}; }
    virtual QString offlineHint() const { return {}; }
    virtual bool syncsProgress() const { return false; }

    const Standing &standing() const { return m_standing; }
    bool signedIn() const { return m_standing.signedIn; }
    QString name() const { return m_standing.name; }
    QString problem() const { return m_standing.problem; }
    QString caution() const { return m_standing.caution; }
    bool unreachable() const { return m_standing.unreachable; }
    QVariantList details() const;
    bool busy() const { return m_busy; }
    QString membership() const;
    QString tone() const;
    QString expiry() const;
    QString checked() const;
    QString loginQr() const { return m_loginQr; }
    QString loginStatus() const { return m_loginStatus; }

    Fields fields() const;
    // a session's end is told once, across restarts too; key is where the last one told is kept
    static bool shouldTellEnded(const QString &key, const QString &session);

    Q_INVOKABLE virtual void signIn() {}
    Q_INVOKABLE virtual void copyLoginLink() const {}
    Q_INVOKABLE virtual void cancelLogin() {}
    Q_INVOKABLE virtual void refresh() = 0;
    Q_INVOKABLE void refreshIfOld() {
        const QDateTime at = m_standing.checkedAt;
        if (signedIn() && !m_busy && (!at.isValid() || at.secsTo(QDateTime::currentDateTime()) > 10 * 60)) refresh();
    }
    Q_INVOKABLE virtual void signOut();

signals:
    void changed();
    void loginChanged();
    void sessionChanged();

protected:
    void keep(const Fields &fields);
    virtual void adopted() {}
    void setStanding(const Standing &standing);
    void setBusy(bool busy);
    void setLogin(const QString &status, const QString &qr = {});

private:
    void remember(const Fields &fields);

    const char *m_store;
    mutable QMutex m_fieldsMutex;
    Fields m_fields;
    Standing m_standing;
    bool m_busy = false;
    QString m_loginQr, m_loginStatus;
};

struct BrowseRequest {
    QString query;
    int typeIndex = 0;
    QString sort;  // one of the site's sorts(), the first when empty
    // group key to option value, typed minimum or day range ("7" days, "2026-01-01,2026-02-01")
    QVariantMap filters;
    QString filter(const char *key) const { return filters.value(QLatin1String(key)).toString(); }
};

class WatchHistory {
public:
    virtual ~WatchHistory() = default;
    virtual bool reportProgress(Client *client, const QString &episodeLink, double seconds, double duration) = 0;
    struct RemoteProgress {
        double seconds = 0;
        bool   valid = false;
        bool   answered = false;   // the site answered, with or without a place
    };
    virtual RemoteProgress fetchProgress(Client *client, const QString &episodeLink) = 0;
};

class DanmakuSource {
public:
    virtual ~DanmakuSource() = default;
    [[nodiscard]] virtual QList<DanmakuComment> comments(Client *client, const QVariantMap &ids) = 0;
};

// plain text, with each emote's key such as [doge] where it stood
struct Comment {
    QString id;
    QString author;
    QString avatar;
    QString text;
    QHash<QString, QString> emotes;  // a key in the text to its picture
    QStringList pictures;
    qint64 postedAt = 0;  // epoch seconds; 0 when the site gives only words
    QString posted;       // those words (8 小时前)
    qint64 likes = 0;
    int replyCount = 0;
    bool pinned = false;
    bool spoiler = false;
    bool markdown = false;  // **bold** and _italic_ in the text
    QString more;  // what else the site needs to fetch its replies
};

// where the tests' stand-in sites keep their pictures
inline QStringList standInPictures;

// the only picture urls site data may load, since file:// opens a local or shared file
inline bool webAddress(const QUrl &url) {
    if (std::any_of(standInPictures.cbegin(), standInPictures.cend(), [&](const QString &place) { return url.toString().startsWith(place); })) return true;
    return (url.scheme() == QLatin1String("https") || url.scheme() == QLatin1String("http")) && !url.host().isEmpty();
}

// emote <img>s (class face, emo, sticker) leave keys, others join pictures; urls resolve on page
void readCommentHtml(Comment &comment, const QString &html, const QUrl &page);

struct CommentPage {
    QList<Comment> comments;
    // replies the site sent along, by their parent's id; all of them when as many as its count
    QHash<QString, QList<Comment>> replies;
    qint64 total = -1;  // -1 when the site does not say
    QString next;       // asks for the following page; empty after the last
};

// a page of the show's thread or an episode's, or with a parent, of that comment's replies
struct CommentRequest {
    QString showLink;
    QString episodeLink;  // empty for the show's own thread
    bool newest = false;
    QString cursor;  // empty for the first page
    QString parentId;
    QString parentMore;
};

class CommentSource {
public:
    virtual ~CommentSource() = default;
    virtual bool showThread(const QString & ) const { return true; }
    virtual bool episodeThreads(const QString & ) const { return false; }
    virtual bool sortsNewest() const { return true; }
    virtual bool reviews() const { return false; }
    [[nodiscard]] virtual CommentPage fetchComments(Client *client, const CommentRequest &request) = 0;
};

class Provider : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString name READ name CONSTANT)
    Q_PROPERTY(QString hostUrl READ hostUrl CONSTANT)
    Q_PROPERTY(QUrl logo READ logo CONSTANT)
    Q_PROPERTY(QString language READ language CONSTANT)
    Q_PROPERTY(bool findsPeople READ findsPeople CONSTANT)
public:
    explicit Provider(QObject *parent = nullptr) : QObject(parent) {}

    virtual QString name() const = 0;
    virtual QString hostUrl() const = 0;
    virtual QString mark() const { return {}; }
    QUrl logo() const { return mark().isEmpty() ? QUrl() : QUrl(QStringLiteral("qrc:/App/resources/images/sites/%1.webp").arg(mark())); }
    virtual QString language() const { return QStringLiteral("en"); }
    // the ISO 639 code of what its shows are spoken in, where none says so itself
    virtual QString spokenLanguage() const { return language().startsWith(QLatin1String("zh")) ? QStringLiteral("zh") : QString(); }
    virtual bool burnsSubtitles() const { return language().startsWith(QLatin1String("zh")); }
    virtual QStringList availableTypes() const = 0;
    // a search for a director or an actor finds their shows
    virtual bool findsPeople() const { return false; }

    // search returns shows of every type, each tagged with its own
    [[nodiscard]] virtual QList<ShowData>    search       (Client *client, const QString &query, int page) = 0;
    // Browse's list; a request with a query comes only when filtersSearch(its type)
    [[nodiscard]] virtual QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) = 0;
    [[nodiscard]] virtual QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const = 0;
    [[nodiscard]] virtual Source           extractSource(Client *client, VideoServer server) = 0;

    // default first; "figure" is what cards show ("score", "views", "text"); some values have hotkeys
    virtual QVariantList sorts(int typeIndex) const;
    // may add kind ("min", day "range"), none, sorts (and "search"), when {group: value}, local (in app)
    [[nodiscard]] virtual QVariantList filterGroups(Client *, int ) { return {}; }
    // a type searched by itself, with its filters, through browse
    virtual bool filtersSearch(int ) const { return false; }

    static QVariantMap option(const QString &value, const QString &label, const QVariantMap &more = {});
    static QVariantMap group(const QString &key, const QString &label, const QVariantList &options,
                             const QVariantMap &more = {});
    static QVariantList yearOptions(int newest, int oldest);
    static QVariantMap statusGroup(const QStringList &values);
    static QVariantMap seasonGroup(const QStringList &values);
    static QString seasonName(const QString &name);
    // ISO 3166 codes named in the app's language, and ISO 639 codes in their own
    static QVariantList countryOptions(const QStringList &codes);
    static QVariantList languageOptions(const QStringList &codes);
    // an ISO 639 code named in the app's language, the rarer ones in English
    static QString languageName(const QString &code);
    // turns "Oct 3, 2020 to ?" into "2020-10-03 to ?", which Details shows in the app's language
    static QString isoDates(const QString &text);
    // a failed fetch throws the client's own wording; the URL and body go to the log
    static Client::Response getOrThrow(Client *client, const QString &session, const QString &header,
                                       const QString &url, const QMap<QString, QString> &headers,
                                       bool endAt404 = false);
    // as the site's language writes it, such as 1.2万 and 3小时前 on Chinese sites, else 12K
    static QString countText(qint64 count, const QString &language);
    static QString agoText(qint64 at, qint64 now, const QString &language);
    // epoch seconds, 0 an open end; "7" is 7 days to the hour, date pairs are whole local days
    static std::pair<qint64, qint64> timeRange(const QString &value);

    virtual QString tmdbRef(const QString & ) const { return {}; }

    virtual bool parseUrl(const QUrl &, QString &, int &) const { return false; }
    virtual QString showUrl(const QString & ) const { return {}; }
    virtual QString episodeUrl(const PlaylistItem & ) const { return {}; }
    virtual bool playsDirectly(const QString & ) const { return false; }

    virtual Account *account() { return nullptr; }

    virtual WatchHistory *watchHistory() { return nullptr; }

    virtual DanmakuSource *danmaku() { return nullptr; }

    virtual CommentSource *commentSource() { return nullptr; }

    virtual bool publishesAiringTimes() const { return false; }

    virtual QString detailCover(const QString &cover) const { return cover; }

    enum LoadPart {
        CountOnly = 0x1,
        Episodes  = 0x2,
        Details   = 0x4,
    };
    Q_DECLARE_FLAGS(LoadParts, LoadPart)

    void offerDanmaku(Source &info, const QString &key, const QVariantMap &ids);

    // another way to a video whose servers all failed, asked only then
    virtual Source lastResort(Client *, const VideoServer &) { return {}; }

    int loadShow(Client *client, ShowData &show) const {
        LoadParts parts = Details;
        if (!show.playlist()) parts |= Episodes;
        return loadOrdered(client, show, parts);
    }
    int fetchEpisodeCount(Client *client, ShowData &show) const { return loadOrdered(client, show, CountOnly); }
    int fetchEpisodeCountAndAiring(Client *client, ShowData &show) const {
        return loadOrdered(client, show, publishesAiringTimes() ? Details : CountOnly);
    }
    void loadPlaylist(Client *client, ShowData &show) const { loadOrdered(client, show, Episodes); }

    void setPreferredServer(const QString &serverName) {
        QMutexLocker lock(&m_preferredServerMutex);
        m_preferredServer = serverName;
    }
    virtual QString preferredServer() const {
        QMutexLocker lock(&m_preferredServerMutex);
        return m_preferredServer;
    }

protected:
    virtual int loadShow(Client *client, ShowData &show, LoadParts parts) const = 0;

private:
    int loadOrdered(Client *client, ShowData &show, LoadParts parts) const {
        int count = loadShow(client, show, parts);
        show.tidy();
        if (const auto list = show.playlist()) {
            list->year = show.year();
            list->kind = show.type;
        }
        show.orderVarietyEpisodes();
        // in order first, since only then is a list of extras alone what the show is
        if (parts.testFlag(CountOnly) && show.playlist()) count = show.playlist()->episodeCount();
        if (count == 0 && (parts & Details) && !show.description.isEmpty() && !client->isCancelled()
            && client->lastError().isEmpty())
            client->setLastError(tr("No episodes have aired yet."));
        return count;
    }

    QString m_preferredServer;
    mutable QMutex m_preferredServerMutex;
};

Q_DECLARE_OPERATORS_FOR_FLAGS(Provider::LoadParts)
