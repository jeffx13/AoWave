#pragma once
#include "providers/provider.h"

class PStream : public Provider, public CommentSource
{
public:
    explicit PStream(QObject *parent = nullptr);
    QString name() const override { return "P-Stream"; }
    QString mark() const override { return "pstream"; }
    QString hostUrl() const override { return "https://aether.st/"; }
    QString showUrl(const QString &link) const override;
    QStringList availableTypes() const override { return {tr("Movies"), tr("TV series")}; }
    bool findsPeople() const override { return true; }

    QList<ShowData>    search       (Client *client, const QString &query, int page) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QVariantList       sorts        (int typeIndex) const override;
    QVariantList       filterGroups (Client *client, int typeIndex) override;
    QString            tmdbRef      (const QString &showLink) const override;
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;
    // TMDB's poster in a large size for a film or series of exactly that title, or nothing
    QString poster(Client *client, const QString &title) const;
    // TMDB's reviews stand for comments
    CommentSource *commentSource() override { return this; }
    bool sortsNewest() const override { return false; }
    bool reviews() const override { return true; }
    CommentPage fetchComments(Client *client, const CommentRequest &request) override;

    // the last aired episode, never a special, cuts list and count, as TMDB lists announced ones too
    struct Aired {
        int season = 1, episode = 0;
        int total = 0;
        explicit Aired(const QJsonObject &series);
        bool reaches(int s, int e) const { return s < season || (s == season && e <= episode); }
    };

private:
    void fillDetails(ShowData &show, const QJsonObject &json, bool movie) const;
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;

    QJsonObject tmdb(Client *client, const QString &path, QMap<QString, QString> params = {}) const;
    QList<ShowData> collect(const QJsonArray &results, const QString &listed = {}) const;
    QStringList     genreNames(Client *client, const QString &kind, const QJsonArray &genres) const;

    QMap<QString, QString> m_headers;
    QString m_token;
};
