#pragma once

#include "media/player/mpv.h"
#include "media/render/upscaler.h"
#include "media/render/videooutput.h"
#include <QByteArray>
#include <QFutureWatcher>
#include <QMutex>
#include <QQuickItem>
#include <QQuickWindow>
#include <QElapsedTimer>
#include <QHash>
#include <QTimer>
#include <QVariantList>
#include "providers/showdata.h"
#include "media/player/tracks.h"
#include "media/player/danmaku.h"
#include <algorithm>
#include <atomic>
#include <memory>
#include <optional>

class MpvPlayer : public QQuickItem, private UpscalerHost {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal             radius         READ radius         WRITE setRadius      NOTIFY radiusChanged)
    Q_PROPERTY(QVariantList      upscalers      READ upscalers                           NOTIFY upscalersChanged)
    Q_PROPERTY(QString           upscalerStatus READ upscalerStatus                      NOTIFY upscalerStatusChanged)
    Q_PROPERTY(State             state          READ state                               NOTIFY mpvStateChanged)
    Q_PROPERTY(qint64            duration       READ duration                            NOTIFY durationChanged)
    Q_PROPERTY(qint64            time           READ time                                NOTIFY timeChanged)
    Q_PROPERTY(int               nextIn         READ nextIn                              NOTIFY nextInChanged)
    Q_PROPERTY(bool              subVisible     READ subVisible     WRITE setSubVisible  NOTIFY subVisibleChanged)
    Q_PROPERTY(double            subDelay       READ subDelay       WRITE setSubDelay    NOTIFY subDelayChanged)
    Q_PROPERTY(double            audioDelay     READ audioDelay     WRITE setAudioDelay  NOTIFY audioDelayChanged)
    Q_PROPERTY(bool              skipOP         READ skipOP         WRITE setSkipOP      NOTIFY skipOPChanged)
    Q_PROPERTY(bool              skipED         READ skipED         WRITE setSkipED      NOTIFY skipEDChanged)
    Q_PROPERTY(qint64            primarySubId   READ primarySubId                        NOTIFY primarySubIdChanged)
    Q_PROPERTY(qint64            secondarySubId READ secondarySubId                      NOTIFY secondarySubIdChanged)
    Q_PROPERTY(bool              hasOP          READ hasOP                               NOTIFY hasOPChanged)
    Q_PROPERTY(bool              hasED          READ hasED                               NOTIFY hasEDChanged)
    Q_PROPERTY(qint64            skipOPStart    READ skipOPStart    WRITE setOPStart     NOTIFY skipOPStartChanged)
    Q_PROPERTY(qint64            skipOPLength   READ skipOPLength   WRITE setOPLength    NOTIFY skipOPLengthChanged)
    Q_PROPERTY(qint64            skipEDLength   READ skipEDLength   WRITE setEDLength    NOTIFY skipEDLengthChanged)
    Q_PROPERTY(qint64            aniOPStart     READ aniOPStart                          NOTIFY aniOPStartChanged)
    Q_PROPERTY(qint64            aniOPLength    READ aniOPLength                         NOTIFY aniOPLengthChanged)
    Q_PROPERTY(qint64            aniEDLength    READ aniEDLength                         NOTIFY aniEDLengthChanged)
    Q_PROPERTY(int               volume         READ volume         WRITE setVolume      NOTIFY volumeChanged)
    Q_PROPERTY(float             speed          READ speed          WRITE setSpeed       NOTIFY speedChanged)
    Q_PROPERTY(bool              muted          READ muted          WRITE setMuted       NOTIFY mutedChanged)
    Q_PROPERTY(bool              isLoading      READ isLoading                           NOTIFY isLoadingChanged)
    Q_PROPERTY(bool              buffering      READ buffering                           NOTIFY bufferingChanged)
    Q_PROPERTY(double            bufferedTime   READ bufferedTime                        NOTIFY bufferedTimeChanged)
    Q_PROPERTY(double            videoAspect    READ videoAspect                         NOTIFY videoSizeChanged)
    Q_PROPERTY(int               videoHeight    READ videoHeight                         NOTIFY videoSizeChanged)
    Q_PROPERTY(double            loopA          READ loopA                               NOTIFY abLoopChanged)
    Q_PROPERTY(double            loopB          READ loopB                               NOTIFY abLoopChanged)
    Q_PROPERTY(QVariantList      danmakuHeat    READ danmakuHeat                         NOTIFY danmakuHeatChanged)
    Q_PROPERTY(bool              hasDanmaku     READ hasDanmaku                          NOTIFY danmakuChanged)
    // this show's choice, else Show danmaku in Settings
    Q_PROPERTY(bool              danmakuShown   READ danmakuShown   WRITE setDanmakuShown    NOTIFY danmakuChanged)
    // the track drawing the comments, live or baked into a download; 0 when there is none
    Q_PROPERTY(qint64            danmakuSubId   READ danmakuSubId                        NOTIFY danmakuChanged)
    // whether the comments carry ratings the filter can use
    Q_PROPERTY(bool              danmakuRated   READ danmakuRated                        NOTIFY danmakuChanged)
    Q_PROPERTY(QVariantList      chapters       READ chapters                            NOTIFY chaptersChanged)
    Q_PROPERTY(TrackListModel*   subtitleList   READ subtitleList CONSTANT)
    Q_PROPERTY(TrackListModel*   videoList      READ videoList    CONSTANT)
    Q_PROPERTY(TrackListModel*   audioList      READ audioList    CONSTANT)
    Q_PROPERTY(DanmakuList*      danmakuList    READ danmakuList  CONSTANT)

public:
    enum State { Stopped, Playing, Paused };
    Q_ENUM(State)

    inline static MpvPlayer *instance() { return s_instance.load(std::memory_order_acquire); }
    MpvPlayer(QQuickItem *parent = nullptr);
    ~MpvPlayer() override;

    Mpv::Handle &handle() { return m_mpv; }
    qreal radius() const { return m_radius; }
    void setRadius(qreal radius);

    State state()       const { return m_state;      }
    qint64 duration()   const { return m_duration.load(std::memory_order_relaxed);   }
    qint64 time()       const { return m_time.load(std::memory_order_relaxed);       }
    Q_INVOKABLE double preciseTime() const { return m_time.load(std::memory_order_relaxed); }
    double videoAspect() const {
        const int h = m_videoHeight.load(std::memory_order_relaxed);
        return h > 0 ? double(m_videoWidth.load(std::memory_order_relaxed)) / h : 0;
    }
    int videoHeight() const { return m_videoHeight.load(std::memory_order_relaxed); }
    double preciseDuration() const { return m_duration.load(std::memory_order_relaxed); }
    int nextIn() const { return m_nextIn; }
    bool endSkipped() const { return m_endSkipped; }
    bool buffering() const { return m_buffering; }
    double bufferedTime() const { return m_bufferedTime; }
    bool muted()        const { return m_muted;      }
    bool subVisible()   const { return m_subVisible; }
    double subDelay()   const { return m_subDelay;   }
    double audioDelay() const { return m_audioDelay; }
    int volume()        const { return m_volume;     }
    float speed()       const { return m_speed;      }
    // with Shift's 2× hold, which the speed setting leaves out
    double playbackSpeed() const { return m_speed * (m_speedBoost ? 2.0 : 1.0); }
    bool skipOP()       const { return m_skipOP;     }
    bool skipED()       const { return m_skipED;     }
    qint64 skipOPStart()    const { return m_OPStart;    }
    qint64 skipOPLength()   const { return m_OPLength;   }
    qint64 skipEDLength()   const { return m_EDLength;   }
    bool hasOP()        const { return m_aniOPLength > 0; }
    bool hasED()        const { return m_aniEDLength > 0; }
    qint64 aniOPStart()  const { return m_aniOPStart;  }
    qint64 aniOPLength() const { return m_aniOPLength; }
    qint64 aniEDLength() const { return m_aniEDLength; }
    bool isLoading()    const { return m_isLoading;  }
    QVariantList danmakuHeat() const { return m_danmakuHeat; }
    bool hasDanmaku() const { return (!m_danmakuKey.isEmpty() && bool(m_danmakuSource)) || m_danmakuSubId != 0; }
    bool danmakuShown() const;
    void setDanmakuShown(bool shown);
    qint64 danmakuSubId() const { return m_danmakuSubId; }
    bool danmakuRated() const {
        return std::any_of(m_danmaku.cbegin(), m_danmaku.cend(), [](const DanmakuComment &c) { return c.rated; });
    }

    void open(Source &playItem);
    void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void togglePlayPause();
    void stop();
    void leaveEnding();
    // countSkips is off for a jump that only resumes, such as to where the site account left off
    Q_INVOKABLE void seek(double offset, bool absolute = true, bool keyframes = false, bool countSkips = true);
    Q_INVOKABLE void stepChapter(int delta);
    QVariantList chapters() const { return m_chapters; }
    Q_INVOKABLE void setSpeed(float speed);
    void setVolume(int volume);
    Q_INVOKABLE void stepVolume(int delta);
    void setSubVisible(bool subVisible);
    void setSubDelay(double seconds);
    void setAudioDelay(double seconds);
    Q_INVOKABLE void screenshot();
    Q_INVOKABLE void copyFrame();
    Q_INVOKABLE void cycleABLoop();
    double loopA() const { return m_loopA; }
    double loopB() const { return m_loopB; }
    Q_INVOKABLE void setMpvProperty(const QString &name, const QVariant &value);
    // actions the app's own keys call; "" turns the upscaler off
    Q_INVOKABLE void pickUpscaler(const QString &id);
    Q_INVOKABLE void deband(bool max);
    Q_INVOKABLE void frameStep(bool back);
    // level is 0-1 for a bar under the text, -1 for none
    Q_INVOKABLE void showText(const QString &text, const QString &icon = {}, double level = -1);

    Q_INVOKABLE void setVideoIndex(int index);
    Q_INVOKABLE void setAudioIndex(int index);
    qint64 primarySubId()   const { return m_primarySubId;   }
    qint64 secondarySubId() const { return m_secondarySubId; }
    Q_INVOKABLE void setPrimarySub(qint64 id);
    Q_INVOKABLE void setSecondarySub(qint64 id);
    // danmaku keeps its slot
    Q_INVOKABLE void clearSubs();

    qint64 externalSubId(const QString &path) const;
    Q_INVOKABLE QString subNameForId(qint64 id) const;

    Q_INVOKABLE void setSubIndex(int index, bool secondary = false);
    Q_INVOKABLE void setSubPos(int pos);
    // percent of the height the control bar covers, which subtitles rise above
    Q_INVOKABLE void setSubLift(int percent);
    Q_INVOKABLE void applySubtitleStyle();
    void applyTrackLanguages();
    void applyAssOverride();
    Q_INVOKABLE void setSpeedBoost(bool on);
    Q_INVOKABLE void applyPicture();
    static bool smoothMotionHelps(double fps, double refresh);
    QVariantList upscalers() const { return m_upscaler.upscalers(); }
    QString upscalerStatus() const { return m_upscaler.status(); }
    bool progressing() const;
    quint64 openGeneration() const { return m_openGeneration; }
    void setOPStart(qint64 start);
    void setOPLength(qint64 length);
    void setEDLength(qint64 length);
    void setAniOPStart(qint64 v)  { if (m_aniOPStart == v) return;  m_aniOPStart = v;  emit aniOPStartChanged(); }
    void setAniOPLength(qint64 v) { if (m_aniOPLength == v) return; m_aniOPLength = v; emit aniOPLengthChanged(); emit hasOPChanged(); }
    void setAniEDLength(qint64 v) { if (m_aniEDLength == v) return; m_aniEDLength = v; emit aniEDLengthChanged(); emit hasEDChanged(); }

    Q_INVOKABLE QUrl currentVideoUrl() const { return m_currentVideoUrl; }
    QUrl previewUrl() const { return m_previewUrl; }
    QMap<QString, QString> playbackHeaders() const { return m_playbackHeaders; }
    Q_INVOKABLE void sendKeyPress(const QString &key);

    void refreshDanmaku();

    void addVideo(const Track &video);
    bool addAudio(const Track &audio, bool select = false, bool lazy = false);
    bool addSubtitle(const Track &subtitle);
    void useExternalSubtitle(const QString &path, const QString &title,
                                         const QString &lang, bool secondary = false);
    void setHeaders(const QMap<QString, QString> &headers);
    void setShowKey(const QString &key);
    void setEpisodeKey(const QString &key) {
        if (key != m_episodeKey) m_earlyEndAt = -1;
        m_episodeKey = key;
    }
    void setSkipOP(bool skip);
    void setSkipED(bool skip);
    void setMuted(bool muted);

signals:
    void durationChanged();
    void timeChanged();
    void volumeChanged();
    void speedChanged();
    void playNext();
    void nextInChanged();
    // the part of an opening or ending jumped over, for Stats
    void skipped(double seconds);
    void streamFailed(const QString &reason, double at, quint64 generation);
    void fileLoaded();
    void videoSizeChanged();
    void abLoopChanged();
    void bufferingChanged();
    void bufferedTimeChanged();
    void skipOPChanged();
    void skipEDChanged();
    void primarySubIdChanged();
    void secondarySubIdChanged();
    void externalSubsChanged();
    void hasOPChanged();
    void hasEDChanged();
    void skipOPStartChanged();
    void skipOPLengthChanged();
    void skipEDLengthChanged();
    void aniOPStartChanged();
    void aniOPLengthChanged();
    void aniEDLengthChanged();
    void mpvStateChanged();
    void subVisibleChanged();
    void subDelayChanged();
    void audioDelayChanged();
    void isLoadingChanged();
    void mutedChanged();
    void danmakuHeatChanged();
    void danmakuChanged();
    void chaptersChanged();
    void radiusChanged();
    void upscalersChanged();
    void upscalerStatusChanged();
    void osdMessage(const QString &text, const QString &icon, double level);

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    Mpv::Handle m_mpv;
    Upscaler m_upscaler{static_cast<UpscalerHost &>(*this)};
    inline static std::atomic<MpvPlayer *> s_instance{nullptr};
    State m_state = Stopped;

    VideoComposition m_composition{*this, m_mpv, [this] {
        return QSize(m_videoWidth.load(std::memory_order_relaxed), m_videoHeight.load(std::memory_order_relaxed));
    }};

    QStringList m_logRetries;
    QString m_filterFault;
    bool m_filterFaultShown = false;
    bool m_videoSizeLogged = false;
    // how far each part has counted as skipped, since auto-skip seeks again until its seek lands
    double m_openingCounted = -1, m_endingCounted = -1;
    void countSkip(double from, double to);
    QVariantMap m_pictureBaseline;
    // the strengths a full-strength deband replaced (mpv.conf's or a profile's), put back by upscaler Off
    QVariantMap m_debandBeforeMax;
    QString m_syncBaseline, m_tscaleBaseline;
    bool m_interpolationBaseline = false;
    bool m_smoothing = false;
    void applySmoothMotion();
    bool m_loggedSettings = false;
    qreal m_radius = 0;

    bool command(const QList<QByteArray> &args) override;
    void commandAsync(const QList<QByteArray> &args) override;
    void setPropertyAsync(const char *name, const QByteArray &value) override;
    std::optional<int64_t> intProperty(const char *name) const override;
    std::optional<double> doubleProperty(const char *name) const override;
    QSize displaySize() const override { return m_composition.size(); }
    QByteArray stringProperty(const char *name) const override { return QByteArray::fromStdString(m_mpv.get_string(name)); }
    QSize screenSize() const override;
    bool paused() const override { return m_state == Paused; }
    bool steady() const override;
    bool anyFileLoaded() const override { return m_anyFileLoaded; }
    void upscalerNote(const QString &text) override { showText(text, QStringLiteral("sparkles")); }
    void showVolume();

    void setLoading(bool loading) {
        if (m_isLoading == loading) return;
        m_isLoading = loading;
        emit isLoadingChanged();
    }

    std::atomic<double> m_time{0};
    std::atomic<double> m_duration{0};
    bool m_fileLoaded = false;
    bool m_anyFileLoaded = false;
    bool m_openPending = false;
    // a reload of a paused episode, until its file loads, so a second reload keeps the pause too
    bool m_reloadPaused = false;
    bool m_speedBoost = false;
    bool m_buffering = false;
    double m_bufferedTime = 0;
    QMap<QString, QString> m_playbackHeaders;

    std::atomic<int> m_videoWidth{0};
    std::atomic<int> m_videoHeight{0};
    QList<Track> m_audiosToBeAdded;
    QList<Track> m_subtitlesToBeAdded;
    QSet<int64_t> m_bakedSubIds;
    QList<Video> m_videosToBeAdded;
    QList<Video> m_lockedVideos;
    QSet<QUrl> m_lazyTracks;
    void   applyAudioNormalization();
    bool   applyVolume(int volume);
    void   onCommandReply(const mpv_event *event);
    double m_loopA = -1;
    double m_loopB = -1;
    QUrl m_currentVideoUrl;
    QUrl m_mainVideoUrl;
    QUrl m_previewUrl;

    QList<DanmakuComment> m_danmaku;
    // as the site sent them, for when the app starts or stops showing Simplified forms
    QList<DanmakuComment> m_danmakuRaw;
    bool m_danmakuSimplified = false;
    DanmakuList m_danmakuList;
    QVariantList m_danmakuHeat;
    QVariantList m_chapters;
    void rebuildDanmakuHeat();
    QString m_danmakuKey;
    std::function<QFuture<QList<DanmakuComment>>()> m_danmakuSource;
    QString m_danmakuFetchKey;
    QTimer  m_danmakuRefresh;
    QFutureWatcher<QList<DanmakuComment>> m_danmakuFetch;
    void startDanmakuFetch();
    void writeDanmaku();

    TrackListModel m_subtitleListModel;
    TrackListModel m_audioListModel;
    TrackListModel m_videoListModel;

    double m_subDelay = 0.0;
    double m_audioDelay = 0.0;
    bool m_subVisible = false;
    float m_speed     = 1.0;
    int m_volume      = 100;
    int m_lastVolume  = 0;
    bool m_isLoading  = false;
    bool m_muted      = false;
    bool m_playNextEmitted = false;
    bool m_endSkipped = false;
    bool m_eofEmitted = false;
    int64_t m_opSkipTarget = -1;
    qint64 m_opSkipAtMs = 0;
    bool endOfFileIsNew();
    int m_nextIn = -1;
    bool m_skipOP     = false;
    bool m_skipED     = false;
    bool m_streamFailed = false;
    bool m_danmakuPlaced = false;
    // the first slot's sub-visibility last sent this file, -1 before any
    int m_subDrawnSent = -1;
    // this episode's fetch failed; Reload or turning danmaku on tries again
    bool m_danmakuFailed = false;
    // -1 follows Show danmaku in Settings
    int  m_danmakuChoice = -1;
    qint64 m_danmakuSubId = 0;
    // the share of the picture the last layout used
    int  m_danmakuArea = 0;
    // a style change while danmaku was off, laid out when it shows again
    bool m_danmakuStale = false;
    double m_earlyEndAt = -1;
    qint64 m_streamFailedAtMs = 0;
    qint64 m_progressAtMs = 0;
    quint64 m_openGeneration = 0;
    QTimer m_stallTimer;
    double m_stallMark = 0;
    void reportStreamFailure(const QString &reason);
    bool endedEarly();
    void noteSkippedSegment(const QString &segment);
    qint64 m_OPStart  = 0;
    qint64 m_OPLength = 120;
    qint64 m_EDLength = 60;
    qint64 m_aniOPStart  = 0;
    qint64 m_aniOPLength = 0;
    qint64 m_aniEDLength = 0;

    QString m_showKey;
    QString m_alangBaseline, m_slangBaseline;
    QUrl wantedSubtitle(const QList<Track> &subtitles) const;
    QString audioLanguage() const;
    QUrl m_batchSubtitle;
    bool m_addingBatch = false;
    bool    m_subRestored        = false;
    bool    m_videoPrefApplied   = false;
    bool    m_audioPrefApplied   = false;
    bool    m_delaysRestored     = false;
    bool    m_applyingTrackPrefs = false;
    void saveTrackPrefs();
    void restoreTrackPrefs();

    TrackListModel *subtitleList() { return &m_subtitleListModel; }
    TrackListModel *audioList()    { return &m_audioListModel;    }
    TrackListModel *videoList()    { return &m_videoListModel;    }
    DanmakuList *danmakuList()     { return &m_danmakuList;       }

    Q_INVOKABLE void onMpvEvent();
    void onPlaybackTime(double time);
    void applyAutoSkip(double time);
    void onStartFile();
    void onFileLoaded();
    void onEndFile(const mpv_event *event);
    void onIdle();
    void onVideoReconfig();
    void onLogMessage(const mpv_event *event);
    void onPropertyChange(const mpv_event *event);
    void parseTrackList(const Mpv::Node &trackList);
    int  danmakuTrackIndex() const;
    int  bakedDanmakuIndex() const;
    int  activeDanmakuIndex() const;
    void useBakedDanmaku();
    void adoptDanmaku(QList<DanmakuComment> comments);
    void danmakuFailed();
    bool noLiveComments() const;
    void applyDanmakuShown();
    void placeDanmaku(qint64 id);
    void syncDanmakuSubId();
    void setDanmakuSubId(qint64 id);
    // mpv's own pick for the first slot, from its observer or read as a file loads
    void notePrimarySub(qint64 id);
    bool danmakuInPrimary() const { return m_danmakuSubId != 0 && m_primarySubId == m_danmakuSubId; }
    bool hasRealSub() const { return (m_primarySubId != 0 && m_primarySubId != m_danmakuSubId) || m_secondarySubId != 0; }
    bool realSubtitleShown() const;
    int  danmakuAreaNow() const;
    QString danmakuStatus() const;
    void applySubVisibility();
    void applySubDelay();
    void restoreVideoPick();
    void applySubLayout();
    void setSubSlot(bool primary, qint64 id);
    qint64 m_primarySubId = 0;
    qint64 m_secondarySubId = 0;
    QHash<QString, qint64> m_externalSubIds;
    QString m_pendingSubPath;
    bool    m_pendingSubSecondary = false;
    QString m_episodeKey;
    QString m_openedKey;
    // a clarity picked by hand lasts for its episode, reloads included, never for the show
    struct VideoPick { QString episode; int height = -1; int within = 0; } m_videoPick;
    QString pathForSubId(qint64 id) const;
    void    rememberEpisodeSub(const QString &path) const;
    int    m_subPos = 100;
    int    m_subLift = 0;
    int    m_secondarySubLines = 0;
    double m_subScale = 1.0;
    QFutureWatcher<QString> m_danmakuWriter;
    QString m_danmakuWriterKey;
    bool    m_danmakuRewrite = false;
    void attachDanmakuTrack();
    void ensureDanmaku();
};
