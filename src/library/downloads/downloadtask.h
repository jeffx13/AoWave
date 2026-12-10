#pragma once

#include <QDir>
#include <QObject>
#include <QProcess>
#include <QSharedPointer>
#include <atomic>
#include <optional>

#include "media/player/danmaku.h"
#include "app/async.h"
#include "providers/showdata.h"
#include <qqmlintegration.h>

class PlaylistItem;
class Provider;
class Client;

class DownloadTask : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Owned by DownloadQueue; QML uses it for Status.")
public:
    DownloadTask(const QString &videoName, const QString &folder, const QString &link,
                 const QString &displayName, const QMap<QString, QString> &headers = {});

    DownloadTask(QSharedPointer<PlaylistItem> episode, Provider *provider, const QString &workDir);

    ~DownloadTask() override = default;

    enum Status { Queued, Running, Paused, Failed };
    Q_ENUM(Status)

    struct SubtitleFile {
        QString path;
        QString lang;
        QString name;
        bool    owned;
        bool    danmaku = false;
    };
    QString danmakuXml;

    QString videoName;
    QString folder;
    QString link;
    QString audioLink;
    QString videoTitle;
    QString audioTitle;
    QMap<QString, QString> headers;
    QString displayName;
    QString maxSpeed;
    int maxHeight = 0;
    // the cap left no video, so the next run takes a taller one, as the player would
    bool uncapped = false;
    std::optional<DanmakuOptions> danmaku;
    QList<SubtitleFile> subtitleFiles;

    QString basePath() const { return QDir::cleanPath(folder + "/" + videoName); }
    QString path() const     { return basePath() + (useMkv() ? ".mkv" : ".mp4"); }
    QString partPath() const { return basePath() + (useMkv() ? ".part.mkv" : ".part.mp4"); }
    QString tmpDir() const   { return basePath() + QStringLiteral(".tmp"); }
    // the tool renames beside leftovers (E01.copy.mp4): write alone
    QString outDir() const   { return basePath() + QStringLiteral(".out"); }
    QString sourceFile() const { return tmpDir() + QStringLiteral("/source"); }
    struct ToolFiles { QString video; QStringList tracks, subtitles; };
    ToolFiles toolFiles() const;

    struct Origin {
        QString provider;
        QString episodeLink;
        QString showName;
        float   episodeNumber = -1;
        int     episodeSeason = 0;
        QString showLink;
        QString cover;
        int     episodeIndex = -1;
        bool    extra = false;
    };
    Origin origin;

    static QSharedPointer<DownloadTask> restore(const QString &savedName, const QString &savedFolder,
                                                const QString &savedLink, const QString &savedLabel,
                                                const Origin &savedOrigin, bool keptPart = false);

    QStringList toolArguments() const;
    struct ToolReport { bool failed = false; QString reason, detail; };
    static ToolReport readToolOutput(const QByteArray &output, const QString &host);
    // what one read of the tool's or ffmpeg's output says; unset fields were not in it
    struct Progress {
        int percent = -1;
        QString speed, done, total;
        QString line;
        double ffTotal = -1;
    };
    // ffTotal is the length ffmpeg already named, kept until a chunk names one
    static Progress parseProgress(const QByteArray &chunk, bool ffmpeg, double ffTotal);
    static constexpr int kAutoRetries = 3;
    int autoRetries = 0;
    bool retryPending = false;
    QString textBeforePause;
    bool usesFfmpeg() const { return !audioLink.isEmpty(); }
    bool useMkv() const { return m_useMkv.load(std::memory_order_acquire); }
    QString program() const { return usesFfmpeg() ? ffmpegPath() : toolPath(); }
    QStringList ffmpegArguments() const;
    QString extractLink();
    QString extractLinkInner();
    QString extractError;
    bool canResolve() const { return m_provider && m_episode; }
    // the tool's folder, emptied when the source changed
    void prepareParts();
    void refreshLink();
    void prepareSubtitles();
    void restoreSubtitles();
    void discardSubtitles();
    // false with *kept set when the video is whole but could not be placed, and stays for a retry to place
    bool place(QString *kept);

    std::atomic<bool> keepPart{false};
    std::atomic<bool> placed{false};

    int progressValue() const { return m_progressValue; }
    QString progressText() const { return m_progressText; }
    QString detail() const { return m_detail; }
    // "1080p · <server>" once a source is picked; read on the GUI thread
    QString sourceText() const { return m_sourceText; }
    void setDetail(const QString &text);
    QString stats() const { return m_stats; }
    double rate() const { return m_rate; }
    static QString formatEta(int seconds);
    static QString tallerThan(int height);
    void setProgressValue(int value);
    void setProgressText(const QString &text);
    void setSpeed(const QString &speed);
    void resetStats();

    int  status() const { return m_status.load(); }
    void setStatus(int s) { m_status.store(s); }

    bool isCancelled() const { return m_cancel.isCancelled(); }
    void cancel() { m_cancel.cancel(); }
    // the final mux still finishes: the next start would fetch the whole episode again
    void cancelForQuit() { m_quitting = true; m_cancel.cancel(); }
    bool isPaused() const { return m_isPaused.load(); }
    void setPaused(bool p) { m_isPaused = p; }

    static bool checkDependencies();
    static QString toolPath();
    static QString ffmpegPath();
    // tests keep stand-ins here, away from the real tools beside the program
    static inline QString toolDir;

private:
    void rebuildStats();
    void fetchSubtitles(Client &client, const QList<Track> &tracks);
    void fetchDanmaku(const Source &source);

    CancelToken       m_cancel;
    std::atomic<bool> m_isPaused{false};
    std::atomic<bool> m_quitting{false};
    std::atomic<bool> m_useMkv{false};
    std::atomic<int>  m_status{Queued};
    int m_progressValue = 0;
    QString m_progressText = tr("Waiting to start…");
    QString m_detail;
    QString m_sourceText;

    QString m_stats;
    QString m_speed;
    QString m_etaText;
    double  m_rate = 0;
    qint64  m_startTimeMs = 0;
    int     m_startProgress = 0;

    QSharedPointer<PlaylistItem> m_episode;
    Provider *m_provider = nullptr;
    QString m_server;
    int m_height = 0;
    bool m_partsStale = false;
    std::function<QUrl()> m_refreshPrimaryVideoUrl;
};
