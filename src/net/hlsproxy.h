#pragma once
#include <QTcpServer>
#include <QThreadPool>
#include <QByteArray>
#include <QDeadlineTimer>
#include <QHash>
#include <QMutex>
#include <QString>
#include "app/async.h"
#include <atomic>
#include <memory>

class HlsProxy : public QTcpServer {
    Q_OBJECT
public:
    explicit HlsProxy(QObject *parent = nullptr);
    ~HlsProxy() override;
    static HlsProxy *instance() { return s_instance; }

    QString playlistUrl(const QString &m3u8Url, const QString &referer, const QString &origin = {});
    // the same address by a lane of its own, so the player never queues behind it
    QString forDownload(const QString &url, int piecesPerSecond = 0);
    QString forCheck(const QString &url) const { return byLane(url, m_checks.get()); }
    // while held, the downloads' lane fetches nothing new
    void holdDownloads(bool held) { if (m_downloads) m_downloads->m_held = held; }
    // the site's host, also behind a relayed address
    static QString hostOf(const QString &url);

protected:
    void incomingConnection(qintptr handle) override;

private:
    HlsProxy(const QByteArray &secret, bool forChecks);
    void start(int workers);
    QString byLane(const QString &url, const HlsProxy *lane) const;
    QDeadlineTimer takeTurn(int gapMs);

    std::atomic<quint16> m_port{0};
    QByteArray  m_secret;
    CancelToken m_cancel;
    QThreadPool m_pool;
    std::unique_ptr<HlsProxy> m_downloads, m_checks;
    std::atomic<bool> m_held{false};
    // a piece came whole since the last playlist, so a stream plays that is worth waiting for
    std::atomic<bool> m_flows{false};
    const bool m_forChecks = false;
    QMutex m_paceMutex;
    QDeadlineTimer m_nextTurn;
    static HlsProxy *s_instance;
};
