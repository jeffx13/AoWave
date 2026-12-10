#pragma once
#include "providers/provider.h"

class Duboku : public Provider {
public:
    explicit Duboku(QObject *parent = nullptr) : Provider(parent) {}
    QString name() const override { return "Duboku"; }
    QString mark() const override { return "duboku"; }
    QString hostUrl() const override { return "https://www.dbku.tv/"; }
    QString showUrl(const QString &link) const override { return hostUrl() + link + ".html"; }
    QString episodeUrl(const PlaylistItem &episode) const override { return hostUrl() + episode.link + ".html"; }
    QString language() const override { return QStringLiteral("zh_CN"); }

    QStringList availableTypes() const override { return {tr("Anime"), tr("Movies"), tr("TV series"), tr("Variety")}; }
    bool findsPeople() const override { return true; }
    QList<ShowData>    search       (Client *client, const QString &query, int page) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;

    QList<ShowData> parseList(const QString &html, int showType);
    static QString videoUrl(const QString &playerPage);

private:
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;

    QString coverOf(QString path) const;

    static int showTypeOf(const QString &label);

    static constexpr int kTypeIds[] = {4, 1, 2, 3};
    static constexpr int kShowTypes[] = {ShowData::Anime, ShowData::Movie, ShowData::TvSeries, ShowData::Variety};

    QMap<QString, QString> m_headers = {
        {"User-Agent", kFirefoxUserAgent},
        {"Referer",    "https://www.dbku.tv/"},
    };
};
