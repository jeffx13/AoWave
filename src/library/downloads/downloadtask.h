#pragma once

#include <QDir>
#include <QObject>
#include <QProcess>
#include <QSharedPointer>
#include <atomic>
#include <functional>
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
    DownloadTask(const QString &videoName, const QString &folder, const QString &link, const QString &displayName);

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
    QString audioLang;
    QMap<QString, QString> headers;
    int connections = 0;
    int piecesPerSecond = 0;
    int together = 1;
    QString displayName;
    QString maxSpeed;
    int maxHeight = 0;
    bool uncapped = false;
    std::optional<DanmakuOptions> danmaku;
    // in the form of Choices::episodeSubtitles
    QString addedSubtitles;
    QList<SubtitleFile> subtitleFiles;

    QString basePath() const { return QDir::cleanPath(folder + "/" + videoName); }
    QString path() const     { return basePath() + (useMkv() ? ".mkv" : ".mp4"); }
    // whole once it is there, as a mux under way has a name of its own
    QString partPath() const { return basePath() + (useMkv() ? ".part.mkv" : ".part.mp4"); }
    QString muxPath() const { return basePath() + (useMkv() ? ".mux.part.mkv" : ".mux.part.mp4"); }
    void removeHalves() const;
    QString tmpDir() const   { return basePath() + QStringLiteral(".tmp"); }
    // the tool renames around leftovers (E01.copy.mp4), so it writes into a folder of its own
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
        bool    moved = false;
        QString newLink;
        QString still;
    };
    Origin origin;

    static QSharedPointer<DownloadTask> restore(const QString &savedName, const QString &savedFolder,
                                                const QString &savedLink, const QString &savedLabel,
                                                const Origin &savedOrigin, bool keptPart = false);

    QStringList toolArguments() const;
    int piecesAtOnce() const;
    struct ToolReport { bool failed = false; QString reason, detail; };
    static ToolReport readToolOutput(const QByteArray &output, const QString &host);
    struct Progress {
        int percent = -1;
        QString speed, done, total;
    };
    static Progress parseProgress(const QByteArray &output, int atOnce = 0);
    static constexpr int kAutoRetries = 3;
    int autoRetries = 0;
    // in percent, a run that gets past it has its retries again
    int furthest = 0;
    bool retryPending = false;
    // cancelled but undoable, so paused and left out of every list and count
    std::atomic<bool> leaving{false};
    QString textBeforePause;
    bool useMkv() const { return m_useMkv.load(std::memory_order_acquire); }
    QString extractLink();
    QString extractLinkInner();
    QString extractError;
    bool canResolve() const { return m_provider && m_episode; }
    bool makePlaylists();
    void prepareParts();
    void refreshLink();
    void prepareSubtitles();
    void restoreSubtitles();
    void discardSubtitles();
    struct Unplaced {
        QString why;
        qint64 missing = 0;
        bool held = false;
        bool whole() const { return !why.isEmpty() || missing > 0 || held; }
    };
    // false with *unplaced empty when there is no video
    bool place(Unplaced *unplaced);
    static qint64 shortOfRoom(const QString &folder, qint64 needed);
    static inline std::function<qint64(const QString &)> freeSpaceOf;
    // 0 where the sizes are not known
    qint64 roomNeeded() const;

    std::atomic<bool> keepPart{false};
    std::atomic<bool> placed{false};

    int progressValue() const { return m_progressValue; }
    QString progressText() const { return m_progressText; }
    QString detail() const { return m_detail; }
    // read on the GUI thread
    QString sourceText() const { return m_sourceText; }
    void setDetail(const QString &text);
    QString stats() const { return m_stats; }
    double rate() const { return m_rate; }
    double bytesPerSecond() const;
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
    // the final mux still finishes, or the next start would fetch the whole episode again
    void cancelForQuit() { m_quitting = true; m_cancel.cancel(); }
    bool isPaused() const { return m_isPaused.load(); }
    void setPaused(bool p) { m_isPaused = p; }

    static bool checkDependencies();
    static QString toolPath();
    static QString ffmpegPath();
    static inline QString toolDir;

private:
    void rebuildStats();
    void fetchSubtitles(Client &client, const QList<Track> &tracks);
    QString subtitlesMissed() const;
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
    QStringList m_missingSubtitles;
    int m_height = 0;
    bool m_partsStale = false;
    static inline const QString kPlaylist = QStringLiteral("file.m3u8");
    QMap<QString, QByteArray> m_playlists;
    qint64 m_bytes = 0;
    std::function<QUrl()> m_refreshPrimaryVideoUrl;
};
