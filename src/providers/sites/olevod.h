#pragma once
#include "providers/provider.h"

class Olevod : public Provider, public CommentSource {
public:
    explicit Olevod(QObject *parent = nullptr) : Provider(parent) {}
    QString name() const override { return "OleVod"; }
    QString mark() const override { return "olevod"; }
    QString hostUrl() const override { return "https://www.olevod.com/"; }
    QString showUrl(const QString &link) const override { return hostUrl() + "index.php/vod/detail/id/" + link; }
    QString language() const override { return QStringLiteral("zh_CN"); }

    QStringList availableTypes() const override { return {tr("Anime"), tr("Movies"), tr("TV series"), tr("Variety")}; }
    QList<ShowData>    search       (Client *client, const QString &query, int page) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QVariantList       sorts        (int typeIndex) const override;
    QVariantList       filterGroups (Client *client, int typeIndex) override;
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;
    CommentSource *commentSource() override { return this; }
    bool sortsNewest() const override { return false; }
    CommentPage fetchComments(Client *client, const CommentRequest &request) override;

    QList<ShowData> parseList(const QJsonArray &items, int type = ShowData::None);

private:
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;

    static QString signedUrl(const QString &path);
    static QString vv(qint64 unixSeconds);

    static constexpr const char *kApi = "https://api.olelive.com";
    static constexpr const char *kStatic = "https://static.olelive.com/";
    static constexpr int kTypeIds[] = {4, 1, 2, 3};
    static constexpr int kShowTypes[] = {ShowData::Anime, ShowData::Movie, ShowData::TvSeries, ShowData::Variety};
    static constexpr int kPageSize = 48;

    QMap<QString, QString> m_headers = {
        {"User-Agent", kFirefoxUserAgent},
        {"Origin",     "https://www.olevod.com"},
        {"Referer",    "https://www.olevod.com/"},
    };
};
