#pragma once

#include "media/player/mpv.h"
#include "media/render/upscaler.h"
#include "media/render/videooutput.h"
#include <QByteArray>
#include <QFutureWatcher>
#include <QQuickItem>
#include <QQuickWindow>
#include <QHash>
#include <QQueue>
#include <QTimer>
#include <QVariantList>
#include "providers/showdata.h"
#include "media/player/subtitlelayer.h"
#include "media/player/tracks.h"
#include "media/player/danmaku.h"
#include "media/player/danmakufind.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <memory>
#include <optional>

class MpvPlayer : public QQuickItem, private UpscalerHost {
    Q_OBJECT
    QML_ELEMENT
    // the picture is hidden, so sound plays on while the graphics card idles
    Q_PROPERTY(bool              resting        READ resting        WRITE setResting     NOTIFY restingChanged)
    Q_PROPERTY(QVariantList      upscalers      READ upscalers                           NOTIFY upscalersChanged)
    Q_PROPERTY(QString           upscalerState  READ upscalerState                       NOTIFY upscalerStatusChanged)
    Q_PROPERTY(bool              upscalerWorks  READ upscalerWorks                       NOTIFY upscalerStatusChanged)
    // true while a button or key is held, showing the picture unprocessed
    Q_PROPERTY(bool              comparing      READ comparing      WRITE setComparing   NOTIFY comparingChanged)
    // kept per show; barsFound is cut, none, or empty while the bars are looked for
    Q_PROPERTY(QVariantMap       frame          READ frame                               NOTIFY frameChanged)
    Q_PROPERTY(State             state          READ state                               NOTIFY mpvStateChanged)
    Q_PROPERTY(qint64            duration       READ duration                            NOTIFY durationChanged)
    Q_PROPERTY(qint64            time           READ time                                NOTIFY timeChanged)
    Q_PROPERTY(int               nextIn         READ nextIn                              NOTIFY nextInChanged)
    Q_PROPERTY(bool              openingPassed  READ openingPassed                       NOTIFY openingPassedChanged)
    Q_PROPERTY(double            audioDelay     READ audioDelay     WRITE setAudioDelay  NOTIFY audioDelayChanged)
    Q_PROPERTY(bool              skipOP         READ skipOP         WRITE setSkipOP      NOTIFY skipOPChanged)
    Q_PROPERTY(bool              skipED         READ skipED         WRITE setSkipED      NOTIFY skipEDChanged)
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
    // the DanmakuSites that counted the comments' likes
    Q_PROPERTY(QList<int>        danmakuLiked   READ danmakuLiked                        NOTIFY danmakuChanged)
    // comments of all that is on, those the track draws, and both by site as {site, total, shown}
    Q_PROPERTY(int               danmakuTotal   READ danmakuTotal                        NOTIFY danmakuCounted)
    Q_PROPERTY(int               danmakuDrawn   READ danmakuDrawn                        NOTIFY danmakuCounted)
    Q_PROPERTY(QVariantList      danmakuCounts  READ danmakuCounts                       NOTIFY danmakuCounted)
    Q_PROPERTY(QVariantList      chapters       READ chapters                            NOTIFY chaptersChanged)
    Q_PROPERTY(Subtitles*        subtitles      READ subtitles    CONSTANT)
    Q_PROPERTY(TrackListModel*   videoList      READ videoList    CONSTANT)
    Q_PROPERTY(TrackListModel*   audioList      READ audioList    CONSTANT)
    Q_PROPERTY(DanmakuList*      danmakuList    READ danmakuList  CONSTANT)
    Q_PROPERTY(DanmakuFinder*    danmakuFinder  READ danmakuFinder CONSTANT)

public:
    enum State { Stopped, Playing, Paused };
    Q_ENUM(State)

    inline static MpvPlayer *instance() { return s_instance.load(std::memory_order_acquire); }
    MpvPlayer(QQuickItem *parent = nullptr);
    ~MpvPlayer() override;
    void finish();

    Mpv::Handle &handle() { return m_mpv; }
    bool resting() const override { return m_resting || m_comparing; }
    void setResting(bool resting);
    bool comparing() const { return m_comparing; }
    void setComparing(bool on);
    QVariantMap frame() const;
    Q_INVOKABLE void setFrame(const QVariantMap &changes);
    // the picture inside its black bars; nothing where a dark scene hides their edge
    static std::optional<QRect> insideBars(const QImage &shot);
    // what looks at how far the sound is ahead of its picture ask for, in real seconds and four a second
    class Drift {
    public:
        enum Cure { None, Sound, Picture };
        // sound queued at the old speed plays on first, and those looks say nothing
        void restart(int unheard = 0) { m_looks.clear(); m_unheard = unheard; }
        Cure look(double lag, double speed);
        const QList<double> &looks() const { return m_looks; }
        static bool apart(double by, double speed, double early = 0.045, double late = 0.1);
        static double middle(QList<double> of);
    private:
        QList<double> m_looks;
        int m_unheard = 0;
    };

    State state()       const { return m_state;      }
    qint64 duration()   const { return m_duration.load(std::memory_order_relaxed);   }
    qint64 time()       const { return m_time.load(std::memory_order_relaxed);       }
    Q_INVOKABLE double preciseTime() const { return m_time.load(std::memory_order_relaxed); }
    double videoAspect() const {
        const int h = m_videoHeight.load(std::memory_order_relaxed);
        return h > 0 ? double(m_videoWidth.load(std::memory_order_relaxed)) / h : 0;
    }
    // the picture's own height, before any upscaler
    int videoHeight() const { return m_decodedHeight; }
    double preciseDuration() const { return m_duration.load(std::memory_order_relaxed); }
    int nextIn() const { return m_nextIn; }
    // the opening was skipped by itself, so going back into it plays it
    bool openingPassed() const { return m_opSkipPassed >= 0; }
    bool endSkipped() const { return m_endSkipped; }
    // whether a stream is short of video, so that downloads leave it the connection
    struct Shortage {
        bool update(qint64 nowMs, bool opening, double ahead, double bufferedTo, double duration);
    private:
        qint64 m_sinceMs = 0;  // 0 while there is enough
        qint64 m_movedAtMs = 0;
        qint64 m_askedAtMs = 0;
        double m_mark = -1;
        double m_floor = 20;
    };
    // asked once a second; opening means the video is still being looked for
    bool shortOfVideo(bool opening);
    bool buffering() const { return m_buffering; }
    double bufferedTime() const { return m_bufferedTime; }
    bool muted()        const { return m_muted;      }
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
    // turned off, a show that may find comments still keeps the button that turns them on
    bool hasDanmaku() const {
        return m_ownDanmakuSource || !m_danmaku.isEmpty() || m_danmakuSubId != 0 || (!danmakuShown() && m_danmakuFinder.fetches());
    }
    bool danmakuShown() const;
    void setDanmakuShown(bool shown);
    Subtitles *subtitles() { return &m_subtitles; }
    DanmakuFinder *danmakuFinder() { return &m_danmakuFinder; }
    // the track drawing the comments, live or baked into a download; 0 when there is none
    qint64 danmakuSubId() const { return m_danmakuSubId; }
    QList<int> danmakuLiked() const { return m_danmakuLiked; }
    int danmakuTotal() const { return int(m_danmaku.size()); }
    int danmakuDrawn() const;
    QVariantList danmakuCounts() const;

    void open(Source &playItem, bool paused = false);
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
    Q_INVOKABLE void stepVolume(int steps);
    void setAudioDelay(double seconds);
    Q_INVOKABLE void screenshot();
    // an episode is on its way, so mpv makes its video output while the site still answers
    void expect(bool coming);
    static inline int outputRestMs = 30000;
    // what a stream leaves free on the disk, and how often that is looked at
    static inline qint64 leastRoom = 4LL << 30;
    static inline int roomLookMs = 10000;
    // takes the current frame for frameTaken; now means wait for it
    void takeFrame(const QString &tag, bool now = false);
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
    // percent of the height the control bar covers, which subtitles rise above
    Q_INVOKABLE void setSubLift(int percent);
    // the track in each of mpv's two places for subtitles, 0 for none
    qint64 subtitleTrack(int place) const { return m_places[place] ? m_places[place]->track : 0; }
    void applyTrackLanguages();
    Q_INVOKABLE void setSpeedBoost(bool on);
    Q_INVOKABLE void applyPicture();
    static bool smoothMotionHelps(double fps, double refresh);
    QVariantList upscalers() const { return m_upscaler.upscalers(); }
    QString upscalerStatus() const { return m_upscaler.status(); }
    QString upscalerState() const { return m_upscaler.state().text; }
    bool upscalerWorks() const { return m_upscaler.state().working; }
    bool progressing() const;
    quint64 openGeneration() const { return m_openGeneration; }
    void setOPStart(qint64 start);
    void setOPLength(qint64 length);
    void setEDLength(qint64 length);
    void setAniOPStart(qint64 v)  { if (m_aniOPStart == v) return;  m_aniOPStart = v;  emit aniOPStartChanged(); }
    void setAniOPLength(qint64 v) { if (m_aniOPLength == v) return; m_aniOPLength = v; emit aniOPLengthChanged(); emit hasOPChanged(); }
    void setAniEDLength(qint64 v) { if (m_aniEDLength == v) return; m_aniEDLength = v; emit aniEDLengthChanged(); emit hasEDChanged(); }

    Q_INVOKABLE QUrl currentVideoUrl() const { return m_currentVideoUrl; }
    // preview URLs go from the smallest clarity up, the next as each gives nothing
    QUrl previewUrl() const { return m_previewUrls.value(0); }
    bool nextPreviewUrl();
    // ffmpeg logs only to the first player, even about the preview's stream
    void setPreviewOpens(bool opens) { m_previewOpens = opens; }
    QMap<QString, QString> playbackHeaders() const { return m_playbackHeaders; }
    Q_INVOKABLE void sendKeyPress(const QString &key);

    void refreshDanmaku();

    void addVideo(const Track &video);
    bool addAudio(const Track &audio, bool select = false, bool lazy = false);
    void setHeaders(const QMap<QString, QString> &headers);
    void setShowKey(const QString &key);
    void setEpisodeKey(const QString &key);
    const QString &episodeKey() const { return m_episodeKey; }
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
    void openingPassedChanged();
    // the part of an opening or ending jumped over, for Stats
    void skipped(double seconds);
    void streamFailed(const QString &reason, double at, quint64 generation);
    void fileLoaded();
    // the stream the preview opens lacks a piece
    void previewSkipped();
    void frameTaken(const QString &tag, const QImage &picture);
    void photoTaken(const QString &file);
    void videoSizeChanged();
    void abLoopChanged();
    void bufferingChanged();
    void bufferedTimeChanged();
    void skipOPChanged();
    void skipEDChanged();
    void hasOPChanged();
    void hasEDChanged();
    void skipOPStartChanged();
    void skipOPLengthChanged();
    void skipEDLengthChanged();
    void aniOPStartChanged();
    void aniOPLengthChanged();
    void aniEDLengthChanged();
    void mpvStateChanged();
    void audioDelayChanged();
    void isLoadingChanged();
    void mutedChanged();
    void danmakuHeatChanged();
    void danmakuChanged();
    void danmakuCounted();
    void chaptersChanged();
    void restingChanged();
    void comparingChanged();
    void frameChanged();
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
        return VideoComposition::Shape{{m_videoWidth.load(std::memory_order_relaxed), m_videoHeight.load(std::memory_order_relaxed)},
                                       m_fills.load(std::memory_order_relaxed)};
    }};
    std::atomic<bool> m_fills{false};

    QHash<QString, int> m_complaints;  // of the file that plays, by their words without the numbers
    bool m_videoSizeLogged = false;
    // how far each part has counted as skipped, since auto-skip seeks again until its seek lands
    double m_openingCounted = -1, m_endingCounted = -1;
    void countSkip(double from, double to);
    // deband strengths, from mpv.conf or a profile, that full strength replaced, for Off
    QVariantMap m_debandBeforeMax;
    QString m_syncBaseline, m_tscaleBaseline, m_framedropBaseline;
    bool m_interpolationBaseline = false;
    bool m_smoothing = false, m_smoothWanted = false;
    void applySmoothMotion();
    // the picture settings mpv has
    std::optional<QVariantMap> m_picture;
    // whether mpv may skip and hold pictures to meet the sound
    bool m_catchingUp = true;
    // the looks a catching up still lasts at least
    int m_catchLooks = 0;
    QTimer m_lagTimer;
    Drift m_drift;
    // frame lead over the last minute, seeded with what a hidden desktop measures
    QList<double> m_aheads{-0.055};
    void compareClocks();
    void slowedDown();
    void letCatchUp(bool on, int looks = 6);
    double m_soundGives = 0;
    void letSoundGive(double percent);
    void matchSound();
    bool m_loggedSettings = false;
    bool m_resting = false;
    bool m_comparing = false;
    // what mpv was told, since setting it again would seek a paused picture
    TrackPrefs::Frame m_frame;
    void applyFrame();
    // the picture inside its black bars as shares of the whole, null before they are found
    QRectF m_inside;
    QString m_crop;
    int m_barLooks = 0;
    bool m_barsAsShown = false;
    bool m_barless = false;
    QTimer m_barTimer;
    QTimer m_roomTimer;
    static bool roomForStream();
    void forgetBars();
    void lookForBars();
    void findBars(const QImage &shot);
    void applyBars();
    QSizeF shownShare() const;
    void placed(VideoFacts &video) const override;
    bool m_pausedForWord = false;

    void commandAsync(const QList<QByteArray> &args) override;
    void askPasses(std::function<void(const QByteArray &)> answer) override;
    QQueue<std::function<void(const QByteArray &)>> m_passesAsked;
    std::optional<int64_t> intProperty(const char *name) const override;
    std::optional<double> doubleProperty(const char *name) const override;
    QSize displaySize() const override { return m_composition.size(); }
    QByteArray stringProperty(const char *name) const override { return QByteArray::fromStdString(m_mpv.get_string(name)); }
    QSize screenSize() const override;
    bool steady() const override;
    bool anyFileLoaded() const override { return m_anyFileLoaded; }
    void upscalerNote(const QString &text) override { showText(text, QStringLiteral("sparkles")); }
    void showVolume();

    void setLoading(bool loading) {
        if (m_isLoading == loading) return;
        m_isLoading = loading;
        settleOutput();
        emit isLoadingChanged();
    }

    std::atomic<double> m_time{0};
    std::atomic<double> m_duration{0};
    bool m_fileLoaded = false;
    bool m_anyFileLoaded = false;
    // a gigabyte of graphics memory, there from an episode's first request until a while after Stop
    void settleOutput();
    bool m_hasOutput = false, m_coming = false;
    QTimer m_outputTimer;
    bool m_openPending = false;
    // a reload of a paused episode, until its file loads, so a second reload keeps the pause too
    bool m_reloadPaused = false;
    bool m_pauseToggled = false;
    bool m_speedBoost = false;
    bool m_buffering = false;
    double m_bufferedTime = 0;
    Shortage m_shortage;
    QMap<QString, QString> m_playbackHeaders;

    std::atomic<int> m_videoWidth{0};
    std::atomic<int> m_videoHeight{0};
    int m_decodedHeight = 0;
    QList<Track> m_audiosToBeAdded;
    QList<Track> m_subtitlesToBeAdded;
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
    QList<QUrl> m_previewUrls;
    bool m_previewOpens = false;

    QList<DanmakuComment> m_danmaku;
    // as the site sent them, for when the app starts or stops showing Simplified forms
    QList<DanmakuComment> m_danmakuRaw;
    bool m_danmakuSimplified = false;
    DanmakuList m_danmakuList;
    DanmakuFinder m_danmakuFinder;
    QVariantList m_danmakuHeat;
    QVariantList m_chapters;
    void rebuildDanmakuHeat();
    using DanmakuSource = std::function<QFuture<QList<DanmakuComment>>()>;
    // names the track's file, the same while an episode's sources change
    QString m_danmakuKey;
    // the site's own, on unless the user switched them off beside others
    QString m_ownDanmakuKey;
    DanmakuSource m_ownDanmakuSource;
    QList<DanmakuComment> m_ownDanmaku;
    bool m_ownDanmakuHere = false, m_ownDanmakuOn = true;
    void takeOwnDanmaku(const QList<DanmakuComment> &comments);
    // the sources that are on, as DanmakuComment::part counts them, and their names in one
    struct DanmakuPart { QString site; int total = 0, drawn = 0; };
    QList<DanmakuPart> m_danmakuParts;
    QString m_danmakuMix;
    QList<int> m_danmakuLiked;
    bool m_danmakuLaidOut = false;
    void mixDanmaku();
    void dropDanmakuTrack();
    void lookForDanmaku();
    QString m_danmakuFetchKey;
    QTimer  m_danmakuRefresh;
    QFutureWatcher<QList<DanmakuComment>> m_danmakuFetch;
    void startDanmakuFetch();
    void writeDanmaku();

    Subtitles m_subtitles;
    // subtitle lines as they were when each pending screenshot was asked for
    QList<SubtitleFrame> m_shotLines, m_copyLines;
    QStringList m_frameTags;
    RunSet m_shots;
    TrackListModel m_audioListModel;
    TrackListModel m_videoListModel;

    double m_audioDelay = 0.0;
    float m_speed     = 1.0;
    int m_volume      = 100;
    int m_lastVolume  = 0;
    bool m_isLoading  = false;
    bool m_muted      = false;
    bool m_playNextEmitted = false;
    bool m_endSkipped = false;
    bool m_eofEmitted = false;
    bool m_atEnd = false;
    int64_t m_opSkipTarget = -1;
    int64_t m_opSkipPassed = -1;
    qint64 m_opSkipAtMs = 0;
    bool endOfFileIsNew();
    int m_nextIn = -1;
    bool m_skipOP     = false;
    bool m_skipED     = false;
    bool m_streamFailed = false;
    // this episode's fetch failed; Reload or turning danmaku on tries again
    bool m_danmakuFailed = false;
    // the comments' file as mpv got it, empty before it did, and mpv's number for it
    QUrl m_danmakuFile, m_danmakuQueued;
    qint64 m_liveDanmakuId = 0;
    // a download's own comments, shown once the site is known to have none, or until it answers
    QList<qint64> m_bakedDanmakuIds;
    bool m_bakedDanmaku = false;
    qint64 m_danmakuSubId = 0;
    int  m_danmakuArea = 0;
    QSizeF m_danmakuShare{1, 1};
    void checkDanmakuRoom();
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
    QString m_alangBaseline;
    bool    m_videoPrefApplied   = false;
    bool    m_audioPrefApplied   = false;
    bool    m_delaysRestored     = false;
    QMetaObject::Connection m_refreshWatch;
    QMetaObject::Connection m_modeWatch;
    bool    m_applyingTrackPrefs = false;
    void saveTrackPrefs();
    void rememberAudio(int index);
    void restoreTrackPrefs();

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
    void useBakedDanmaku();
    void adoptDanmaku(QList<DanmakuComment> comments);
    void danmakuFailed();
    bool noLiveComments() const;
    void applyDanmakuShown();
    void syncDanmakuSubId();
    DanmakuOptions danmakuOptionsNow() const;
    QString danmakuStatus() const;
    void restoreVideoPick();
    // danmaku takes the first of mpv's two places, and what the app cannot draw itself the next
    struct Place {
        qint64 track = 0;
        bool   drawn = false;
        double delay = 0, scale = 1;
        int    pos = 100;
        bool operator==(const Place &) const = default;
    };
    std::array<std::optional<Place>, 2> m_places;
    void applySubtitleTracks();
    // the files mpv was given, with its number for each, 0 until it lists them
    QHash<QUrl, qint64> m_addedSubs;
    // what is asked of it, by the number of the asking
    QHash<quint64, QUrl> m_subsAsked, m_tracksAsked;
    quint64 m_nextAsk = 0;
    void addTrack(const char *command, const QUrl &file, const QString &title, bool select);
    QImage frameNow();
    QRect shownIn(QSize window) const;
    void trackRefused(const QUrl &file);
    void addToMpv(const QUrl &file, const QString &title = {}, const QString &lang = {});
    // whether mpv reads a place's lines out for the app
    std::array<bool, 2> m_readOut{};
    void takeLines(qint64 track, const mpv_event_property &lines);
    QString m_episodeKey;
    QString m_openedKey;
    // a clarity picked by hand lasts for its episode, reloads included, never for the show
    struct VideoPick { QString episode; int height = -1; int within = 0; } m_videoPick;
    int    m_subLift = 0;
    QFutureWatcher<DanmakuAss::Written> m_danmakuWriter;
    QString m_danmakuWriterKey;
    bool    m_danmakuRewrite = false;
    void attachDanmakuTrack();
    void ensureDanmaku();
};
