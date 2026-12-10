#pragma once
#include "providers/provider.h"

class PStream : public Provider, public CommentSource
{
public:
    explicit PStream(QObject *parent = nullptr);
    QString name() const override { return "P-Stream"; }
    QString hostUrl() const override { return "https://aether.st/"; }
    QString showUrl(const QString &link) const override;
    QStringList availableTypes() const override { return {tr("Movies"), tr("TV series")}; }

    QList<ShowData>    search       (Client *client, const QString &query, int page, int typeIndex) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QVariantList       sorts        (int typeIndex) const override;
    QVariantList       filterGroups (Client *client, int typeIndex) override;
    QString            tmdbRef      (const QString &showLink) const override;
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;
    // TMDB's reviews stand for comments
    CommentSource *commentSource() override { return this; }
    bool sortsNewest() const override { return false; }
    bool reviews() const override { return true; }
    CommentPage fetchComments(Client *client, const CommentRequest &request) override;

private:
    void fillDetails(ShowData &show, const QJsonObject &json, bool movie) const;
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;

    QJsonObject tmdb(Client *client, const QString &path, QMap<QString, QString> params = {}) const;
    QList<ShowData> collect(const QJsonArray &results, const QString &kind, int showType) const;

    QMap<QString, QString> m_headers;
    QString m_token;
};
