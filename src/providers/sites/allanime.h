#pragma once
#include "providers/provider.h"
#include <QJsonArray>
#include <QJsonObject>
#include <QTime>
#include "providers/showdata.h"

class AllAnime : public Provider
{
public:
    explicit AllAnime(QObject *parent = nullptr);
    QString name() const override { return "AllAnime"; }
    QString mark() const override { return "allanime"; }
    QString hostUrl() const override { return "https://allmanga.to/"; }
    QString showUrl(const QString &link) const override { return hostUrl() + "bangumi/" + link; }
    QString spokenLanguage() const override { return QStringLiteral("ja"); }
    QStringList availableTypes() const override { return {tr("Anime")}; }

    QList<ShowData>    search       (Client *client, const QString &query, int page) override;
    QList<ShowData>    browse       (Client *client, const BrowseRequest &request, int page) override;
    QVariantList       sorts        (int typeIndex) const override;
    QVariantList       filterGroups (Client *client, int typeIndex) override;
    bool               filtersSearch(int ) const override { return true; }
    QList<VideoServer> loadServers  (Client *client, const PlaylistItem *episode) const override;
    Source           extractSource(Client *client, VideoServer server) override;
    QString          preferredServer() const override;
    QString          detailCover  (const QString &cover) const override;

    QList<ShowData> parseJsonArray(const QJsonArray &shows);
    bool reads(const QString &host, const QString &link) const;
    QString decryptSource(const QString &input) const;

    static QJsonObject bakedSigning();
    static QString     bootSignature(const QJsonObject &config, qint64 epoch);

private:
    int loadShow(Client *client, ShowData &show, LoadParts parts) const override;
    static QString refusalText(const QString &refusal, const QString &generic);

    static constexpr const char *kApiBase = "https://api.allanime.day/api";
    static constexpr const char *kEndPoint = "https://allanime.day";

    const QMap<QString, QString> m_headers = {
                                              {"Origin",     "https://youtu-chan.com"},
                                              {"Referer",    "https://youtu-chan.com/"},
                                              {"User-Agent", kFirefoxUserAgent},
                                              };

    static QString apiUrl(const QString &variables, const QString &hash) {
        return QString("%1?variables=%2&extensions={%22persistedQuery%22:{%22version%22:1,%22sha256Hash%22:%22%3%22}}")
        .arg(kApiBase, variables, hash);
    }

    QString coverImage(const QJsonObject &json) const;
    QString convertJsonSubToSrt(const QJsonObject &json, const QString &sourceUrl) const;

    static QString msToSrtTime(double seconds) {
        int total = static_cast<int>(seconds);
        int millis = static_cast<int>((seconds - total) * 1000);
        return QTime(total / 3600, (total % 3600) / 60, total % 60, millis)
            .toString("hh:mm:ss,zzz");
    }
};