#pragma once
#include "app/async.h"
#include "net/client.h"
#include <QCoreApplication>
#include <QDate>
#include <QDateTime>
#include <QDeadlineTimer>
#include <QObject>
#include <QVariantMap>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QList>
#include <QMutex>
#include <QThreadPool>
#include <QtConcurrent/QtConcurrentRun>
#include <QTimer>
#include <QAbstractListModel>
#include <QHash>
#include <functional>
#include <numeric>
#include <optional>
#include <qqmlintegration.h>

class Tracker : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;

    enum class ScoreFormat { Point10, Point100, Point5, Point3, Point10Decimal };
    Q_ENUM(ScoreFormat)

    struct Result {
        QString remoteId;
        QString title;
        QStringList otherTitles;
        QString cover;
        int     episodes = 0;
        QString year;
    };

    struct Entry {
        QString remoteId;
        // the row in the user's list, where the site numbers those too
        QString listId;
        bool    valid = false;
        bool    onList = false;
        QString title;
        QString siteUrl;
        int     total = 0;
        QString status, remoteStatus;
        double  score = 0;
        int     progress = 0;
        int     remoteProgress = 0;
        double  remoteScore = 0;
        int     repeat = 0;
        QString started, finished;
        QString notes;
        bool    favourite = false;
        bool    remoteFavourite = false;
        QString malId;
        // the title in the show's own language
        QString original;
        // how many episodes each season has, where one entry is the whole show
        QList<int> seasons;
        // the first episode an update may add, for a site that keeps each play; 0 for all up to progress
        int     from = 0;
        QString error;
        bool    signInNeeded = false;
    };

    // an episode as the show's site numbers it, and the show's episode an entry begins at
    struct Place {
        int through = 0;
        int season = 0, number = 0;
        int begins = 1;
    };
    // its number in the entry
    static int numberIn(const Entry &entry, const Place &place);
    static int listed(const Entry &entry) { return entry.seasons.isEmpty() ? entry.total : std::accumulate(entry.seasons.cbegin(), entry.seasons.cend(), 0); }
    // the season an episode of a whole show falls in and its number there, 0 where there is none
    static std::pair<int, int> seasonOf(const QList<int> &seasons, int episode);

    static bool advance(Entry &entry, int episode, const QStringList &vocabulary, QDate today);
    // begins a completed entry again, one of a single episode with its end
    static bool replay(Entry &entry, int episode, const QStringList &vocabulary, QDate today);

    // one of a show's entries, on a site that has one for each season
    struct Season {
        QString id, malId;
        QString title, original;
        QStringList names;
        // a film, a song or an OVA is no part of the count
        bool    counts = true;
        bool    special = false;
        // 0 while nobody knows
        int     episodes = 0;
        bool    running = false, announced = false;
        // episodes out so far, 0 where the site does not say
        int     aired = 0;
        QDate   began;
        QString status;
        double  score = 0;
        int     progress = 0;
        // the site said how the user stands with it
        bool    read = false;
    };
    virtual bool hasSeasons() const { return false; }
    virtual bool listsFilms() const { return true; }
    // its sequels and prequels and itself, oldest first; empty when the site does not answer
    virtual QList<Season> seasonsWith(Client *client, const QString &remoteId) { Q_UNUSED(client) Q_UNUSED(remoteId) return {}; }

    virtual QString name() const = 0;
    bool isAuthenticated() const { return !accessToken().isEmpty(); }
    QString accountName() const { return m_accountName; }
    // asks the site who is signed in, so a refused token shows before a push fails
    void check();
    bool checking() const { return m_checking; }
    bool refused() const { return m_refused; }
    qint64 checkedAt() const { return m_checkedAt; }

    // "app" is one the user registers, "password" the account's own, "key" one the site hands out
    virtual QString signInWith() const { return QStringLiteral("app"); }
    QString clientId() const;
    void setClientId(const QString &id);
    virtual bool takesClientSecret() const { return true; }
    QString clientSecret() const;
    void setClientSecret(const QString &secret);
    bool canAuthenticate() const { return signInWith() != QLatin1String("app") || !clientId().isEmpty(); }
    virtual QString registrationUrl() const = 0;

    virtual QString registrationHint() const = 0;

    virtual void authenticate() {}
    // with a password or a key, which go to the site and are not kept
    virtual void signIn(const QString &account, const QString &secret) { Q_UNUSED(account) Q_UNUSED(secret) }
    void signOut();
    // a code the user types on the site's page while a sign-in waits for it; empty otherwise
    QString pendingCode() const { return m_pendingCode; }
    virtual void cancelSignIn() { setPendingCode({}); }

    virtual QList<Result> search(Client *client, const QString &query) = 0;
    virtual Entry entryFor(Client *client, const QString &remoteId) = 0;
    virtual QString update(Client *client, const Entry &entry) = 0;

    virtual QStringList statusVocabulary() const = 0;
    virtual QStringList statusLabels() const;
    virtual QVariantMap features() const = 0;
    virtual ScoreFormat scoreFormat() const { return ScoreFormat::Point10; }

    void shutdown();

    // where a site's API answers; tests point it at a local server
    static inline QString apiOverride;
    static QString api(const char *base) { return apiOverride.isEmpty() ? QString::fromLatin1(base) : apiOverride; }

signals:
    void authChanged();

protected:
    struct Grant {
        QString token;
        QString refresh;
        qint64  expiresAt = 0;
    };
    static Grant grantOf(const QJsonObject &answer);

    void storeToken(const Grant &grant);
    void saveUnsaved();
    void loadToken();
    void setAccountName(const QString &name);
    void lookUpAccount(std::function<QString(Client &)> ask);
    // the grant and whose it is; an empty token is a refusal or no answer
    void signInBy(std::function<Grant(Client &, QString &account)> ask, const QString &refusal);
    // asked once per token, for a site that wants its user named in each call
    QString userOf(const QString &token, const std::function<QString()> &ask);
    virtual void fetchViewer() = 0;
    // signOuts is as the check began, so answers about an account since replaced are dropped
    void viewerChecked(const QString &account, bool refused, quint64 signOuts);
    quint64 signOutCount() const;
    QString settingsGroup() const;

    QString accessToken() const;
    Entry signInAgain(Entry entry) const;
    Entry failed(Entry entry, const Client &client) const;
    // serialised, as refresh tokens are single-use; empty on refusal or no answer (*unanswered)
    QString freshToken(Client *client, bool *unanswered = nullptr);
    // refreshed first, or an expired token would read as refused; if that fails the site judges it
    QString tokenToCheck(Client *client) {
        const QString token = freshToken(client);
        return token.isEmpty() ? accessToken() : token;
    }
    Entry noToken(Entry entry, bool unanswered) const;
    virtual Grant refreshGrant(Client *, const QString &) { return {}; }

    template <typename F>
    void runInBackground(F &&task) { m_runs.add(QtConcurrent::run(std::forward<F>(task), m_cancel)); }
    void setPendingCode(const QString &code) {
        if (code == m_pendingCode) return;
        m_pendingCode = code;
        emit authChanged();
    }

private:
    mutable QMutex m_authMutex;
    QMutex         m_refreshMutex;
    QString        m_token;
    QString        m_refreshToken;
    qint64         m_expiresAt = 0;
    quint64        m_signOuts = 0;
    std::optional<Grant> m_unsaved;
    // a token and whose it is
    QPair<QString, QString> m_user;
    QString        m_clientId;
    QString        m_clientSecret;
    QString        m_accountName;
    QString        m_pendingCode;
    bool           m_checking = false;
    bool           m_refused = false;
    // signed in from signed out, which the next account check announces
    bool           m_announce = false;
    qint64         m_checkedAt = 0;
    CancelToken    m_cancel;
    RunSet         m_runs;
};

class LoopbackAuth : public QObject {
    Q_OBJECT
public:
    explicit LoopbackAuth(QObject *parent = nullptr);

    static LoopbackAuth *start(QObject *parent, QPointer<LoopbackAuth> &pending, int port,
                               const QString &service);

    int listen(int port = 0, int timeoutMs = 300000);

    // a redirect without it is ignored, so a page finding the port cannot sign in
    QString state() const { return m_state; }

signals:
    void codeReceived(const QString &code);
    void tokenReceived(const QString &token, qint64 expiresIn);
    void failed(const QString &reason);

private:
    void serve(class QTcpSocket *socket, const QByteArray &contentType, const QByteArray &body);
    bool m_servedBridge = false;
    QString m_state;
};

class AniList : public Tracker {
    Q_OBJECT
public:
    explicit AniList(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("AniList"); }

    void authenticate() override;
    QList<Result> search(Client *client, const QString &query) override;
    Entry entryFor(Client *client, const QString &remoteId) override;
    QString update(Client *client, const Entry &entry) override;
    bool hasSeasons() const override { return true; }
    QList<Season> seasonsWith(Client *client, const QString &remoteId) override { return seasonsWith(client, "id", remoteId); }
    // key is id or idMal; anyone may ask, signed in or not
    QList<Season> seasonsWith(Client *client, const char *key, const QString &id);

    QStringList statusVocabulary() const override {
        return {"CURRENT", "PLANNING", "COMPLETED", "DROPPED", "PAUSED", "REPEATING"};
    }
    QStringList statusLabels() const override {
        return {tr("Watching"), tr("Planned"), tr("Completed"), tr("Dropped"), tr("Paused"), tr("Rewatching")};
    }
    QVariantMap features() const override {
        return {{"rewatches", true}, {"dates", true}, {"notes", true}, {"favourite", true}};
    }
    ScoreFormat scoreFormat() const override { return m_scoreFormat; }

    QString registrationUrl() const override {
        return QStringLiteral("https://anilist.co/settings/developer");
    }
    QString registrationHint() const override {
        return tr("On AniList, create a client with the redirect URL http://127.0.0.1:%1 (no trailing slash), then "
                  "paste its Client ID here. The Client Secret is optional.")
            .arg(kRedirectPort);
    }
    static constexpr int kRedirectPort = 43217;

private:
    QPointer<LoopbackAuth> m_pendingAuth;

    QJsonObject graphql(Client *client, const QString &query, const QJsonObject &variables,
                        QString *error = nullptr);
    void exchangeCode(const QString &code);
    void openAuthorization();
    void fetchViewer() override;

    ScoreFormat m_scoreFormat = ScoreFormat::Point10;
};

class Mal : public Tracker {
    Q_OBJECT
public:
    explicit Mal(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("MyAnimeList"); }

    void authenticate() override;
    QList<Result> search(Client *client, const QString &query) override;
    Entry entryFor(Client *client, const QString &remoteId) override;
    QString update(Client *client, const Entry &entry) override;
    bool hasSeasons() const override { return true; }
    // AniList knows them by MyAnimeList's numbers too
    QList<Season> seasonsWith(Client *client, const QString &remoteId) override;

    QString registrationUrl() const override {
        return QStringLiteral("https://myanimelist.net/apiconfig");
    }
    QString registrationHint() const override {
        return tr("On MyAnimeList, create an API app with the App Redirect URL http://127.0.0.1:%1, then paste its "
                  "Client ID here.")
            .arg(kRedirectPort);
    }
    QStringList statusVocabulary() const override {
        return {"watching", "plan_to_watch", "completed", "dropped", "on_hold", kRewatching};
    }
    QStringList statusLabels() const override {
        return {tr("Watching"), tr("Planned"), tr("Completed"), tr("Dropped"), tr("Paused"), tr("Rewatching")};
    }
    QVariantMap features() const override {
        return {{"rewatches", true}, {"dates", true}, {"notes", true}, {"favourite", false}};
    }

    static constexpr int kRedirectPort = 43218;

private:
    // on the site a mark beside Completed, not a status
    static constexpr char kRewatching[] = "rewatching";
    Grant refreshGrant(Client *client, const QString &refreshToken) override;
    QPointer<LoopbackAuth> m_pendingAuth;

    void fetchViewer() override;
    QString m_verifier;
};

// signs in with a code the user confirms on the site's page
class CodeTracker : public Tracker {
    Q_OBJECT
public:
    using Tracker::Tracker;
    void authenticate() override;
    void cancelSignIn() override;
    // device-code apps have no secret
    bool takesClientSecret() const override { return false; }

    enum class PollOutcome { Pending, SlowDown, SignedIn, Refused };
    static PollOutcome pollOutcome(int code, const QString &error, bool hasToken);

protected:
    virtual Client::Response askForCode(Client &client, const QString &clientId) = 0;
    virtual Client::Response askForToken(Client &client, const QString &clientId, const QString &deviceCode) = 0;

private:
    void pollForToken(const QString &deviceCode, int intervalSecs, int expiresIn);
    QTimer m_poll;
    bool m_polling = false;
};

class Trakt : public CodeTracker {
    Q_OBJECT
public:
    explicit Trakt(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("Trakt"); }

    QList<Result> search(Client *client, const QString &query) override;
    Entry entryFor(Client *client, const QString &remoteId) override;
    QString update(Client *client, const Entry &entry) override;

    QString registrationUrl() const override {
        return QStringLiteral("https://developer.trakt.tv/apps/new");
    }
    QString registrationHint() const override {
        return tr("On Trakt, create an app with the redirect URI %1, then paste its Client ID here.")
            .arg(QLatin1String(kRedirectUri));
    }
    // no real address, since the code is typed, but a renewal must repeat it
    static constexpr char kRedirectUri[] = "urn:ietf:wg:oauth:2.0:oob";
    bool listsFilms() const override { return false; }
    QStringList statusVocabulary() const override {
        return {"watching", "watchlist", "completed"};
    }
    QStringList statusLabels() const override { return {tr("Watching"), tr("Planned"), tr("Completed")}; }
    QVariantMap features() const override {
        return {{"rewatches", false}, {"dates", false}, {"notes", false}, {"favourite", false}};
    }

private:
    Client::Response askForCode(Client &client, const QString &clientId) override;
    Client::Response askForToken(Client &client, const QString &clientId, const QString &deviceCode) override;
    Grant refreshGrant(Client *client, const QString &refreshToken) override;
    void fetchViewer() override;
};

class Kitsu : public Tracker {
    Q_OBJECT
public:
    explicit Kitsu(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("Kitsu"); }

    QString signInWith() const override { return QStringLiteral("password"); }
    void signIn(const QString &account, const QString &secret) override;
    QList<Result> search(Client *client, const QString &query) override;
    Entry entryFor(Client *client, const QString &remoteId) override;
    QString update(Client *client, const Entry &entry) override;

    QString registrationUrl() const override { return {}; }
    QString registrationHint() const override {
        return tr("Your password goes to Kitsu once and is not kept.");
    }
    QStringList statusVocabulary() const override {
        return {"current", "planned", "completed", "dropped", "on_hold", kRewatching};
    }
    QStringList statusLabels() const override {
        return {tr("Watching"), tr("Planned"), tr("Completed"), tr("Dropped"), tr("Paused"), tr("Rewatching")};
    }
    QVariantMap features() const override {
        return {{"rewatches", true}, {"dates", true}, {"notes", true}, {"favourite", false}};
    }
    // a site's half points, whichever of its scales the account shows them in
    ScoreFormat scoreFormat() const override { return ScoreFormat::Point10Decimal; }

private:
    // on the site a flag beside the status, not a status
    static constexpr char kRewatching[] = "rewatching";
    Grant grantFor(Client &client, const QMap<QString, QString> &form);
    Grant refreshGrant(Client *client, const QString &refreshToken) override;
    void fetchViewer() override;
};

class Simkl : public CodeTracker {
    Q_OBJECT
public:
    explicit Simkl(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("Simkl"); }

    QList<Result> search(Client *client, const QString &query) override;
    Entry entryFor(Client *client, const QString &remoteId) override;
    QString update(Client *client, const Entry &entry) override;

    QString registrationUrl() const override {
        return QStringLiteral("https://simkl.com/settings/developer/");
    }
    QString registrationHint() const override {
        return tr("On Simkl, create an app of the type \"%1\", then paste its Client ID here.")
            .arg(QStringLiteral("TV, devices & command line"));
    }
    QStringList statusVocabulary() const override {
        return {"watching", "plantowatch", "completed", "dropped", "hold"};
    }
    QStringList statusLabels() const override {
        return {tr("Watching"), tr("Planned"), tr("Completed"), tr("Dropped"), tr("Paused")};
    }
    QVariantMap features() const override {
        return {{"rewatches", false}, {"dates", false}, {"notes", false}, {"favourite", false}};
    }
    // more than one POST a second and the site blocks the account for a while; tests wait less
    static inline int postGapMs = 1000;

private:
    Client::Response askForCode(Client &client, const QString &clientId) override;
    Client::Response askForToken(Client &client, const QString &clientId, const QString &deviceCode) override;
    Grant refreshGrant(Client *client, const QString &refreshToken) override;
    void fetchViewer() override;
    QString address(const QString &path, const QString &query = {}) const;
    Client::Response send(Client &client, const QString &path, const QJsonDocument &body, const QString &token,
                          const QString &query = {});
    std::optional<double> scoreOf(Client &client, const QString &token, const QString &kind, int id);

    QMutex m_sending;
    qint64 m_nextPost = 0;
    struct Ratings {
        QString     changed;
        QHash<int, double> scores;
    };
    QMutex m_ratingsMutex;
    QHash<QString, Ratings> m_ratings;
};

class Bangumi : public Tracker {
    Q_OBJECT
public:
    explicit Bangumi(QObject *parent = nullptr);
    QString name() const override { return QStringLiteral("Bangumi"); }

    QString signInWith() const override { return QStringLiteral("key"); }
    void signIn(const QString &account, const QString &secret) override;
    QList<Result> search(Client *client, const QString &query) override;
    Entry entryFor(Client *client, const QString &remoteId) override;
    QString update(Client *client, const Entry &entry) override;
    bool hasSeasons() const override { return true; }
    QList<Season> seasonsWith(Client *client, const QString &remoteId) override;

    QString registrationUrl() const override {
        return QStringLiteral("https://next.bgm.tv/demo/access-token");
    }
    QString registrationHint() const override {
        return tr("On Bangumi, create an access token, then paste it here.");
    }
    QStringList statusVocabulary() const override { return {"3", "1", "2", "5", "4"}; }
    QStringList statusLabels() const override {
        return {tr("Watching"), tr("Planned"), tr("Completed"), tr("Dropped"), tr("Paused")};
    }
    QVariantMap features() const override {
        return {{"rewatches", false}, {"dates", false}, {"notes", true}, {"favourite", false}};
    }

private:
    void fetchViewer() override;
};

class TrackerList : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int authenticatedCount READ authenticatedCount NOTIFY changed)
public:
    enum Role { NameRole = Qt::UserRole, AuthenticatedRole, AccountRole, CheckingRole, RefusedRole, CheckedAtRole, PendingCodeRole };

    explicit TrackerList(QObject *parent = nullptr) : QAbstractListModel(parent) {
        m_pushPool.setMaxThreadCount(1);
        m_pushPool.setExpiryTimeout(kIdleThreadMs);
        // the grace counts from the quit's start, so pushes run beside the quit's other work
        connect(qApp, &QCoreApplication::aboutToQuit, this, [this] { m_quitGrace.setRemainingTime(kQuitGraceMs); });
    }
    ~TrackerList() override;
    void finish();

    void setTrackers(QList<Tracker *> &&trackers);

    static Tracker *byName(const QString &name) { return s_byName.value(name, nullptr); }
    int authenticatedCount() const;

    Q_INVOKABLE QStringList names() const;
    Q_INVOKABLE QStringList authenticatedNames() const;
    Q_INVOKABLE void authenticate(const QString &name);
    Q_INVOKABLE QString signInWith(const QString &name) const;
    Q_INVOKABLE void signIn(const QString &name, const QString &account, const QString &secret);
    Q_INVOKABLE void signOut(const QString &name);
    Q_INVOKABLE void cancelSignIn(const QString &name);
    Q_INVOKABLE void check(const QString &name);
    // checks each signed-in list not checked for 10 minutes, as Trackers and sync opens
    Q_INVOKABLE void checkIfOld();
    Q_INVOKABLE QVariantMap features(const QString &name) const;

    Q_INVOKABLE QString clientId(const QString &name) const;
    Q_INVOKABLE void setClientId(const QString &name, const QString &id);
    Q_INVOKABLE bool takesClientSecret(const QString &name) const;
    Q_INVOKABLE QString clientSecret(const QString &name) const;
    Q_INVOKABLE void setClientSecret(const QString &name, const QString &secret);
    Q_INVOKABLE bool canAuthenticate(const QString &name) const;
    Q_INVOKABLE QString registrationUrl(const QString &name) const;
    Q_INVOKABLE QString registrationHint(const QString &name) const;

    // {max, step, decimals}, since a fixed 0-100 spinner writes 85 into a POINT_10 account
    Q_INVOKABLE QVariantMap scoreScale(const QString &name) const;

    // a failed automatic push waits 1, then 5 of these; tests shorten it
    static inline int retryMinuteMs = 60'000;
    struct Episode {
        QString tracker, showLink, remoteId;
        Tracker::Place place;
        // an automatic one is sent again only while its entry is still linked
        std::function<bool()> stands;
    };
    void sendEpisode(const Episode &episode, int attempt = 0);
    void replay(const Episode &episode);

    static QVariantMap toMap(const Tracker::Entry &entry);
    static Tracker::Entry fromMap(const QVariantMap &map);

    // a site's title without its remarks in brackets
    Q_INVOKABLE QString searchTitle(const QString &title) const;
    // the rows of a search named exactly so, by main title or, with none, by another name
    Q_INVOKABLE QList<int> sameTitle(const QString &title, const QVariantList &results) const;
    Q_INVOKABLE void search(const QString &name, const QString &query);
    void load(const QString &name, const QString &showLink, const QString &remoteId);
    // without accents on Latin letters, which AniList's search takes for other letters
    Q_INVOKABLE static QString plain(const QString &text);
    // the season a title names, 0 for none
    static int seasonIn(const QString &title);
    // work of a push runs with the pushes, so that quitting waits for it
    template <typename F> void run(bool pushes, F &&task) {
        if (pushes && !m_quitGrace.isForever()) m_quitGrace.setRemainingTime(kQuitGraceMs);
        if (pushes) m_pushes.add(QtConcurrent::run(&m_pushPool, std::forward<F>(task), m_pushCancel));
        else m_runs.add(QtConcurrent::run(std::forward<F>(task), m_cancel));
    }
    // the fields edited, which go over the entry as the site has it then
    Q_INVOKABLE void pushEntry(const QString &name, const QString &showLink, const QVariantMap &changes);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void changed();
    void searchFinished(QString tracker, QString query, QVariantList results, QString error);
    void entryLoaded(QString tracker, QString showLink, QVariantMap entry);
    void pushFinished(QString tracker, QString showLink, bool ok, QString error, QVariantMap entry, bool automatic);
    // the first episode of an entry the site has as completed was watched again
    void seenAgain(QString tracker, QString showLink, QString remoteId);

private:

    QList<Tracker *> m_trackers;
    static inline QHash<QString, Tracker *> s_byName;
    CancelToken m_cancel;
    RunSet m_runs;
    // one push at a time, so each reads what the last wrote; one slow site holds up all trackers
    QThreadPool m_pushPool;
    CancelToken m_pushCancel;
    RunSet m_pushes;
    static constexpr int kQuitGraceMs = 5000;
    void stop();

    QDeadlineTimer m_quitGrace{QDeadlineTimer::Forever};
    // tells of each failed push that waits to be sent again
    QHash<int, std::function<void()>> m_retries;
    int m_lastRetry = 0;
};
