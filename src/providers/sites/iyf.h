#pragma once
#include "app/async.h"
#include "net/client.h"
#include "providers/provider.h"
#include <QCoreApplication>
#include <QDate>
#include <QFuture>
#include <QJsonArray>
#include <functional>
#include <memory>
#include <optional>

class IyfAccount;
class IyfLogin;

class IyfApi {
    Q_DECLARE_TR_FUNCTIONS(IyfApi)
public:
    struct Hosts {
        QString home = QStringLiteral("https://www.kubb.tv");
        QString api = QStringLiteral("https://m10.kubb.tv");
    };
    struct Keys {
        QString pub, priv;
        bool isEmpty() const { return pub.isEmpty() || priv.isEmpty(); }
    };
    struct Session {
        QString uid, expire, gid, sign, token;
        bool isEmpty() const { return uid.isEmpty() || sign.isEmpty() || token.isEmpty(); }
        QString query() const;
        bool operator==(const Session &) const = default;
    };
    struct Reply {
        int code = -1;
        QString message;
        QJsonArray info;
        // the site said something, if only an error page
        bool heard = false;
        bool ok() const { return code == 0; }
        bool signatureRefused() const { return code == 1 && message.contains(QStringLiteral("签名")); }
        bool sessionExpired() const { return code == 2 || code == 4; }
    };
    struct SignIn {
        Session session;
        QString autoLoginKey;
        QString userName, nickName;
    };
    struct Membership {
        QString uid, name;
        QString tier;
        int daysLeft = 0;
        QDate until;
        int level = -1;
        qint64 experience = -1, nextLevel = -1, coins = -1;
        QString since, lastLogin, region;
        int phoneBound = -1;
        bool member() const { return daysLeft > 0; }
    };

    // two constructors, since clang cannot default to Hosts{} before the class is complete
    IyfApi();
    explicit IyfApi(Hosts hosts);

    const Hosts &hosts() const { return m_hosts; }

    static QString sign(const QString &input, const Keys &keys);
    Keys keys(Client *client) const;
    void forgetKeys() const;

    Reply call(Client *client, const std::function<Client::Response(const Keys &)> &send) const;
    Reply get(Client *client, const QString &path, const QString &query, const QString &sent = {}) const;

    std::optional<SignIn> signIn(Client *client, const QString &token) const;
    std::optional<QString> tokenFor(Client *client, const QString &autoLoginKey) const;
    enum class Standing { Good, Expired, Elsewhere, Unknown };
    struct Profile {
        Standing state = Standing::Unknown;
        std::optional<Membership> member;
    };
    Profile profile(Client *client, const Session &session) const;
    struct Permission {
        QString title;
        bool valid = false;
    };
    QList<Permission> permissions(Client *client, const Session &session) const;

private:
    static Reply reply(const Client::Response &response);

    Hosts m_hosts;
};

class Iyf : public Provider, public DanmakuSource, public CommentSource
{
public:
    explicit Iyf(QObject *parent = nullptr, IyfApi::Hosts hosts = {});

    QString name() const override { return "爱壹帆"; }
    QString mark() const override { return "iyf"; }
    QString hostUrl() const override { return "https://www.kubb.tv"; }
    QString showUrl(const QString &link) const override { return hostUrl() + "/play/" + link; }
    QString language() const override { return QStringLiteral("zh_CN"); }
    QStringList availableTypes() const override {
        return {tr("Anime"), tr("Movies"), tr("TV series"), tr("Variety"), tr("Documentaries")};
    }
    bool findsPeople() const override { return true; }
    Account *account() override;

    QList<ShowData>    search       (Client *client, const QString &query, int page) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QVariantList       sorts        (int typeIndex) const override;
    QVariantList       filterGroups (Client *client, int typeIndex) override;
    DanmakuSource *danmaku() override { return this; }
    QList<DanmakuComment> comments(Client *client, const QVariantMap &ids) override;
    CommentSource *commentSource() override { return this; }
    CommentPage fetchComments(Client *client, const CommentRequest &request) override;
    QList<VideoServer> loadServers  (Client *, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override { return sourceFor(client, server, session()); }
    Source           lastResort   (Client *client, const VideoServer &server) override;
    IyfApi::Session    session      () const;
    static QString     cover        (const QString &image);
    static QString     clarityLabel (int height, const QString &name);
    // how far a show is, from the site's lastName
    static QString     progressText (const QString &last);
    QString            detailCover  (const QString &url) const override;

private:
    int             loadShow(Client *client, ShowData &show, LoadParts parts) const override;
    QJsonObject     callApi (Client *client, const QString &path, const QString &query) const;
    QJsonObject     detail  (Client *client, const QString &link) const;
    static QJsonArray listOf(const IyfApi::Reply &reply, const char *field);
    QList<RelatedShow> related(Client *client, const QJsonObject &info, const QString &link) const;
    QString         commentId(Client *client, const QString &showLink) const;
    void            renewIfOver(Client *client, const IyfApi::Session &session) const;
    Source          sourceFor(Client *client, const VideoServer &server, const IyfApi::Session &viewer);
    // with the account, then as a guest where the site refuses that
    IyfApi::Reply   askAsViewer(Client *client, const std::function<IyfApi::Reply(const IyfApi::Session &)> &ask) const;

    static constexpr const char *kCategoryIds[] = {
        "0,1,6",
        "0,1,3",
        "0,1,4",
        "0,1,5",
        "0,1,7",
    };
    static constexpr const char *kGenreLists[] = {
        "AnimeType", "FilmType", "TvType", "VarietyType", "DocumentaryType",
    };
    static constexpr ShowData::ShowType kShowTypes[] = {
        ShowData::Anime, ShowData::Movie, ShowData::TvSeries,
        ShowData::Variety, ShowData::Documentary,
    };

    const QMap<QString, QString> m_headers = {
        {"referer", "https://www.kubb.tv"},
        {"X-Requested-With", "XMLHttpRequest"},
    };

    IyfApi m_api;
    IyfAccount *m_account;
    mutable QHash<QString, QString> m_commentIds;
    mutable QMutex m_commentIdsMutex;
};

class IyfAccount : public Account {
    Q_OBJECT
    QML_ANONYMOUS
public:
    explicit IyfAccount(IyfApi api, QObject *parent = nullptr);
    ~IyfAccount() override;

    QString label() const override { return QStringLiteral("爱壹帆 (iyf)"); }
    QString hint() const override;
    QString offlineHint() const override;

    void signIn() override;
    void signInWithToken(const QString &token);
    // renews a session the site refuses, and says once if it cannot
    void renew();
    // a video server turned the account away, so the card says what stands behind it
    void refused();
    void refresh() override;
    void signOut() override;

    IyfApi::Session session() const;
    static QDateTime sessionEnd(const QString &expire);

protected:
    void adopted() override;

private:
    void look();
    void signedInWith(const IyfApi::SignIn &signedIn);
    static Fields fieldsOf(const IyfApi::Session &session, const QString &autoLoginKey, const QString &name);
    static QList<QPair<QString, QString>> detailsOf(const IyfApi::Membership *member, const QString &uid, const QList<IyfApi::Permission> &permissions, bool renews);

    IyfApi m_api;
    CancelToken m_cancel;
    QFuture<void> m_signIn, m_check;
    bool m_signingIn = false, m_checking = false, m_recheck = false, m_tellEnded = false;
    QDateTime m_refusedAt;
    // the token of a session that could not be renewed, so nothing retries it
    QString m_endedToken;
    std::unique_ptr<IyfLogin> m_login;
};
