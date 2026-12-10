#pragma once
#include "providers/provider.h"

class Duboku : public Provider {
public:
    explicit Duboku(QObject *parent = nullptr) : Provider(parent) {}
    QString name() const override { return "Duboku"; }
    QString hostUrl() const override { return "https://www.duboku.lv/"; }
    QString showUrl(const QString &link) const override { return hostUrl() + "v/" + link + ".html"; }
    QString episodeUrl(const PlaylistItem &episode) const override { return hostUrl() + "p/" + episode.link + ".html"; }
    QString language() const override { return QStringLiteral("zh_CN"); }

    QStringList availableTypes() const override { return {tr("Anime"), tr("Movies"), tr("TV series"), tr("Variety")}; }
    QList<ShowData>    search       (Client *client, const QString &query, int page, int typeIndex) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;

    QList<ShowData> parseList(const QString &html, int showType);

private:
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;

    QList<ShowData> listing(Client *client, int page, int typeIndex, const QString &by);
    QString absolute(const QString &path) const;

    static int showTypeOf(const QString &label);

    static constexpr int kTypeIds[] = {4, 1, 2, 3};
    static constexpr int kShowTypes[] = {ShowData::Anime, ShowData::Movie, ShowData::TvSeries, ShowData::Variety};

    QMap<QString, QString> m_headers = {
        {"User-Agent", kFirefoxUserAgent},
        {"Referer",    "https://www.duboku.lv/"},
    };
};
