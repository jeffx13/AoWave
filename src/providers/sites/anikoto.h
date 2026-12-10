#pragma once
#include "providers/provider.h"
#include <QMutex>

class Anikoto : public Provider, public CommentSource {
public:
    explicit Anikoto(QObject *parent = nullptr) : Provider(parent) {}
    QString name() const override { return "Anikoto"; }
    QString mark() const override { return "anikoto"; }
    QString hostUrl() const override { return "https://anikototv.bz/"; }

    QString spokenLanguage() const override { return QStringLiteral("ja"); }
    QStringList availableTypes() const override { return {tr("Anime")}; }
    bool publishesAiringTimes() const override { return true; }
    QList<ShowData>    search       (Client *client, const QString &query, int page) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &asked, int page) override;
    QVariantList       sorts        (int typeIndex) const override;
    QVariantList       filterGroups (Client *client, int typeIndex) override;
    bool               filtersSearch(int ) const override { return true; }
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;
    CommentSource *commentSource() override { return this; }
    bool episodeThreads(const QString & ) const override { return true; }
    CommentPage fetchComments(Client *client, const CommentRequest &request) override;

    QList<ShowData> parseShowList(const QString &html);
    static QList<Comment> parseComments(const QString &html);

private:
    Client::Response request(Client *client, const QString &url,
                             const QMap<QString, QString> &headers, bool endAt404 = false) const;
    QJsonObject requestJson(Client *client, const QString &url, const QMap<QString, QString> &headers) const;
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;

    void            loadDetails(Client *client, ShowData &show) const;
    // the number the comments know an episode by, the first one's for the show's own thread
    QString         commentEpisode(Client *client, const QString &showLink, const QString &episodeLink) const;
    // by show, an episode link's number ("" the first's), read again for a link not in it
    mutable QMutex m_commentIdsMutex;
    mutable QHash<QString, QHash<QString, QString>> m_commentIds;
    Source        extractEmbed(Client *client, const QString &embedUrl, const VideoServer &server) const;

    QMap<QString, QString> m_headers = {
        {"User-Agent",       kFirefoxUserAgent},
        {"X-Requested-With", "XMLHttpRequest"},
        {"Referer",          "https://anikototv.bz/"},
    };
};
