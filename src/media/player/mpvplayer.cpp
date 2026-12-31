#include "media/player/mpvplayer.h"
#include "app/hans.h"
#include "media/player/tracks.h"
#include "app/async.h"
#include "library/choices.h"
#include "app/settings.h"
#include <QClipboard>
#include <QDateTime>
#include <QElapsedTimer>
#include <QImage>
#include <QSaveFile>
#include <QScopeGuard>
#include <QStorageInfo>
#include <cstring>
#include <QDir>
#include "system/platform.h"
#include <QFileInfo>
#include <QtConcurrent/QtConcurrentRun>
#include <QCoreApplication>
#include <QMetaType>
#include <algorithm>
#include <cmath>
#include <numeric>
#include <stdexcept>
#include <QStringList>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <QSGSimpleRectNode>
#include <QGuiApplication>
#include <QScreen>
#include "app/logger.h"
#include "media/player/danmaku.h"
#include "media/render/videooutput.h"
#include "net/client.h"
#include "ui/shortcuts.h"
#include <windows.h>

namespace {

enum class Observed : uint64_t {
    Duration, PlaybackTime, PausedForCache, Pause, TrackList,
    AudioId, VideoId, CacheEnd, LoopA, LoopB, EofReached, Speed, ChapterList, AudioDelay,
};

constexpr const char *kObservedProperties[] = {
    "duration", "playback-time", "paused-for-cache", "pause", "track-list",
    "aid", "vid", "demuxer-cache-time", "ab-loop-a", "ab-loop-b", "eof-reached", "speed", "chapter-list",
    "audio-delay",
};
static_assert(std::size(kObservedProperties) == size_t(Observed::AudioDelay) + 1,
              "kObservedProperties must list every Observed property, in the same order");

constexpr uint64_t kScreenshotReply = 1, kBarsReply = 2, kFrameReply = 3, kScreenshotAgain = 4, kCopyReply = 5;
constexpr uint64_t kPassesReply = 2;
// sub-add reply ids count up from here, one for each file given to mpv
constexpr uint64_t kAddReply = 1000;
// plus the place, observed only while mpv reads that one out
constexpr uint64_t kSubTextObserved = 1000;
// plus the track, since the place can have another by the time of the answer
constexpr uint64_t kSubLinesReply = uint64_t(1) << 32;
// percent of sound speed change under Smooth motion, inaudible, then barely for a larger gap
constexpr double kSoundGives = 0.25, kSoundHurries = 1;

}

class HoleMaterial : public QSGMaterial {
public:
    HoleMaterial() { setFlag(Blending); }
    QSGMaterialType *type() const override { static QSGMaterialType type; return &type; }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *) const override { return 0; }
};

class HoleShader : public QSGMaterialShader {
public:
    HoleShader() {
        setShaderFileName(VertexStage, QStringLiteral(":/App/src/ui/shaders/hole.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/App/src/ui/shaders/hole.frag.qsb"));
        setFlag(UpdatesGraphicsPipelineState);
    }
    bool updateUniformData(RenderState &state, QSGMaterial *, QSGMaterial *) override {
        QByteArray *buffer = state.uniformData();
        if (state.isMatrixDirty()) std::memcpy(buffer->data(), state.combinedMatrix().constData(), 64);
        if (state.isOpacityDirty()) {
            const float opacity = state.opacity();
            std::memcpy(buffer->data() + 64, &opacity, 4);
        }
        return true;
    }
    bool updateGraphicsPipelineState(RenderState &, GraphicsPipelineState *state, QSGMaterial *, QSGMaterial *) override {
        state->blendEnable = true;
        state->srcColor = GraphicsPipelineState::Zero;
        state->dstColor = GraphicsPipelineState::OneMinusSrcAlpha;
        return true;
    }
};

QSGMaterialShader *HoleMaterial::createShader(QSGRendererInterface::RenderMode) const { return new HoleShader; }

class HoleNode : public QSGGeometryNode {
public:
    HoleNode() : m_geometry(QSGGeometry::defaultAttributes_Point2D(), 4) {
        setGeometry(&m_geometry);
        setMaterial(&m_material);
    }
    void update(const QRectF &rect) {
        QSGGeometry::updateRectGeometry(&m_geometry, rect);
        markDirty(DirtyGeometry);
    }

private:
    QSGGeometry m_geometry;
    HoleMaterial m_material;
};

MpvPlayer::MpvPlayer(QQuickItem *parent) : QQuickItem(parent) {
    Log::mark("player");
    s_instance.store(this, std::memory_order_release);
    setFlag(ItemHasContents);
    m_time.store(0, std::memory_order_relaxed);
    m_duration.store(0, std::memory_order_relaxed);
    int vol = Settings::instance().get(Config::Volume);
    m_volume = (vol >= 0 && vol <= 200) ? vol : 100;
    double speed = Settings::instance().get(Config::Speed);
    m_speed = (speed > 0.0 && speed <= 10.0) ? static_cast<float>(speed) : 1.0f;

    connect(this, &QQuickItem::windowChanged, &m_composition, &VideoComposition::attach);
    connect(this, &QQuickItem::windowChanged, this, [this](QQuickWindow *window) {
        if (!window) return;
        connect(window, &QWindow::screenChanged, this, &MpvPlayer::applySmoothMotion);
        connect(window, &QWindow::screenChanged, &m_upscaler, &Upscaler::onScreenChanged);
        // the same screen can change its rate or mode while a video plays
        auto watch = [this](QScreen *screen) {
            disconnect(m_refreshWatch);
            disconnect(m_modeWatch);
            if (!screen) return;
            auto changed = [this] {
                applySmoothMotion();
                m_upscaler.onScreenChanged();
            };
            m_refreshWatch = connect(screen, &QScreen::refreshRateChanged, this, changed);
            m_modeWatch = connect(screen, &QScreen::geometryChanged, this, changed);
        };
        connect(window, &QWindow::screenChanged, this, watch);
        watch(window->screen());
    });
    connect(&m_composition, &VideoComposition::resized, &m_upscaler, &Upscaler::onResized);
    // resizing the picture costs about two frames' time
    connect(&m_composition, &VideoComposition::resized, this, [this] { letCatchUp(true); });
    connect(&m_upscaler, &Upscaler::upscalersChanged, this, &MpvPlayer::upscalersChanged);
    connect(&m_upscaler, &Upscaler::statusChanged, this, &MpvPlayer::upscalerStatusChanged);
    VideoOutput::syncConfig(Platform::moduleDir() + QStringLiteral("/mpv"), Settings::dataDir() + QStringLiteral("/mpv"));
    const QDir mpvDir(Settings::dataDir() + QStringLiteral("/mpv"));
    m_mpv.set_option("script-opts",
                     ("ytdl_hook-ytdl_path=" + Settings::toolPath(QStringLiteral("yt-dlp.exe"))).toUtf8().constData());

    m_mpv.set_option("ytdl", Settings::instance().mpvYtdlEnabled());
    m_mpv.set_option("pause", false);
    // mpv's own key bindings would change state behind the app
    m_mpv.set_option("input-default-bindings", false);
    // nothing can call these up without them, and each runs a thread and a Lua of its own
    for (const char *script : {"load-commands", "load-console", "load-context-menu", "load-positioning", "load-select", "load-stats-overlay"})
        m_mpv.set_option(script, false);
    if (Platform::quiet()) {
        m_mpv.set_option("ao", "null");
        m_mpv.set_option("mute", true);
    }
    // silence fills a segment gap, or audio outruns the frozen picture
    m_mpv.set_option("af", "@gapfill:lavfi=[aresample=async=1]");
    // a new speed waits for the sound queued at the old one; any less and a screenshot leaves a gap
    m_mpv.set_option("audio-buffer", "0.1");
    letSoundGive(kSoundGives);
    QByteArray adapter;
    if (QGuiApplication::platformName() == QLatin1String("offscreen")) {
        if (mpvDir.exists()) {
            m_mpv.set_option("config-dir", mpvDir.absolutePath().toUtf8().constData());
            m_mpv.set_option("config", "yes");
        }
        m_mpv.set_option("vo", "libmpv");
    } else {
        ShaderCache::seed(Settings::toolPath(QStringLiteral("shader-cache")));
        adapter = VideoOutput::setOptions(m_mpv);
        m_mpv.set_option("d3d11-composition-size", "1280x720");
        m_mpv.set_option("force-window", "no");
        m_outputTimer.setSingleShot(true);
        connect(&m_outputTimer, &QTimer::timeout, this, [this] {
            m_hasOutput = false;
            m_composition.letGo();
            m_mpv.set_property_async("force-window", "no");
        });
        connect(this, &MpvPlayer::mpvStateChanged, this, &MpvPlayer::settleOutput);
        auto *warmup = new QTimer(this);
        warmup->setInterval(15000);
        connect(warmup, &QTimer::timeout, this, [this, warmup] {
            warmup->setInterval(10 * 60 * 1000);
            if (m_state == Stopped && !m_isLoading && ShaderCache::startWarmup()) warmup->deleteLater();
        });
        if (!Platform::quiet()) warmup->start();
    }
    m_mpv.set_option("keep-open", true);
    m_mpv.set_option("screenshot-directory", Settings::picturesDir().toUtf8().constData());

    // an external track's id, as Bilibili's, means nothing in the next file
    m_mpv.set_option("reset-on-next-file",
                     "af,audio-delay,sub-delay,secondary-sub-delay,pause,vid,aid,sid,secondary-sid,"
                     "ab-loop-a,ab-loop-b,sub-visibility,secondary-sub-visibility");

    m_mpv.set_option("hwdec", "auto-safe");
    m_mpv.set_option("curl-connect-timeout", "10");
    m_mpv.set_option("curl-max-retries", "10");
    // mpv's curl has no stall timeout, and over HTTP/2 later requests ride the stuck connection
    m_mpv.set_option("curl-http-version", "1.1");

    m_mpv.set_option("cache", "yes");
    // a stream goes to a nameless file that ends with the player, and only its index counts here
    m_mpv.set_option("demuxer-max-bytes", "300MiB");
    m_mpv.set_option("demuxer-max-back-bytes", "100MiB");
    m_mpv.set_option("cache-secs", "600");
    const QString streams = Settings::tempDir() + QStringLiteral("/streams");
    QDir().mkpath(streams);
    m_mpv.set_option("demuxer-cache-dir", QDir::toNativeSeparators(streams).toUtf8().constData());
    m_roomTimer.setInterval(roomLookMs);
    connect(&m_roomTimer, &QTimer::timeout, this, [this] {
        if (m_state != Stopped && roomForStream()) return;
        m_roomTimer.stop();
        if (m_state == Stopped) return;
        logInfo() << "Player" << "The disk is nearly full, so the rest of the stream is held in memory";
        m_mpv.set_property_async("cache-on-disk", false);
    });
    m_mpv.set_option("msg-level", "all=warn");
    m_mpv.set_option("force-seekable", "yes");
    m_mpv.set_option("cookies", "no");
    m_mpv.set_option("tls-verify", Settings::lenientTls() ? "no" : "yes");
    // the app picks the subtitles (Subtitles) and gives mpv what it cannot draw itself
    m_mpv.set_option("sid", "no");
    m_mpv.set_option("secondary-sid", "no");
    m_mpv.set_option("sub-ass-override", "scale");
    m_mpv.set_option("secondary-sub-ass-override", "scale");

    for (size_t i = 0; i < std::size(kObservedProperties); ++i)
        m_mpv.observe_property(i, kObservedProperties[i]);
    m_mpv.request_log_messages("warn");
    // the relay closes before the player, which would log every piece still to come as missing
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] {
        m_mpv.request_log_messages("no");
        ShaderCache::stopWarmup();
    });

    m_lagTimer.setInterval(250);
    connect(&m_lagTimer, &QTimer::timeout, this, [this] { compareClocks(); });
    m_barTimer.setSingleShot(true);
    connect(&m_barTimer, &QTimer::timeout, this, &MpvPlayer::lookForBars);

    m_stallTimer.setSingleShot(true);
    m_stallTimer.setInterval(20000);
    connect(&m_stallTimer, &QTimer::timeout, this, [this]() {
        if (!m_buffering) return;
        if (m_bufferedTime > m_stallMark + 1) {
            m_stallMark = m_bufferedTime;
            m_stallTimer.start();
            return;
        }
        reportStreamFailure(tr("the stream stopped sending video"));
    });

    for (const auto changed : {&Settings::subStyleChanged, &Settings::subFontSizeChanged, &Settings::subPosChanged})
        QObject::connect(&Settings::instance(), changed, this, &MpvPlayer::applySubtitleTracks);
    for (const auto changed : {&Subtitles::needsChanged, &Subtitles::slotsChanged, &Subtitles::visibleChanged})
        connect(&m_subtitles, changed, this, &MpvPlayer::applySubtitleTracks);
    connect(&m_subtitles, &Subtitles::prefsChanged, this, &MpvPlayer::saveTrackPrefs);
    connect(&m_subtitles, &Subtitles::seekWanted, this, [this](double seconds) { seek(seconds); });
    connect(m_subtitles.lookup(), &Lookup::openChanged, this, [this] {
        if (m_subtitles.lookup()->isOpen()) {
            m_pausedForWord = m_state == Playing;
            pause();
        } else if (std::exchange(m_pausedForWord, false) && m_state == Paused) {
            play();
        }
    });
    connect(&m_subtitles, &Subtitles::said, this, [this](const QString &text) { showText(text, QStringLiteral("captions")); });
    connect(this, &MpvPlayer::mpvStateChanged, &m_subtitles, [this] {
        m_subtitles.setPaused(m_state == Paused);
        if (m_state == Playing) m_subtitles.lookup()->close();
    });
    QObject::connect(&Settings::instance(), &Settings::pictureChanged, this, &MpvPlayer::applyPicture);
    QObject::connect(&Settings::instance(), &Settings::lenientTlsChanged, this,
                     [this] { m_mpv.set_property_async("tls-verify", !Settings::lenientTls()); });
    QObject::connect(&Settings::instance(), &Settings::normalizeAudioChanged, this, [this]() {
        applyAudioNormalization();
        showText(Settings::instance().normalizeAudio() ? tr("Volume normalisation on")
                                                       : tr("Volume normalisation off"), QStringLiteral("volume-2"));
    });

    QObject::connect(&Settings::instance(), &Settings::trackLanguagesChanged, this, &MpvPlayer::applyTrackLanguages);

    QObject::connect(&Settings::instance(), &Settings::mpvYtdlEnabledChanged, this, [this]() {
        bool enabled = Settings::instance().mpvYtdlEnabled();
        m_mpv.set_property_async("ytdl", enabled);
        showText(enabled ? tr("yt-dlp on") : tr("yt-dlp off"), QStringLiteral("globe"));
    });

    m_danmakuRefresh.setSingleShot(true);
    m_danmakuRefresh.setInterval(100);
    connect(&m_danmakuWriter, &QFutureWatcher<DanmakuAss::Written>::finished, this, [this]() {
        attachDanmakuTrack();
        if (std::exchange(m_danmakuRewrite, false)) writeDanmaku();
    });
    connect(&m_danmakuFetch, &QFutureWatcher<QList<DanmakuComment>>::finished, this, [this]() {
        // an empty future set to drop another episode's fetch is cancelled
        if (m_danmakuFetchKey != m_ownDanmakuKey || m_danmakuFetch.future().isCanceled()) return;
        if (m_danmakuFetch.future().resultCount() == 0) danmakuFailed();
        else takeOwnDanmaku(m_danmakuFetch.result());
    });
    connect(&m_danmakuRefresh, &QTimer::timeout, this, &MpvPlayer::refreshDanmaku);
    connect(&m_danmakuFinder, &DanmakuFinder::mixed, this, &MpvPlayer::mixDanmaku);
    connect(&m_danmakuFinder, &DanmakuFinder::foundNone, this, [this] {
        if (std::exchange(m_ownDanmakuOn, true)) return;
        m_danmakuFinder.setOwn(int(m_ownDanmaku.size()), true);
        mixDanmaku();
    });
    connect(&m_danmakuFinder, &DanmakuFinder::switched, this, [this](const DanmakuFind::Episode &episode, bool on) {
        TrackPrefs &prefs = m_subtitles.prefs();
        // replaces picks of the shows now on; a show that only lacks this episode stays
        QList<DanmakuFind::Episode> taken{episode};
        for (const DanmakuFind::Part &part : m_danmakuFinder.on()) taken << part.episode;
        prefs.comments.removeIf([&taken](const TrackPrefs::Comments &one) {
            return std::any_of(taken.cbegin(), taken.cend(), [&one](const DanmakuFind::Episode &other) { return other.from == one.from; });
        });
        for (const DanmakuFind::Part &part : m_danmakuFinder.on())
            if (!part.episode.from.isEmpty()) prefs.comments << m_danmakuFinder.keptAs(part.episode);
        if (!episode.isSet()) m_ownDanmakuOn = on;
        else prefs.refused.removeAll(episode.from);
        if (episode.isSet() && !on) prefs.refused << episode.from;
        prefs.ownOff = !m_ownDanmakuOn;
        const bool turnedOn = on && !danmakuShown();
        if (turnedOn) prefs.danmaku = 1;
        saveTrackPrefs();
        mixDanmaku();
        // the site's own were not asked for while they were off
        if (turnedOn) applyDanmakuShown();
    });
    QObject::connect(&Settings::instance(), &Settings::danmakuStyleChanged, this, [this]() {
        if (!m_danmakuRaw.isEmpty() && Hans::simplifying() != m_danmakuSimplified) adoptDanmaku(m_danmakuRaw);
        m_danmakuRefresh.start();
    });

    QObject::connect(&Settings::instance(), &Settings::danmakuEnabledChanged, this, [this]() {
        if (m_subtitles.prefs().danmaku < 0) applyDanmakuShown();
    });

    if (m_mpv.initialize() < 0)
        throw std::runtime_error("could not initialize mpv context");

    m_mpv.set_property("volume", static_cast<double>(m_volume));
    m_mpv.set_property("speed",  static_cast<double>(m_speed));
    // the page draws every message itself (osdMessage); subtitles are not OSD
    m_mpv.set_property("osd-level", int64_t(0));
    m_alangBaseline = QString::fromStdString(m_mpv.get_string("alang"));
    m_subtitles.setFallbackLanguage(TrackLanguage::of(QString::fromStdString(m_mpv.get_string("slang")).section(QLatin1Char(','), 0, 0)));
    applyTrackLanguages();

    m_upscaler.init(adapter);
    m_syncBaseline = QString::fromStdString(m_mpv.get_string("video-sync"));
    m_interpolationBaseline = m_mpv.get_string("interpolation") == "yes";
    m_tscaleBaseline = QString::fromStdString(m_mpv.get_string("tscale"));
    m_framedropBaseline = QString::fromStdString(m_mpv.get_string("framedrop"));

    m_mpv.set_wakeup_callback(
        [](void *ctx) {
            MpvPlayer *obj = static_cast<MpvPlayer *>(ctx);
            QMetaObject::invokeMethod(obj, "onMpvEvent", Qt::QueuedConnection);
        },
        this);
    Log::mark("player-ready");
}

MpvPlayer::~MpvPlayer() {
    s_instance.store(nullptr, std::memory_order_release);
    finish();
    const char *stopCmd[] = {"stop", nullptr};
    m_mpv.command_async(stopCmd);   // terminate_destroy alone lets it play on
    if (QQuickWindow *win = window()) win->disconnect(this);
    m_composition.release();
}

void MpvPlayer::finish() {
    waitFor(m_danmakuWriter, "MpvPlayer danmaku writer");
    m_shots.waitAll("MpvPlayer screenshots");
    m_upscaler.saveCosts();
}

void MpvPlayer::expect(bool coming) {
    m_coming = coming;
    settleOutput();
}

void MpvPlayer::settleOutput() {
    if (QGuiApplication::platformName() == QLatin1String("offscreen")) return;
    if (!m_coming && !m_isLoading && m_state == Stopped) {
        if (m_hasOutput && !m_outputTimer.isActive()) m_outputTimer.start(outputRestMs);
        return;
    }
    m_outputTimer.stop();
    if (!std::exchange(m_hasOutput, true)) m_mpv.set_property_async("force-window", "yes");
}

void MpvPlayer::open(Source &playItem, bool paused) {
    if (playItem.videos.isEmpty()) return;
    ShaderCache::stopWarmup();

    if (playItem.refreshPrimaryVideoUrl) {
        const QUrl refreshed = playItem.refreshPrimaryVideoUrl();
        if (refreshed.isValid() && Source::trusted(refreshed))
            playItem.videos[0].url = refreshed;
    }

    setLoading(true);
    m_openPending = true;
    m_fileLoaded = false;
    ++m_openGeneration;
    m_duration.store(0, std::memory_order_relaxed);
    m_time.store(0, std::memory_order_relaxed);
    emit durationChanged();
    emit timeChanged();

    const bool sameEpisode = std::exchange(m_openedKey, m_episodeKey) == m_episodeKey && !m_episodeKey.isEmpty();
    // a reload (server switch, recovery) has its opening and ending counted already
    if (!sameEpisode) {
        m_openingCounted = m_endingCounted = -1;
        if (std::exchange(m_opSkipPassed, -1) != -1) emit openingPassedChanged();
    }
    // reset-on-next-file unpauses each file; a reload keeps a pause of the user's own alone
    const bool keepPause = paused || (sameEpisode && ((m_state == Paused && !m_pausedForWord) || m_reloadPaused) && m_mpv.get_string("eof-reached") != "yes");
    m_reloadPaused = keepPause;
    m_pauseToggled = false;
    m_state = Stopped;
    emit mpvStateChanged();

    m_danmakuQueued.clear();
    const bool kept = sameEpisode && playItem.danmakuKey == m_ownDanmakuKey && !m_ownDanmaku.isEmpty();
    m_ownDanmakuKey = playItem.danmakuKey;
    m_ownDanmakuSource = playItem.danmakuSource;
    static const QRegularExpression unsafe(QStringLiteral("[^A-Za-z0-9_-]"));
    m_danmakuKey = !m_ownDanmakuKey.isEmpty() ? m_ownDanmakuKey : QStringLiteral("found-") + QString(m_episodeKey.right(60)).replace(unsafe, QStringLiteral("_"));
    // comments found elsewhere stay through a reload
    if (sameEpisode) {
        m_danmakuFinder.reopen();
    } else {
        // a local file may turn out to have none, so look ahead for it too
        m_danmakuFinder.open(danmakuShown() && (!m_ownDanmakuSource || m_ownDanmakuKey.startsWith(QLatin1String("local-"))));
        m_ownDanmakuOn = !m_subtitles.prefs().ownOff || m_subtitles.prefs().comments.isEmpty();
    }
    if (!kept) {
        m_ownDanmaku.clear();
        m_ownDanmakuHere = m_danmakuFailed = false;
        m_danmakuFinder.setOwn(0, m_ownDanmakuOn);
        mixDanmaku();
        emit danmakuChanged();
        startDanmakuFetch();
    }

    playItem.sortTracks(Settings::instance().maxHeight());
    if (playItem.videos.size() > 1 || !playItem.lockedVideos.isEmpty()) {
        QStringList names;
        for (const Video &video : std::as_const(playItem.videos))
            names << (video.title.isEmpty() ? QStringLiteral("%1p").arg(video.height) : video.title);
        for (const Video &video : std::as_const(playItem.lockedVideos)) names << video.title + QStringLiteral(" (members only)");
        logInfo() << "Player" << "Clarities, the first plays:" << names.join(QStringLiteral(", "));
    }
    QList<Video> smallestFirst = playItem.videos;
    std::stable_sort(smallestFirst.begin(), smallestFirst.end(), [](const Video &a, const Video &b) {
        return a.height > 0 && (b.height <= 0 || a.height < b.height);
    });
    m_previewUrls.clear();
    for (const Video &video : std::as_const(smallestFirst)) m_previewUrls << video.url;

    setHeaders(playItem.headers);

    QByteArray videoUrlData = Mpv::target(playItem.videos[0].url);
    // what lies on the disk already is read from there
    QByteArray options = playItem.videos[0].url.isLocalFile() ? "demuxer-max-bytes=20MiB,demuxer-max-back-bytes=10MiB"
                         : roomForStream() ? "cache-on-disk=yes" : "cache-on-disk=no";
    if (playItem.startSeconds > 0)
        options += ",start=" + QByteArray::number(playItem.startSeconds, 'f', 3);
    else if (playItem.progress > 0)
        options += ",start=" + QByteArray::number(playItem.progress * 100.0, 'f', 3) + '%';
    if (keepPause) options += ",pause=yes";
    if (!playItem.audioLang.isEmpty()) options += ",alang=" + playItem.audioLang.toUtf8();
    const char *args[] = {"loadfile", videoUrlData.constData(), "replace", "-1", options.constData(), nullptr};
    m_mpv.command_async(args);

    m_audiosToBeAdded = playItem.audios;
    m_subtitlesToBeAdded = playItem.subtitles;
    m_videosToBeAdded = playItem.videos;
    m_lockedVideos = playItem.lockedVideos;

    m_currentVideoUrl = m_mainVideoUrl = playItem.videos[0].url;
}

bool MpvPlayer::roomForStream() {
    return QStorageInfo(Settings::tempDir()).bytesAvailable() > leastRoom;
}

void MpvPlayer::play() {
    if (m_state != Paused) return;
    // mpv holds the last picture, with nothing left to play
    if (m_atEnd) seek(0, true, false, false);
    m_mpv.set_property_async("pause", false);
}

void MpvPlayer::pause() {
    if (m_state == Playing)
        m_mpv.set_property_async("pause", true);
}

void MpvPlayer::togglePlayPause() {
    // a press during a load says how the video is to arrive
    if (m_isLoading) {
        m_reloadPaused = !m_reloadPaused;
        m_pauseToggled = true;
    } else if (m_state == Playing) pause();
    else                          play();
}

void MpvPlayer::stop() {
    const char *args[] = {"stop", nullptr};
    m_mpv.command_async(args);
    m_openedKey.clear();
    // mpv drops a file it has not started yet without an event for it
    m_openPending = false;
    setLoading(false);
    // or the panel would go on showing the stopped video's
    m_videoListModel.clear();
    m_audioListModel.clear();
    m_lazyTracks.clear();
    m_ownDanmaku.clear();
    m_ownDanmakuKey.clear();
    m_ownDanmakuSource = {};
    m_ownDanmakuHere = false;
    // its track goes with the file
    m_liveDanmakuId = 0;
    m_danmakuFinder.open(false);
    m_danmakuFinder.setOwn(0, true);
    mixDanmaku();
    emit danmakuChanged();
    // at once, or a play asked for right after would go on with the file that is leaving
    if (std::exchange(m_state, Stopped) != Stopped) emit mpvStateChanged();
}

void MpvPlayer::setAudioDelay(double seconds) {
    seconds = qBound(-10.0, seconds, 10.0);
    seconds = qRound(seconds * 20.0) / 20.0;
    if (qFuzzyCompare(m_audioDelay + 1.0, seconds + 1.0)) return;
    m_audioDelay = seconds;
    m_mpv.set_property_async("audio-delay", seconds);
    // set by hand, it is to be heard at once
    if (m_smoothing) letCatchUp(true);
    emit audioDelayChanged();
    if (m_applyingTrackPrefs) return;
    showText(tr("Audio delay %1 s").arg(seconds, 0, 'f', 2), QStringLiteral("volume-2"));
    m_subtitles.prefs().audioDelay = seconds;
    saveTrackPrefs();
}

void MpvPlayer::setSpeed(float speed) {
    speed = qBound(0.1f, speed, 10.0f);
    if (m_speed == speed) return;
    const bool slower = speed < std::exchange(m_speed, speed);
    m_mpv.set_property_async("speed", static_cast<double>(speed) * (m_speedBoost ? 2 : 1));
    if (slower) slowedDown();
    // the bar is logarithmic, 0.25x to 4x with 1x in the middle
    showText(tr("Speed %1×").arg(speed), QStringLiteral("gauge"), qBound(0.0, std::log2(speed * 4.0) / 4, 1.0));
    emit speedChanged();
    Settings::instance().set(Config::Speed, static_cast<double>(speed));
}

void MpvPlayer::stepChapter(int delta) {
    if (m_state == Stopped) return;
    if (m_chapters.isEmpty()) {
        showText(tr("No chapters"), QStringLiteral("list-video"));
        return;
    }
    const double now = preciseTime();
    int target = -1;
    for (int i = 0; i < m_chapters.size(); ++i) {
        const double start = m_chapters[i].toMap().value(QStringLiteral("time")).toDouble();
        if (delta > 0 && start > now + 0.5) { target = i; break; }
        if (delta < 0 && start < now - 2) target = i;
    }
    if (target < 0 && delta > 0) {
        showText(tr("Last chapter"), QStringLiteral("list-video"));
        return;
    }
    if (target < 0) {
        seek(0, true);
        return;
    }
    const QVariantMap chapter = m_chapters[target].toMap();
    seek(chapter.value(QStringLiteral("time")).toDouble(), true);
    const QString title = chapter.value(QStringLiteral("title")).toString();
    showText(title.isEmpty() ? tr("Chapter %1").arg(target + 1) : title, QStringLiteral("list-video"));
}

void MpvPlayer::seek(double time, bool absolute, bool keyframes, bool countSkips) {
    if (m_state == Stopped || !std::isfinite(time)) return;
    if (absolute && time == m_time.load(std::memory_order_relaxed)) return;
    if (absolute && time < 0) time = 0;
    if (countSkips) countSkip(preciseTime(), absolute ? time : preciseTime() + time);
    QByteArray time_str = QByteArray::number(time, 'f', 3);
    const char *flags = absolute ? (keyframes ? "absolute+keyframes" : "absolute")
                                 : (keyframes ? "relative+keyframes" : "relative+exact");
    const char *args[] = {"seek", time_str.constData(), flags, nullptr};
    m_mpv.command_async(args);
}

void MpvPlayer::countSkip(double from, double to) {
    const double duration = preciseDuration();
    if (!(to > from) || duration <= 0) return;
    double seconds = 0;
    const auto pass = [&](double start, double end, double &counted) {
        const double first = std::max({from, start, counted}), last = std::min(to, end);
        if (last <= first) return;
        seconds += last - first;
        counted = last;
    };
    // an opening past the end is never auto-skipped, and the ending starts after it
    const double opStart = hasOP() ? m_aniOPStart : m_OPStart;
    const double opLength = hasOP() ? m_aniOPLength : m_skipOP ? m_OPLength : 0;
    const bool opening = opLength > 0 && opStart + opLength <= duration;
    if (opening) pass(opStart, opStart + opLength, m_openingCounted);
    const double edLength = hasED() ? m_aniEDLength : m_skipED ? m_EDLength : 0;
    if (edLength > 0 && edLength < duration)
        pass(std::max(duration - edLength, opening ? opStart + opLength : 0.0), duration, m_endingCounted);
    if (seconds > 0) emit skipped(seconds);
}

// leaving in a known ending, or as Up next counts down, skips the rest, so it counts watched
void MpvPlayer::leaveEnding() {
    const double time = preciseTime(), duration = preciseDuration();
    const double length = hasED() ? m_aniEDLength : m_skipED ? m_EDLength : 0;
    const bool due = m_nextIn >= 0 && m_nextIn <= 10;
    if (m_state == Stopped || length <= 0 || length >= duration || (time < duration - length && !due)) return;
    countSkip(time, duration);
    m_endSkipped = true;
}

void MpvPlayer::setVolume(int volume) {
    if (applyVolume(volume)) showVolume();
}

void MpvPlayer::showVolume() {
    showText(tr("Volume %1%").arg(m_volume),
             m_volume == 0 ? QStringLiteral("volume-x") : m_volume < 50 ? QStringLiteral("volume-1") : QStringLiteral("volume-2"),
             m_volume / 200.0);
}

bool MpvPlayer::applyVolume(int volume) {
    volume = qBound(0, volume, 200);
    if (m_volume == volume) return false;
    m_volume = volume;
    m_mpv.set_property_async("volume", static_cast<double>(volume));
    emit volumeChanged();
    if (volume > 0) {
        Settings::instance().set(Config::Volume, volume);
        if (m_muted) {
            m_muted = false;
            emit mutedChanged();
        }
    }
    return true;
}

void MpvPlayer::stepVolume(int steps) {
    if (m_muted && steps > 0) {
        setMuted(false);
        return;
    }
    if (m_muted) {
        showText(tr("Muted"), QStringLiteral("volume-x"));
        return;
    }
    applyVolume(m_volume + steps * 5);
    showVolume();
}

// listed only; setVideoIndex adds the track to mpv once it is picked
void MpvPlayer::addVideo(const Track &video) {
    if (m_state == Stopped) return;
    if (m_videoListModel.append(video.url, video.title, video.lang, video.height)) m_lazyTracks.insert(video.url);
}

void MpvPlayer::sendKeyPress(const QString &key) {
    if (key.isEmpty() || key.endsWith('+')) return;
    QByteArray cmd = key.toUtf8();
    const char *args[] = {"keypress", cmd.constData(), nullptr};
    m_mpv.command_async(args);
}

bool MpvPlayer::addAudio(const Track &audio, bool select, bool lazy) {
    if (m_state == Stopped) return false;
    if (!m_audioListModel.append(audio.url, audio.title, audio.lang)) return true;
    if (lazy) { m_lazyTracks.insert(audio.url); return true; }
    addTrack("audio-add", audio.url, audio.title, select);
    return true;
}

void MpvPlayer::addTrack(const char *command, const QUrl &file, const QString &title, bool select) {
    m_tracksAsked.insert(++m_nextAsk, file);
    const QByteArray url = Mpv::target(file), name = title.toUtf8();
    const char *args[] = {command, url.constData(), select ? "select" : "auto", name.constData(), "", nullptr};
    m_mpv.command_async(args, kAddReply + m_nextAsk);
}

// its row can be tried again, and the one that mpv still plays is the picked one
void MpvPlayer::trackRefused(const QUrl &file) {
    for (TrackListModel *list : {&m_audioListModel, &m_videoListModel}) {
        const Track *track = list->at(list->indexOf(file));
        if (!track) continue;
        m_lazyTracks.insert(file);
        showText(tr("Could not load %1").arg(track->title.isEmpty() ? file.fileName() : track->title),
                 list == &m_audioListModel ? QStringLiteral("volume-2") : QStringLiteral("gauge"));
        list->backToPlaying();
        const Track *playing = m_videoListModel.at(m_videoListModel.currentIndex());
        m_currentVideoUrl = playing && !playing->url.isEmpty() ? playing->url : m_mainVideoUrl;
    }
}

void MpvPlayer::addToMpv(const QUrl &file, const QString &title, const QString &lang) {
    if (m_state == Stopped || m_addedSubs.contains(file)) return;
    m_addedSubs.insert(file, 0);
    m_subsAsked.insert(++m_nextAsk, file);
    const QByteArray url = Mpv::target(file), name = title.toUtf8(), code = lang.toUtf8();
    const char *args[] = {"sub-add", url.constData(), "auto", name.constData(), code.constData(), nullptr};
    m_mpv.command_async(args, kAddReply + m_nextAsk);
}

void MpvPlayer::applyTrackLanguages() {
    const QString audio = TrackLanguage::codes(Settings::instance().audioLanguage());
    m_mpv.set_property_async("alang", (audio.isEmpty() ? m_alangBaseline : audio).toUtf8().constData());
}

bool MpvPlayer::noLiveComments() const {
    return m_danmaku.isEmpty() && (!m_ownDanmakuSource || (m_ownDanmakuHere && m_ownDanmaku.isEmpty()));
}

void MpvPlayer::useBakedDanmaku() {
    m_bakedDanmaku = true;
    applySubtitleTracks();
}

void MpvPlayer::setShowKey(const QString &key) {
    if (key == m_showKey) return;
    const bool shown = danmakuShown();
    const QVariantMap placed = frame();
    m_showKey = key;
    m_subtitles.setShow(key);
    // the next open applies both
    if (danmakuShown() != shown) emit danmakuChanged();
    if (frame() != placed) emit frameChanged();
}

void MpvPlayer::setEpisodeKey(const QString &key) {
    if (key != m_episodeKey) m_earlyEndAt = -1;
    m_episodeKey = key;
    m_subtitles.setEpisode(key);
}

bool MpvPlayer::danmakuShown() const {
    const int chosen = m_subtitles.prefs().danmaku;
    return chosen >= 0 ? chosen == 1 : Settings::instance().danmakuEnabled();
}

void MpvPlayer::setDanmakuShown(bool shown) {
    if (shown == danmakuShown()) return;
    m_subtitles.prefs().danmaku = shown ? 1 : 0;
    logInfo() << "Danmaku" << (shown ? "turned on" : "turned off") << "for" << (m_showKey.isEmpty() ? "this video" : "this show");
    // turning it on tries a failed fetch again
    if (shown) m_danmakuFailed = false;
    saveTrackPrefs();
    applyDanmakuShown();
    showText(danmakuStatus(), QStringLiteral("danmaku"));
}

QString MpvPlayer::danmakuStatus() const {
    if (!danmakuShown()) return tr("Danmaku off");
    if (m_danmakuFetch.isRunning()) return tr("Danmaku on · loading");
    if (m_danmakuFinder.searching()) return tr("Danmaku on · searching");
    if (m_danmakuFailed && m_danmaku.isEmpty()) return tr("Danmaku on · could not load");
    const int comments = m_danmakuLaidOut ? danmakuDrawn() : danmakuTotal();
    if (comments == 1) return tr("Danmaku on · 1 comment");
    if (!m_danmaku.isEmpty()) return tr("Danmaku on · %L1 comments").arg(comments);
    return m_danmakuSubId == 0 && hasDanmaku() ? tr("Danmaku on · none for this episode") : tr("Danmaku on");
}

void MpvPlayer::applyDanmakuShown() {
    if (danmakuShown()) {
        // a download's baked comments show until the site's arrive
        m_bakedDanmaku = m_ownDanmaku.isEmpty();
        if (m_danmakuFile.isEmpty()) ensureDanmaku();
        else if (std::exchange(m_danmakuStale, false)) m_danmakuRefresh.start();
        lookForDanmaku();
    }
    applySubtitleTracks();
    emit danmakuChanged();
}

void MpvPlayer::syncDanmakuSubId() {
    const qint64 id = !m_danmakuFile.isEmpty() ? m_liveDanmakuId : m_bakedDanmakuIds.value(0);
    if (noLiveComments()) m_bakedDanmaku = true;
    if (std::exchange(m_danmakuSubId, id) == id) return;
    emit danmakuChanged();
    applySubtitleTracks();
}

DanmakuOptions MpvPlayer::danmakuOptionsNow() const {
    DanmakuOptions options = DanmakuOptions::current();
    options.subtitlesShown = m_subtitles.visible() ? (m_subtitles.at(0) != nullptr) + (m_subtitles.at(1) != nullptr) : 0;
    options.subtitlesRaised = m_subtitles.pictured();
    options.shown = shownShare();
    return options;
}

void MpvPlayer::applySubtitleTracks() {
    if (!m_fileLoaded) return;
    std::array<Place, 2> wanted;
    int used = 0;
    if (danmakuShown() && m_danmakuSubId != 0 && (!m_danmakuFile.isEmpty() || m_bakedDanmaku))
        wanted[used++] = {m_danmakuSubId, true, 0};
    const Settings &settings = Settings::instance();
    const int bottom = qMax(0, qMin(settings.subPos(), 100 - m_subLift));
    std::array<bool, 2> readOut{};
    for (const Subtitles::Need &need : m_subtitles.needs()) {
        if (used == 2) break;
        if (need.track == 0) addToMpv(need.file);
        const qint64 track = need.track != 0 ? need.track : m_addedSubs.value(need.file);
        if (track <= 0) continue;
        readOut[used] = !need.drawn;
        wanted[used++] = need.sign ? Place{track, need.drawn, need.delay}
                                   : Place{track, need.drawn, need.delay, settings.subFontSize() / 40.0, bottom};
    }
    static constexpr struct { const char *id, *visible, *delay, *scale, *pos; } kNames[2] = {
        {"sid", "sub-visibility", "sub-delay", "sub-scale", "sub-pos"},
        {"secondary-sid", "secondary-sub-visibility", "secondary-sub-delay", "secondary-sub-scale", "secondary-sub-pos"}};
    const auto changed = [&](int place) { return !m_places[place] || m_places[place]->track != wanted[place].track; };
    // mpv refuses a track the other place still has
    for (int i = 0; i < 2; ++i)
        if (changed(i) && (!m_places[i] || m_places[i]->track != 0)) m_mpv.set_property_async(kNames[i].id, "no");
    for (int i = 0; i < 2; ++i) {
        const Place &place = wanted[i];
        if (m_places[i] && *m_places[i] == place) continue;
        m_mpv.set_property_async(kNames[i].visible, place.drawn);
        m_mpv.set_property_async(kNames[i].delay, place.delay);
        m_mpv.set_property_async(kNames[i].scale, place.scale);
        m_mpv.set_property_async(kNames[i].pos, int64_t(place.pos));
        if (changed(i) && place.track != 0) m_mpv.set_property_async(kNames[i].id, int64_t(place.track));
        m_places[i] = place;
    }
    for (size_t i = 0; i < 2; ++i) {
        if (std::exchange(m_readOut[i], readOut[i]) == readOut[i]) continue;
        if (readOut[i]) m_mpv.observe_property(kSubTextObserved + i, i == 0 ? "sub-text" : "secondary-sub-text");
        else            m_mpv.unobserve_property(kSubTextObserved + i);
    }
    checkDanmakuRoom();
}

void MpvPlayer::checkDanmakuRoom() {
    const DanmakuOptions options = danmakuOptionsNow();
    if (!m_danmakuFile.isEmpty() && (DanmakuAss::areaPct(options) != m_danmakuArea || options.shown != m_danmakuShare)) m_danmakuRefresh.start();
}

void MpvPlayer::refreshDanmaku() {
    if (m_state == Stopped || !m_fileLoaded) return;
    // a sub-reload would select the track again
    if (!danmakuShown()) { m_danmakuStale = true; return; }
    // also with no track yet, since a first write that kept nothing added none
    writeDanmaku();
}

void MpvPlayer::startDanmakuFetch() {
    if (!m_ownDanmakuSource || m_ownDanmakuKey.isEmpty() || m_ownDanmakuHere) return;
    if (!danmakuShown()) {
        logInfo() << "Danmaku" << "not fetching - turned off";
        return;
    }
    const QFuture<QList<DanmakuComment>> future = m_ownDanmakuSource();
    m_danmakuFetchKey = m_ownDanmakuKey;
    if (future.isFinished()) {
        // another episode's fetch still running would land on this one
        m_danmakuFetch.setFuture({});
        takeOwnDanmaku(future.resultCount() > 0 ? future.result() : QList<DanmakuComment>{});
        return;
    }
    m_danmakuFetch.setFuture(future);
}

void MpvPlayer::takeOwnDanmaku(const QList<DanmakuComment> &comments) {
    m_ownDanmaku = comments;
    m_ownDanmakuHere = true;
    // a site may add comments later, but a local file with none never will
    if (comments.isEmpty() && m_ownDanmakuKey.startsWith(QLatin1String("local-"))) m_ownDanmakuSource = {};
    m_danmakuFinder.setOwn(int(comments.size()), m_ownDanmakuOn);
    mixDanmaku();
    if (comments.isEmpty()) useBakedDanmaku();
    lookForDanmaku();
    emit danmakuChanged();
}

void MpvPlayer::mixDanmaku() {
    QList<DanmakuComment> all;
    QStringList names;
    QList<DanmakuPart> parts;
    const auto add = [&](const QString &name, const QString &site, const QList<DanmakuComment> &comments) {
        if (comments.isEmpty()) return;
        const auto from = all.size();
        all += comments;
        for (auto i = from; i < all.size(); ++i) all[i].part = quint8(parts.size());
        names << name;
        parts << DanmakuPart{site, int(comments.size())};
    };
    if (!m_ownDanmaku.isEmpty()) m_bakedDanmaku = false;
    if (m_ownDanmakuOn) add(m_ownDanmakuKey, m_danmakuFinder.site().isEmpty() ? tr("This video's own") : m_danmakuFinder.site(), m_ownDanmaku);
    for (const DanmakuFind::Part &part : m_danmakuFinder.on())
        add(part.episode.site + part.episode.id, DanmakuFind::siteName(part.episode.site), part.comments);
    if (const QString mix = names.join(QLatin1Char('+')); std::exchange(m_danmakuMix, mix) == mix) return;
    m_danmakuParts = parts;
    adoptDanmaku(all);
    if (all.isEmpty()) dropDanmakuTrack();
    else if (danmakuShown()) writeDanmaku();
    else m_danmakuStale = true;
}

void MpvPlayer::adoptDanmaku(QList<DanmakuComment> comments) {
    m_danmakuSimplified = Hans::simplifying();
    m_danmaku = m_danmakuSimplified ? DanmakuAss::simplified(comments) : comments;
    m_danmakuRaw = std::move(comments);
    m_danmakuLaidOut = false;
    std::array<bool, kDanmakuSites> liked{};
    for (const DanmakuComment &comment : std::as_const(m_danmaku)) liked[size_t(comment.site)] |= comment.likes >= 0;
    m_danmakuLiked.clear();
    for (int site = 1; site < kDanmakuSites; ++site) if (liked[size_t(site)]) m_danmakuLiked << site;
    m_danmakuList.setComments(m_danmaku);
    rebuildDanmakuHeat();
    emit danmakuChanged();
    emit danmakuCounted();
}

int MpvPlayer::danmakuDrawn() const {
    return std::accumulate(m_danmakuParts.cbegin(), m_danmakuParts.cend(), 0, [](int sum, const DanmakuPart &part) { return sum + part.drawn; });
}

QVariantList MpvPlayer::danmakuCounts() const {
    QList<DanmakuPart> sites;
    for (const DanmakuPart &part : m_danmakuParts) {
        const auto same = std::find_if(sites.begin(), sites.end(), [&part](const DanmakuPart &one) { return one.site == part.site; });
        if (same == sites.end()) { sites << part; continue; }
        same->total += part.total;
        same->drawn += part.drawn;
    }
    std::stable_sort(sites.begin(), sites.end(), [](const DanmakuPart &a, const DanmakuPart &b) { return a.total > b.total; });
    QVariantList counts;
    for (const DanmakuPart &one : std::as_const(sites)) counts << QVariantMap{{"site", one.site}, {"total", one.total}, {"shown", one.drawn}};
    return counts;
}

void MpvPlayer::dropDanmakuTrack() {
    if (m_liveDanmakuId > 0) {
        const QByteArray id = QByteArray::number(qlonglong(m_liveDanmakuId));
        const char *args[] = {"sub-remove", id.constData(), nullptr};
        m_mpv.command_async(args);
        m_addedSubs.remove(m_danmakuFile);
    }
    m_danmakuFile.clear();
    m_danmakuQueued.clear();
    m_liveDanmakuId = 0;
    syncDanmakuSubId();
}

void MpvPlayer::lookForDanmaku() {
    if (!m_fileLoaded) return;
    m_danmakuFinder.setLength(preciseDuration());
    // the site's own go before any other the user has not picked, so they are waited for
    if (preciseDuration() < 60 || !danmakuShown() || (m_danmakuFetch.isRunning() && m_danmakuFetchKey == m_ownDanmakuKey)) return;
    const QList<TrackPrefs::Comments> &picked = m_subtitles.prefs().comments;
    // with none picked by the user, looks only where the site has no comments
    if (picked.isEmpty() && (m_danmakuFailed || !noLiveComments() || m_danmakuSubId != 0)) return;
    m_danmakuFinder.look(preciseDuration(), picked, m_subtitles.prefs().refused);
}

void MpvPlayer::danmakuFailed() {
    m_danmakuFailed = true;
    logWarn() << "Danmaku" << "could not load" << m_ownDanmakuKey;
    useBakedDanmaku();
    lookForDanmaku();
    if (!danmakuShown()) return;
    const QString key = Shortcuts::firstKey(QStringLiteral("reload"));
    showText(key.isEmpty() ? tr("Could not load danmaku. Reload tries again.")
                           : tr("Could not load danmaku. Reload (%1) tries again.").arg(key),
             QStringLiteral("danmaku"));
}

void MpvPlayer::rebuildDanmakuHeat() {
    constexpr int kBuckets = 160;
    const double duration = preciseDuration();
    if (m_danmaku.isEmpty() || duration <= 1.0) {
        if (m_danmakuHeat.isEmpty()) return;
        m_danmakuHeat.clear();
        emit danmakuHeatChanged();
        return;
    }

    QList<int> counts(kBuckets, 0);
    for (const DanmakuComment &c : std::as_const(m_danmaku)) {
        const int bucket = int(c.timeMs / 1000.0 / duration * kBuckets);
        if (bucket >= 0 && bucket < kBuckets) ++counts[bucket];
    }

    QList<int> sorted = counts;
    std::sort(sorted.begin(), sorted.end());
    const double ceiling = qMax(1, sorted.at(int(kBuckets * 0.97)));

    QVariantList heat;
    heat.reserve(kBuckets);
    for (int n : std::as_const(counts)) {
        heat.append(qMin(1.0, std::sqrt(n / ceiling)));
    }
    m_danmakuHeat = std::move(heat);
    emit danmakuHeatChanged();
}

void MpvPlayer::writeDanmaku() {
    if (m_danmaku.isEmpty() || m_danmakuKey.isEmpty()) return;
    if (m_danmakuWriter.isRunning()) { m_danmakuRewrite = true; return; }
    m_danmakuWriterKey = m_danmakuKey + m_danmakuMix;
    DanmakuOptions options = danmakuOptionsNow();
    options.simplify = m_danmakuSimplified;
    options.mix = m_danmakuMix;
    m_danmakuArea = DanmakuAss::areaPct(options);
    m_danmakuShare = options.shown;
    // a layout that keeps nothing must still clear the comments a shown track draws
    const bool clearsTrack = !m_danmakuFile.isEmpty();
    m_danmakuWriter.setFuture(QtConcurrent::run(
        [comments = m_danmaku, key = m_danmakuKey, opt = options, clearsTrack,
         dir = Settings::tempDir() + QStringLiteral("/danmaku")] {
            return DanmakuAss::writeFile(comments, key, opt, dir, clearsTrack);
        }));
}

void MpvPlayer::attachDanmakuTrack() {
    const DanmakuAss::Written written = m_danmakuWriter.future().resultCount() > 0 ? m_danmakuWriter.result() : DanmakuAss::Written();
    if (m_danmakuWriterKey != m_danmakuKey + m_danmakuMix) {
        logInfo() << "Danmaku" << "discarding a file written for another episode or other sources";
        return;
    }
    m_danmakuList.setDrawn(written.rows, written.of);
    for (DanmakuPart &part : m_danmakuParts) part.drawn = 0;
    if (written.of == m_danmaku.size())
        for (const int row : written.rows) ++m_danmakuParts[m_danmaku.at(row).part].drawn;
    m_danmakuLaidOut = true;
    emit danmakuCounted();
    if (written.path.isEmpty()) {
        if (m_ownDanmaku.isEmpty()) useBakedDanmaku();
        return;
    }
    // turned off while it was written; turning it on writes it again
    if (!danmakuShown()) { m_danmakuStale = true; return; }
    const QUrl file = QUrl::fromLocalFile(written.path);
    if (!m_fileLoaded || m_danmakuFile.isEmpty()) {
        const bool later = m_state == Stopped || !m_fileLoaded;
        logInfo() << "Danmaku" << "attaching" << written.path
                << (later ? "(queued until the file loads)" : "(now)");
        if (later) { m_danmakuQueued = file; return; }
        m_danmakuFile = file;
        addToMpv(file, tr("Danmaku"), QStringLiteral("danmaku"));
        syncDanmakuSubId();
        return;
    }
    if (m_liveDanmakuId == 0) {
        logInfo() << "Danmaku" << "mpv has not reported the track yet, which reads the new file";
        return;
    }
    const QByteArray id = QByteArray::number(qlonglong(m_liveDanmakuId));
    const char *args[] = {"sub-reload", id.constData(), nullptr};
    if (m_mpv.command(args) < 0)
        logWarn() << "Danmaku" << "sub-reload failed for track" << id;
}

void MpvPlayer::screenshot() {
    if (m_state == Stopped) return;
    m_shotLines << SubtitleFrame::of(m_subtitles);
    const char *args[] = {"screenshot", nullptr};
    m_mpv.command_async(args, kScreenshotReply);
}

namespace {

// what screenshot-raw gave; it lives as long as the node
QImage imageOf(const mpv_node &shot) {
    int64_t width = 0, height = 0, stride = 0;
    QByteArray format;
    const mpv_byte_array *pixels = nullptr;
    if (shot.format == MPV_FORMAT_NODE_MAP) {
        for (int i = 0; i < shot.u.list->num; ++i) {
            const char *key = shot.u.list->keys[i];
            const mpv_node &field = shot.u.list->values[i];
            if (!std::strcmp(key, "w"))           width  = field.u.int64;
            else if (!std::strcmp(key, "h"))      height = field.u.int64;
            else if (!std::strcmp(key, "stride")) stride = field.u.int64;
            else if (!std::strcmp(key, "format")) format = field.u.string;
            else if (!std::strcmp(key, "data"))   pixels = field.u.ba;
        }
    }
    if (width <= 0 || height <= 0 || !pixels || (format != "bgr0" && format != "bgra")) return {};
    return {static_cast<const uchar *>(pixels->data), int(width), int(height), qsizetype(stride),
            format == "bgra" ? QImage::Format_ARGB32 : QImage::Format_RGB32};
}

}

QImage MpvPlayer::frameNow() {
    const char *args[] = {"screenshot-raw", "scaled", nullptr};
    mpv_node frame{};
    if (m_mpv.command_ret(args, &frame) < 0) return {};
    const auto release = qScopeGuard([&frame] { mpv_free_node_contents(&frame); });
    return imageOf(frame).copy();
}

// where the video lies in a picture of the whole window
QRect MpvPlayer::shownIn(QSize window) const {
    const QRect whole(QPoint(), window);
    if (!m_frame.fit.isEmpty() || videoAspect() <= 0) return whole;
    QRectF shown(QPointF(), QSizeF(videoAspect(), 1).scaled(window, Qt::KeepAspectRatio) * (m_frame.zoom / 100.0));
    shown.moveCenter(QRectF(whole).center());
    // its edge is mixed with the black beside it
    return shown.toAlignedRect().adjusted(1, 1, -1, -1) & whole;
}

// as large as shown: in the file's own size mpv upscales it, for 0.2 s and 900 MB that it keeps
void MpvPlayer::takeFrame(const QString &tag, bool now) {
    if (m_state == Stopped || !m_fileLoaded || videoHeight() == 0 || m_frameTags.contains(tag)) return;
    if (!now) {
        m_frameTags << tag;
        const char *args[] = {"screenshot-raw", "scaled", nullptr};
        m_mpv.command_async(args, kFrameReply);
    } else if (const QImage picture = frameNow(); !picture.isNull()) {
        emit frameTaken(tag, picture.copy(shownIn(picture.size())));
    }
}

std::optional<QRect> MpvPlayer::insideBars(const QImage &shot) {
    const int w = shot.width(), h = shot.height();
    const auto grey = [&shot](int x, int y) { return qGray(reinterpret_cast<const QRgb *>(shot.constScanLine(y))[x]); };
    int black = 255;
    for (int y = 0; y < h; y += 8)
        for (int x = 0; x < w; x += 8) black = std::min(black, grey(x, y));
    // the share of a row or column that is more than the noise of black
    const auto lit = [&](bool row, int at, int from, int to) {
        int bright = 0, seen = 0;
        for (int i = from; i < to; i += 4, ++seen) bright += (row ? grey(i, at) : grey(at, i)) > black + 26;
        return seen > 0 ? double(bright) / seen : 0.0;
    };
    // how thick the bars on two opposite sides are, or -1
    const auto bar = [&](bool row, int size, int from, int to) {
        int before = 0, after = 0;
        while (before < size / 2 && lit(row, before, from, to) < 0.01) ++before;
        while (after < size / 2 && lit(row, size - 1 - after, from, to) < 0.01) ++after;
        const int thick = std::min(before, after), in = thick + 3 + size / 200;
        if (std::max(before, after) >= size / 2 || lit(row, in, from, to) < 0.35 || lit(row, size - 1 - in, from, to) < 0.35) return -1;
        // a line or two of the picture is blurred into them
        return thick < size / 100 ? 0 : thick + 1 + size / 540;
    };
    const int top = bar(true, h, 0, w), left = bar(false, w, std::max(top, 0), h - std::max(top, 0));
    // one pair of sides alone can tell that there are bars, but not that there are none
    if ((top < 0 && left <= 0) || (left < 0 && top <= 0)) return {};
    return QRect(std::max(left, 0), std::max(top, 0), w - 2 * std::max(left, 0), h - 2 * std::max(top, 0));
}

namespace {

// mpv's picture lacks the subtitles that the app draws
void addLines(const QString &path, const SubtitleFrame &lines) {
    QImage picture(path);
    if (picture.isNull()) return;
    if (picture.depth() < 32) picture.convertTo(QImage::Format_RGB32);
    SubtitlePicture::paintOn(picture, lines);
    QSaveFile file(path);
    const QByteArray kind = QFileInfo(path).suffix().toLower().toLatin1();
    // Qt's own 75 would show beside mpv's 90; for a PNG the number means its size alone
    if (!file.open(QIODevice::WriteOnly) || !picture.save(&file, kind.constData(), kind == "png" ? -1 : 95) || !file.commit())
        logWarn() << "Player" << "could not write the subtitles into" << path;
}

}

void MpvPlayer::onCommandReply(const mpv_event *event) {
    if (event->reply_userdata > kAddReply) {
        const quint64 ask = event->reply_userdata - kAddReply;
        const QUrl subtitle = m_subsAsked.take(ask), track = m_tracksAsked.take(ask);
        if (event->error >= 0) return;
        if (!subtitle.isEmpty()) {
            m_addedSubs.remove(subtitle);
            if (subtitle == m_danmakuFile) m_danmakuFile.clear();
            m_subtitles.mpvRefused(subtitle);
        }
        if (!track.isEmpty()) trackRefused(track);
        return;
    }
    if (event->reply_userdata == kBarsReply) {
        const QImage shot = event->error < 0 ? QImage() : imageOf(static_cast<const mpv_event_command *>(event->data)->result);
        findBars(m_barsAsShown && !shot.isNull() ? shot.copy(shownIn(shot.size())) : shot);
        return;
    }
    if (event->reply_userdata == kFrameReply) {
        const QString tag = m_frameTags.isEmpty() ? QString() : m_frameTags.takeFirst();
        const QImage picture = event->error < 0 ? QImage() : imageOf(static_cast<const mpv_event_command *>(event->data)->result);
        if (!picture.isNull()) emit frameTaken(tag, picture.copy(shownIn(picture.size())));
        return;
    }
    if (event->reply_userdata == kCopyReply) {
        const SubtitleFrame lines = m_copyLines.isEmpty() ? SubtitleFrame() : m_copyLines.takeFirst();
        const QImage shot = event->error < 0 ? QImage() : imageOf(static_cast<const mpv_event_command *>(event->data)->result).copy();
        m_shots.add(QtConcurrent::run([shot, lines] {
            if (shot.isNull()) return QImage();
            QImage picture = shot.convertToFormat(QImage::Format_RGB32);
            SubtitlePicture::paintOn(picture, lines);
            return picture.convertToFormat(QImage::Format_RGB888);
        })).then(this, [this](const QImage &picture) {
            if (!picture.isNull()) QGuiApplication::clipboard()->setImage(picture);
            showText(picture.isNull() ? tr("Could not copy the frame") : tr("Frame copied"), QStringLiteral("image"));
        });
        return;
    }
    if (event->reply_userdata != kScreenshotReply && event->reply_userdata != kScreenshotAgain) return;
    const SubtitleFrame lines = m_shotLines.isEmpty() ? SubtitleFrame() : m_shotLines.takeFirst();
    if (event->error < 0 && event->reply_userdata == kScreenshotReply) {
        // Windows may guard Pictures against programs it does not know
        Settings::leavePictures();
        m_mpv.set_property_async("screenshot-directory", Settings::picturesDir().toUtf8().constData());
        m_shotLines << lines;
        const char *args[] = {"screenshot", nullptr};
        m_mpv.command_async(args, kScreenshotAgain);
        return;
    }
    if (event->error < 0) {
        showText(tr("Could not take a screenshot"), QStringLiteral("camera"));
        return;
    }
    const mpv_node &result = static_cast<const mpv_event_command *>(event->data)->result;
    if (result.format == MPV_FORMAT_NODE_MAP)
        for (int i = 0; i < result.u.list->num; ++i)
            if (!std::strcmp(result.u.list->keys[i], "filename")
                && result.u.list->values[i].format == MPV_FORMAT_STRING) {
                const QString path = QString::fromUtf8(result.u.list->values[i].u.string);
                const auto tell = [this, path] {
                    const QDir folder = QFileInfo(path).dir();
                    const QString own = QDir(Settings::dataDir()).dirName() + QStringLiteral("\\") + folder.dirName();
                    showText(tr("Screenshot saved to %1").arg(folder == QDir(Settings::dataDir() + QStringLiteral("/pictures")) ? own : folder.dirName()),
                             QStringLiteral("camera"));
                    emit photoTaken(path);
                };
                if (lines.lines[0].cues.isEmpty() && lines.lines[1].cues.isEmpty()) tell();
                else m_shots.add(QtConcurrent::run([path, lines] { addLines(path, lines); })).then(this, tell);
                return;
            }
    showText(tr("Screenshot saved"), QStringLiteral("camera"));
}

void MpvPlayer::copyFrame() {
    if (m_state == Stopped) return;
    m_copyLines << SubtitleFrame::of(m_subtitles);
    const char *args[] = {"screenshot-raw", "subtitles", nullptr};
    m_mpv.command_async(args, kCopyReply);
}

void MpvPlayer::cycleABLoop() {
    if (m_state == Stopped) return;
    const char *args[] = {"ab-loop", nullptr};
    m_mpv.command_async(args);
    // mpv's ab-loop sets the start, then the end, then clears both
    showText(m_loopA < 0 ? tr("Loop start set") : m_loopB < 0 ? tr("Loop end set") : tr("Loop off"), QStringLiteral("repeat"));
}

void MpvPlayer::setSpeedBoost(bool on) {
    if (m_speedBoost == on) return;
    m_speedBoost = on;
    if (on && m_smoothing) {
        letCatchUp(false);
        matchSound();
    }
    m_mpv.set_property_async("speed", static_cast<double>(m_speed) * (on ? 2 : 1));
    if (!on) slowedDown();
    emit speedChanged();
}

namespace {
std::vector<const char *> argv(const QList<QByteArray> &args) {
    std::vector<const char *> list;
    for (const QByteArray &arg : args) list.push_back(arg.constData());
    list.push_back(nullptr);
    return list;
}
}

void MpvPlayer::commandAsync(const QList<QByteArray> &args) {
    std::vector<const char *> list = argv(args);
    m_mpv.command_async(list.data());
}

void MpvPlayer::askPasses(std::function<void(const QByteArray &)> answer) {
    if (m_mpv.ask_string("vo-passes", kPassesReply) >= 0) m_passesAsked.enqueue(std::move(answer));
    else answer({});
}

std::optional<int64_t> MpvPlayer::intProperty(const char *name) const {
    int64_t value = 0;
    return m_mpv.get_int64(name, value) ? std::optional(value) : std::nullopt;
}

std::optional<double> MpvPlayer::doubleProperty(const char *name) const {
    double value = 0;
    return m_mpv.get_double(name, value) ? std::optional(value) : std::nullopt;
}

QSize MpvPlayer::screenSize() const {
    const QScreen *screen = window() ? window()->screen() : nullptr;
    return screen ? (QSizeF(screen->size()) * screen->devicePixelRatio()).toSize() : QSize();
}

bool MpvPlayer::steady() const {
    return m_state == Playing && !m_buffering && !m_speedBoost && !m_resting && window()
           && window()->isExposed();
}

// only what changed, as the rest reads from mpv and the page waits until its picture is drawn
void MpvPlayer::applyPicture() {
    QVariantMap picture;
    if (!m_comparing) {
        picture = Settings::instance().picture();
        const auto add = [&picture](const char *name, int more) {
            picture[QLatin1String(name)] = qBound(-100, picture.value(QLatin1String(name)).toInt() + more, 100);
        };
        // gamma lifts what is dark and leaves black alone
        if (picture.value(QStringLiteral("tooDark")).toBool()) add("gamma", 20);
        // stretches 16 to 235 to full range, a gain of 255/219 less 16/219
        if (m_frame.greyBlacks) {
            add("contrast", 16);
            add("brightness", -7);
        }
    }
    const std::optional<QVariantMap> before = std::exchange(m_picture, picture);
    const auto changed = [&](const char *name) {
        return !before || before->value(QLatin1String(name)) != picture.value(QLatin1String(name));
    };
    for (const char *name : {"brightness", "contrast", "saturation", "gamma"})
        if (changed(name)) setMpvProperty(QLatin1String(name), picture.value(QLatin1String(name)).toInt());
    if (changed("deband")) setMpvProperty(QStringLiteral("deband"), picture.value(QStringLiteral("deband")).toBool());
    if (changed("upscaler")) m_upscaler.onPictureChanged();
    if (m_smoothWanted != Settings::instance().smoothMotion()) applySmoothMotion();
    // these rebuild shaders, so catching up stays on until sound and picture agree
    else if (changed("deband") || changed("upscaler")) letCatchUp(true);
}

void MpvPlayer::setComparing(bool on) {
    if (std::exchange(m_comparing, on) == on) return;
    emit comparingChanged();
    applyPicture();
}

QVariantMap MpvPlayer::frame() const {
    const TrackPrefs::Frame &frame = m_subtitles.prefs().frame;
    return {{"fit", frame.fit.isEmpty() ? QStringLiteral("whole") : frame.fit}, {"aspect", frame.aspect}, {"zoom", frame.zoom},
            {"rotate", frame.rotate}, {"deinterlace", frame.deinterlace}, {"greyBlacks", frame.greyBlacks}, {"bars", frame.bars},
            {"barsFound", !m_inside.isNull() ? QStringLiteral("cut") : m_barless ? QStringLiteral("none") : QString()}};
}

void MpvPlayer::setFrame(const QVariantMap &changes) {
    QVariantMap next = frame();
    next.insert(changes);
    if (next == frame()) return;
    const QString fit = next.value(QStringLiteral("fit")).toString();
    m_subtitles.prefs().frame = {fit == QLatin1String("whole") ? QString() : fit, next.value(QStringLiteral("aspect")).toString(),
                                 next.value(QStringLiteral("zoom")).toInt(), next.value(QStringLiteral("rotate")).toInt(),
                                 next.value(QStringLiteral("deinterlace")).toBool(), next.value(QStringLiteral("greyBlacks")).toBool(),
                                 next.value(QStringLiteral("bars")).toBool()};
    saveTrackPrefs();
    applyFrame();
    emit frameChanged();
}

void MpvPlayer::applyFrame() {
    const TrackPrefs::Frame now = m_subtitles.prefs().frame, before = std::exchange(m_frame, now);
    if (now == before) return;
    if (now.fit != before.fit) {
        setMpvProperty(QStringLiteral("keepaspect"), now.fit != QLatin1String("stretch"));
        setMpvProperty(QStringLiteral("panscan"), now.fit == QLatin1String("fill") ? 1.0 : 0.0);
    }
    if (now.zoom != before.zoom) setMpvProperty(QStringLiteral("video-zoom"), std::log2(now.zoom / 100.0));
    if (now.aspect != before.aspect) setMpvProperty(QStringLiteral("video-aspect-override"), now.aspect.isEmpty() ? QStringLiteral("no") : now.aspect);
    if (now.rotate != before.rotate) setMpvProperty(QStringLiteral("video-rotate"), now.rotate);
    if (now.deinterlace != before.deinterlace) setMpvProperty(QStringLiteral("deinterlace"), now.deinterlace);
    if (now.greyBlacks != before.greyBlacks) applyPicture();
    if (now.bars != before.bars) forgetBars();
    // a styled subtitle keeps to what shows of the picture
    setMpvProperty(QStringLiteral("sub-ass-force-margins"), now.fit == QLatin1String("fill") || now.zoom > 100);
    m_fills.store(!now.fit.isEmpty(), std::memory_order_relaxed);
    m_upscaler.onResized();
    checkDanmakuRoom();
}

QSizeF MpvPlayer::shownShare() const {
    const double shape = videoAspect(), window = height() > 0 ? width() / height() : 0;
    if (shape <= 0 || window <= 0 || m_frame.fit == QLatin1String("stretch")) return {1, 1};
    const double zoom = m_frame.zoom / 100.0, wide = shape / window;
    const bool cut = m_frame.fit == QLatin1String("fill");
    const double across = zoom * (cut ? std::max(1.0, wide) : std::min(1.0, wide)), down = zoom * (cut ? std::max(1.0, 1 / wide) : std::min(1.0, 1 / wide));
    // in hundredths, or every small change of the window would lay the danmaku out again
    const auto share = [](double size) { return std::round(100 / std::max(1.0, size)) / 100; };
    return {share(across), share(down)};
}

void MpvPlayer::placed(VideoFacts &video) const {
    video.fills = !m_frame.fit.isEmpty();
    video.turned = m_frame.rotate % 180 != 0;
    video.zoom = m_frame.fit == QLatin1String("stretch") ? 1 : m_frame.zoom / 100.0;
}

bool MpvPlayer::smoothMotionHelps(double fps, double refresh) {
    if (fps <= 0 || refresh <= 0) return false;
    const double ratio = refresh / fps;
    return std::abs(ratio - std::round(ratio)) > 0.03 && fps / refresh >= 0.12;
}

void MpvPlayer::forgetBars() {
    const bool known = !m_inside.isNull() || m_barless;
    m_inside = {};
    m_barless = false;
    m_barLooks = 0;
    applyBars();
    if (known) emit frameChanged();
    if (m_frame.bars) lookForBars();
    else m_barTimer.stop();
}

void MpvPlayer::lookForBars() {
    if (!m_frame.bars || !m_inside.isNull()) return;
    // a paused picture says the same each time
    if (m_resting || !m_fileLoaded || videoHeight() == 0 || (m_barLooks > 0 && m_state != Playing)) {
        m_barTimer.start(1000);
        return;
    }
    // a cut or tiny picture tells too little
    m_barsAsShown = m_frame.fit.isEmpty() && m_frame.zoom == 100 && m_composition.size().height() >= 480;
    const char *args[] = {"screenshot-raw", m_barsAsShown ? "scaled" : "video", nullptr};
    m_mpv.command_async(args, kBarsReply);
}

void MpvPlayer::findBars(const QImage &shot) {
    if (!m_frame.bars || !m_inside.isNull() || !m_fileLoaded) return;
    const bool barless = m_barless;
    if (const std::optional<QRect> inside = shot.isNull() ? std::nullopt : insideBars(shot)) {
        m_barless = *inside == shot.rect();
        if (!m_barless) {
            m_inside = QRectF(double(inside->x()) / shot.width(), double(inside->y()) / shot.height(),
                              double(inside->width()) / shot.width(), double(inside->height()) / shot.height());
            // the shot comes turned, while mpv cuts the picture as the file holds it
            int64_t turned = 0;
            m_mpv.get_int64("video-out-params/rotate", turned);
            for (; turned > 0; turned -= 90) m_inside = QRectF(m_inside.y(), 1 - m_inside.right(), m_inside.height(), m_inside.width());
        }
    }
    // a dark scene tells nothing, and an episode can open without the bars that the rest has
    const bool often = ++m_barLooks < 40;
    if (m_inside.isNull() && (often || !m_barless)) m_barTimer.start(often && !m_barless ? 1000 : 4000);
    applyBars();
    if (barless != m_barless || !m_inside.isNull()) emit frameChanged();
}

// a filter changes the picture's size, and mpv counts the cut in its pixels
void MpvPlayer::applyBars() {
    int64_t w = 0, h = 0;
    QString crop;
    if (!m_inside.isNull() && m_mpv.get_int64("video-out-params/w", w) && m_mpv.get_int64("video-out-params/h", h))
        crop = QStringLiteral("%1x%2+%3+%4").arg(qRound(m_inside.width() * double(w))).arg(qRound(m_inside.height() * double(h)))
                   .arg(qRound(m_inside.x() * double(w))).arg(qRound(m_inside.y() * double(h)));
    if (std::exchange(m_crop, crop) != crop) setMpvProperty(QStringLiteral("video-crop"), crop);
}

// composition mode hides the refresh rate from mpv
void MpvPlayer::applySmoothMotion() {
    m_smoothWanted = Settings::instance().smoothMotion();
    const QScreen *screen = window() ? window()->screen() : nullptr;
    const double refresh = screen ? screen->refreshRate() : 0;
    // without a file there is no rate, and the read would wait on mpv still making its window
    const double fps = m_fileLoaded ? doubleProperty("container-fps").value_or(0) : 0;
    const bool on = m_smoothWanted && m_fileLoaded && !m_resting && smoothMotionHelps(fps, refresh);
    if (on) {
        setMpvProperty(QStringLiteral("display-fps-override"), refresh);
        matchSound();
        setMpvProperty(QStringLiteral("interpolation"), true);
        setMpvProperty(QStringLiteral("tscale"), QStringLiteral("oversample"));
        m_lagTimer.start();
    } else if (m_smoothing) {
        m_lagTimer.stop();
        setMpvProperty(QStringLiteral("video-sync"), m_syncBaseline);
        setMpvProperty(QStringLiteral("interpolation"), m_interpolationBaseline);
        setMpvProperty(QStringLiteral("tscale"), m_tscaleBaseline);
        setMpvProperty(QStringLiteral("display-fps-override"), 0.0);
    }
    if (on != m_smoothing) logInfo() << "Player" << QStringLiteral("smooth motion %1 (%2 fps on %3 Hz)")
                                                      .arg(on ? QStringLiteral("on") : QStringLiteral("off"))
                                                      .arg(fps, 0, 'f', 2).arg(refresh, 0, 'f', 0);
    m_smoothing = on;
    // this rebuilds shaders, and an episode's first seconds hold pictures up
    letCatchUp(true, 14);
}

bool MpvPlayer::Drift::apart(double by, double speed, double early, double late) {
    // queued sound plays at the old speed, so the picture leads while a faster speed lasts
    return by > early || (by < -late && speed <= 1);
}

MpvPlayer::Drift::Cure MpvPlayer::Drift::look(double lag, double speed) {
    if (m_unheard > 0) {
        --m_unheard;
        return None;
    }
    // one look alone can be this far out
    const bool stalled = lag > 0.15 && !m_looks.isEmpty() && m_looks.last() > 0.15;
    m_looks << lag;
    if (m_looks.size() > 8) m_looks.removeFirst();
    // pictures are best skipped right after what held them up
    if (stalled) return Picture;
    const double usual = m_looks.size() < 8 ? 0 : middle(m_looks);
    if (!apart(lag, speed) || !apart(usual, speed)) return None;
    // skipped or held frames are seen, so they are only for gaps sound would take too long on
    return apart(lag, speed, 0.25, 0.3) && apart(usual, speed, 0.25, 0.3) ? Picture : Sound;
}

double MpvPlayer::Drift::middle(QList<double> of) {
    std::nth_element(of.begin(), of.begin() + of.size() / 2, of.end());
    return of.at(of.size() / 2);
}

// closes a lasting gap between sound and picture
void MpvPlayer::compareClocks() {
    QElapsedTimer reading;
    reading.start();
    const auto sound = doubleProperty("audio-pts"), picture = doubleProperty("time-pos"), avsync = doubleProperty("avsync");
    // mpv answers between two of its steps, and clocks read far apart say nothing
    if (!m_smoothing || m_speedBoost || m_state != Playing || !sound || !picture || !avsync || reading.elapsed() > 20) return;
    // in real seconds, not seconds of film
    const double gap = (*sound + m_audioDelay - *picture) / playbackSpeed(), told = *avsync / playbackSpeed();
    // how long mpv has a picture before it shows, learned while no time is wrong and nothing stalls
    if (std::abs(told) < 0.03 && gap < told) m_aheads << gap - told;
    if (m_aheads.size() > 240) m_aheads.removeFirst();
    const double lag = gap - Drift::middle(m_aheads);
    if (m_catchingUp) {
        m_drift.restart();
        if (m_catchLooks > 0) --m_catchLooks;
        else letCatchUp(Drift::apart(lag, playbackSpeed()), 0);
        return;
    }
    if (std::abs(lag) < 0.03) letSoundGive(kSoundGives);
    const Drift::Cure cure = m_drift.look(lag, playbackSpeed());
    const bool jump = cure == Drift::Picture;
    if (cure == Drift::None || (!jump && m_soundGives == kSoundHurries)) return;
    QStringList looks;
    for (const double by : m_drift.looks()) looks << QString::number(by * 1000, 'f', 0);
    (jump ? logInfo() : logDebug()) << "Player" << QStringLiteral("sound and picture apart, %1 (%2 ms in the last looks, at %3×)")
                                 .arg(jump ? QStringLiteral("the picture jumps") : QStringLiteral("the sound makes it up"), looks.join(QLatin1Char(' ')))
                                 .arg(playbackSpeed());
    if (jump) letCatchUp(true);
    else letSoundGive(kSoundHurries);
}

void MpvPlayer::letSoundGive(double percent) {
    if (std::exchange(m_soundGives, percent) != percent) setMpvProperty(QStringLiteral("video-sync-max-audio-change"), percent);
}

// a held 2x is left uncorrected, as the lag evens out after and mpv would keep its correction
void MpvPlayer::matchSound() {
    setMpvProperty(QStringLiteral("video-sync"), m_speedBoost ? QStringLiteral("display-resample-desync") : QStringLiteral("display-resample"));
}

// mpv needs a frame or two after slowing down to see that the sound overshoots
void MpvPlayer::slowedDown() {
    m_drift.restart(3);
    QTimer::singleShot(120, this, [this] {
        if (m_smoothing) matchSound();
    });
}

// with framedrop mpv skips and holds good pictures wherever Windows gives a wrong display time
void MpvPlayer::letCatchUp(bool on, int looks) {
    m_catchLooks = on ? looks : 0;
    if (std::exchange(m_catchingUp, on) != on) setMpvProperty(QStringLiteral("framedrop"), on ? m_framedropBaseline : QStringLiteral("no"));
}

void MpvPlayer::pickUpscaler(const QString &id) {
    m_upscaler.pick(id);
}

void MpvPlayer::frameStep(bool back) {
    if (m_state == Stopped) return;
    const char *args[] = {back ? "frame-back-step" : "frame-step", nullptr};
    m_mpv.command_async(args);
}

void MpvPlayer::deband(bool max) {
    if (max) {
        if (m_debandBeforeMax.isEmpty())
            for (const char *name : {"deband-iterations", "deband-threshold", "deband-range", "deband-grain"})
                m_debandBeforeMax.insert(QString::fromLatin1(name), QString::fromStdString(m_mpv.get_string(name)));
        setMpvProperty(QStringLiteral("deband-iterations"), 4);
        setMpvProperty(QStringLiteral("deband-threshold"), 80);
        setMpvProperty(QStringLiteral("deband-range"), 24);
        setMpvProperty(QStringLiteral("deband-grain"), 12);
    }
    Settings &settings = Settings::instance();
    const QString key = QStringLiteral("deband");
    const bool was = settings.picture().value(key).toBool();
    const bool on = max || !was;
    if (!on) {
        for (auto it = m_debandBeforeMax.cbegin(); it != m_debandBeforeMax.cend(); ++it)
            setMpvProperty(it.key(), it.value());
        m_debandBeforeMax.clear();
    }
    if (on != was) settings.setPicture({{key, on}});
    showText(max ? tr("Stripes smoothed at full strength") : on ? tr("Stripes smoothed") : tr("Stripes left as they are"), QStringLiteral("image"));
}

void MpvPlayer::applyAudioNormalization() {
    const char *add[]    = {"af", "add", "@normalize:lavfi=[dynaudnorm=f=75:g=25:p=0.55]", nullptr};
    const char *remove[] = {"af", "remove", "@normalize", nullptr};
    m_mpv.command_async(Settings::instance().normalizeAudio() ? add : remove);
}

void MpvPlayer::onMpvEvent() {
    while (true) {
        const mpv_event *event = m_mpv.wait_event();
        if (!event || event->event_id == MPV_EVENT_NONE) break;
        switch (event->event_id) {
        case MPV_EVENT_START_FILE:      onStartFile(); break;
        case MPV_EVENT_FILE_LOADED:     onFileLoaded(); break;
        case MPV_EVENT_END_FILE:        onEndFile(event); break;
        case MPV_EVENT_IDLE:            onIdle(); break;
        case MPV_EVENT_VIDEO_RECONFIG:  onVideoReconfig(); break;
        case MPV_EVENT_LOG_MESSAGE:     onLogMessage(event); break;
        case MPV_EVENT_PROPERTY_CHANGE: onPropertyChange(event); break;
        case MPV_EVENT_COMMAND_REPLY:   onCommandReply(event); break;
        case MPV_EVENT_GET_PROPERTY_REPLY:
            if (event->reply_userdata >= kSubLinesReply && event->error >= 0)
                takeLines(qint64(event->reply_userdata - kSubLinesReply), *static_cast<const mpv_event_property *>(event->data));
            if (event->reply_userdata == kPassesReply && !m_passesAsked.isEmpty())
                m_passesAsked.dequeue()(event->error < 0 ? QByteArray()
                    : QByteArray(*static_cast<char **>(static_cast<const mpv_event_property *>(event->data)->data)));
            break;
        case MPV_EVENT_SEEK:
        case MPV_EVENT_PLAYBACK_RESTART:
            m_upscaler.restartWatch();
            m_drift.restart(1);
            break;
        default: break;
        }
    }
}

void MpvPlayer::onStartFile() {
    m_openPending = false;
    m_upscaler.onStartFile();
    m_complaints.clear();
    m_videoSizeLogged = false;
    m_playNextEmitted = m_endSkipped = m_eofEmitted = false;
    m_opSkipTarget = -1;
    m_atEnd = false;
    m_streamFailed = false;
    m_danmakuFile.clear();
    m_liveDanmakuId = 0;
    m_bakedDanmakuIds.clear();
    m_bakedDanmaku = false;
    m_addedSubs.clear();
    m_subsAsked.clear();
    m_tracksAsked.clear();
    // reset-on-next-file has put mpv's own back
    m_places = {};
    m_fileLoaded = false;
    applyFrame();
    forgetBars();
    m_subtitles.closeFile();
    syncDanmakuSubId();
    m_stallTimer.stop();
    if (std::exchange(m_nextIn, -1) != -1) emit nextInChanged();
    m_videoPrefApplied = false;
    m_audioPrefApplied = false;
    m_delaysRestored = false;
    // reset-on-next-file zeroes it, which the observer can miss
    if (std::exchange(m_audioDelay, 0.0) != 0.0) emit audioDelayChanged();
    m_videoWidth.store(0, std::memory_order_relaxed);
    m_videoHeight.store(0, std::memory_order_relaxed);
    m_decodedHeight = 0;
    emit videoSizeChanged();
    m_time.store(0, std::memory_order_relaxed);
    m_duration.store(0, std::memory_order_relaxed);
    m_bufferedTime = 0;
    m_buffering = false;
    emit durationChanged();
    emit bufferingChanged();
    emit bufferedTimeChanged();
    emit timeChanged();
}

void MpvPlayer::onFileLoaded() {
    // the loaded file is the one before the latest open, which replaces it next
    if (m_openPending) return;
    if (!m_mainVideoUrl.isLocalFile()) m_roomTimer.start();
    // asked for after the load was told how to start
    const bool toggled = std::exchange(m_pauseToggled, false);
    const bool paused = toggled ? m_reloadPaused : m_mpv.get_string("pause") == "yes";
    if (toggled) m_mpv.set_property_async("pause", paused);
    m_reloadPaused = false;
    if (!std::exchange(m_loggedSettings, true))
        logInfo() << "Player" << QStringLiteral("mpv settings: video-sync %1, interpolation %2, framedrop %3, hwdec %4, deband %5, tls-verify %6")
                                     .arg(QString::fromStdString(m_mpv.get_string("video-sync")), QString::fromStdString(m_mpv.get_string("interpolation")),
                                          QString::fromStdString(m_mpv.get_string("framedrop")), QString::fromStdString(m_mpv.get_string("hwdec-current")),
                                          QString::fromStdString(m_mpv.get_string("deband")), QString::fromStdString(m_mpv.get_string("tls-verify")));
    m_fileLoaded = m_anyFileLoaded = true;
    m_state = paused ? Paused : Playing;
    if (m_state == Playing) Platform::keepDisplayAwake();
    applySmoothMotion();

    if (Settings::instance().normalizeAudio()) applyAudioNormalization();

    m_videoListModel.clear();
    m_lazyTracks.clear();
    if (!m_videosToBeAdded.isEmpty() && (m_videosToBeAdded.count() > 1 || !m_lockedVideos.isEmpty())) {
        m_videoListModel.append(m_videosToBeAdded[0].url,
                                m_videosToBeAdded[0].title,
                                m_videosToBeAdded[0].lang,
                                m_videosToBeAdded[0].height);
        for (int i = 1; i < m_videosToBeAdded.count(); i++)
            addVideo(m_videosToBeAdded[i]);
        for (const Video &locked : std::as_const(m_lockedVideos))
            m_videoListModel.appendLocked(locked.title, locked.height);
    }
    m_videosToBeAdded.clear();
    m_lockedVideos.clear();
    // a lazy row needs no id from mpv, and a reload may bring no track-list change after this
    restoreVideoPick();
    m_audioListModel.clear();
    for (int i = 0; i < m_audiosToBeAdded.size(); ++i)
        addAudio(m_audiosToBeAdded[i], i == 0, i > 0);
    m_audiosToBeAdded.clear();

    syncDanmakuSubId();
    if (const QUrl file = std::exchange(m_danmakuQueued, {}); !file.isEmpty()) {
        m_danmakuFile = file;
        addToMpv(file, tr("Danmaku"), QStringLiteral("danmaku"));
    }
    m_subtitles.fileLoaded(std::exchange(m_subtitlesToBeAdded, {}),
                           m_mainVideoUrl.isLocalFile() ? m_mainVideoUrl.toLocalFile() : QString(), m_playbackHeaders);
    applySubtitleTracks();
    restoreTrackPrefs();

    setLoading(false);
    emit fileLoaded();
    emit mpvStateChanged();

    ensureDanmaku();
    QTimer::singleShot(2000, this, [this, key = m_danmakuKey]() {
        if (key == m_danmakuKey) ensureDanmaku();
    });
    lookForDanmaku();
}

void MpvPlayer::ensureDanmaku() {
    if (m_state == Stopped || !danmakuShown()) return;
    // after a failed fetch only Reload or turning danmaku on tries again
    if (!m_danmakuFailed && !m_danmakuFetch.isRunning()) startDanmakuFetch();
    if (m_danmakuFile.isEmpty() && !m_danmakuWriter.isRunning()) writeDanmaku();
}

void MpvPlayer::onEndFile(const mpv_event *event) {
    auto *ef = static_cast<mpv_event_end_file *>(event->data);
    if (m_openPending) return;
    const auto reason = static_cast<mpv_end_file_reason>(ef->reason);
    m_stallTimer.stop();
    setLoading(false);
    if (std::exchange(m_nextIn, -1) != -1) emit nextInChanged();
    // with no file left mpv reports no end to the buffering
    if (std::exchange(m_buffering, false)) emit bufferingChanged();
    if (reason == MPV_END_FILE_REASON_STOP) {
        m_time.store(0, std::memory_order_relaxed);
        m_duration.store(0, std::memory_order_relaxed);
        m_bufferedTime = 0;
        emit timeChanged();
        emit durationChanged();
        emit bufferedTimeChanged();
        m_subtitles.closeFile();
    }
    if (reason == MPV_END_FILE_REASON_ERROR) {
        logWarn() << "Player" << "mpv ended the file:" << mpv_error_string(ef->error);
        reportStreamFailure(tr("the stream could not load"));
    } else if (reason == MPV_END_FILE_REASON_EOF && endOfFileIsNew()) {
        if (endedEarly()) reportStreamFailure(tr("the stream ended early"));
        else emit playNext();
    }
}

void MpvPlayer::reportStreamFailure(const QString &reason) {
    if (std::exchange(m_streamFailed, true)) return;
    m_streamFailedAtMs = QDateTime::currentMSecsSinceEpoch();
    m_stallTimer.stop();
    const double at = preciseTime();
    logWarn() << "Player" << "Stream failed at" << QString::number(at, 'f', 1) + "s:" << reason;
    emit streamFailed(reason, at, m_openGeneration);
}

// short from opening or under 20 s ahead, until a minute ahead or whole
bool MpvPlayer::Shortage::update(qint64 nowMs, bool opening, double ahead, double bufferedTo, double duration) {
    const bool whole = duration <= 0 || bufferedTo >= duration - 5;
    // nobody asks while nothing downloads, so what it knew is about another time
    if (nowMs - std::exchange(m_askedAtMs, nowMs) > 5000) m_sinceMs = 0;
    if (m_sinceMs == 0) {
        m_floor = qMax(m_floor, qMin(ahead - 5, 20.0));
        if (!opening && (whole || ahead >= m_floor)) return false;
        m_sinceMs = nowMs;
        m_mark = -1;
    }
    if (bufferedTo != m_mark) {
        m_mark = bufferedTo;
        m_movedAtMs = nowMs;
    }
    // after 30 s downloads get a try, as a host may never send much faster than it plays
    if (!opening && (whole || ahead >= 60 || (ahead >= 10 && nowMs - m_sinceMs >= 30000))) {
        m_sinceMs = 0;
        m_floor = qMin(ahead - 5, 20.0);
        return false;
    }
    // a stream that gets nothing even with the line to itself has another trouble
    return nowMs - m_movedAtMs < 30000;
}

bool MpvPlayer::shortOfVideo(bool opening) {
    return m_shortage.update(QDeadlineTimer::current().deadline(), opening || m_isLoading,
                             (m_bufferedTime - preciseTime()) / playbackSpeed(), m_bufferedTime, preciseDuration());
}

bool MpvPlayer::progressing() const {
    return m_state == Playing && !m_buffering
           && QDateTime::currentMSecsSinceEpoch() - m_progressAtMs < 4000;
}

// keep-open parks a dead stream on its last frame
bool MpvPlayer::endedEarly() {
    const double duration = preciseDuration(), time = preciseTime();
    if (duration <= 60 || duration - time <= 15) return false;
    if (m_earlyEndAt >= 0 && std::abs(time - m_earlyEndAt) < 3) {
        m_earlyEndAt = -1;
        return false;
    }
    m_earlyEndAt = time;
    return true;
}

bool MpvPlayer::nextPreviewUrl() {
    if (m_previewUrls.size() < 2) return false;
    m_previewUrls.removeFirst();
    logInfo() << "Player" << "the seek preview gets nothing from the smallest clarity and takes the next";
    return true;
}

void MpvPlayer::noteSkippedSegment(const QString &segment) {
    logWarn() << "Player" << "a segment is missing on the server, played past:" << segment;
    m_upscaler.restartWatch();
}

void MpvPlayer::onIdle() {
    Platform::allowDisplaySleep();
    m_state = Stopped;
    emit mpvStateChanged();
}

void MpvPlayer::onVideoReconfig() {
    int64_t width = 0, height = 0, decoded = 0;
    if (!m_mpv.get_int64("dwidth", width) || !m_mpv.get_int64("dheight", height)) return;
    // Video Super Resolution is a filter, so it raises dheight too
    m_decodedHeight = m_mpv.get_int64("height", decoded) ? int(decoded) : int(height);

    // a picture on its side, turned by its file or by the user, is as wide as it says it is high
    if (int64_t turn = 0; m_mpv.get_int64("video-out-params/rotate", turn) && turn % 180 != 0) std::swap(width, height);
    const int w = int(width);
    const int h = int(height);
    m_videoWidth.store(w, std::memory_order_relaxed);
    m_videoHeight.store(h, std::memory_order_relaxed);
    emit videoSizeChanged();
    m_composition.takeSwapchain();
    m_upscaler.apply();
    applyBars();
    checkDanmakuRoom();

    const QSizeF item = size();
    // a window resize reconfigures too, which only matters when digging
    if (h > 0 && item.height() > 0)
        Log(std::exchange(m_videoSizeLogged, true) ? LogListModel::Debug : LogListModel::Info)
                  << "Player" << QStringLiteral("%1x%2 (%3) into %4x%5 (%6)")
                              .arg(w).arg(h).arg(double(w) / h, 0, 'f', 3)
                              .arg(int(item.width())).arg(int(item.height()))
                              .arg(item.width() / item.height(), 0, 'f', 3);
}

static bool isDecoderNoise(const QString &text) {
    static const char *ignored[] = {
        "Reserved SBR extensions is not implemented",
        "upload a sample of this file",
        "ffmpeg-devel",
        "illegal icc",
        "illegal iid",
        "border_position non monotone",
        "may have been wrapped",
        "Failed to query swap chain's output information",
        "No key binding found for key",
        "CUDA hwdec only works with",
        "dst->params.blit_dst",
        "for texture: ../",
        "Backtrace:",
    };
    for (const char *needle : ignored)
        if (text.contains(QLatin1String(needle), Qt::CaseInsensitive)) return true;
    if (text.size() > 1 && text[0] == QLatin1Char('#') && text[1].isDigit()) return true;
    return false;
}

void MpvPlayer::onLogMessage(const mpv_event *event) {
    auto *msg = static_cast<mpv_event_log_message *>(event->data);
    if (m_fileLoaded && msg->text) {
        static const QRegularExpression skip(QStringLiteral(R"(Segment (\d+) of playlist (\d+) failed too many times)"));
        if (const auto match = skip.match(QString::fromUtf8(msg->text)); match.hasMatch()) {
            if (m_previewOpens) emit previewSkipped();
            else                noteSkippedSegment(match.captured(2) + QLatin1Char(':') + match.captured(1));
        }
    }
    // errors and warnings always; the rest only arrives while the verbose mpv log is on
    const auto level = m_previewOpens && QByteArrayView(msg->text).startsWith("hls: ") ? LogListModel::Debug
                     : msg->log_level <= MPV_LOG_LEVEL_ERROR ? LogListModel::Error
                     : msg->log_level <= MPV_LOG_LEVEL_WARN  ? LogListModel::Warning : LogListModel::Debug;
    auto msgText = QString::fromUtf8(msg->text).trimmed();
    if (msgText.isEmpty() || isDecoderNoise(msgText)) return;
    // a broken stream says the same few things thousands of times a minute
    static const QRegularExpression number(QStringLiteral("\\d+"));
    if (m_complaints.size() > 500) m_complaints.clear();
    const int times = ++m_complaints[QString(msgText).replace(number, QStringLiteral("#"))];
    if (times > 2 && times != 10 && times != 100 && times != 1000 && times != 10000) return;
    if (times > 2) msgText += QStringLiteral(" (%1 like it by now)").arg(times);
    Log(level) << "Player" << QStringLiteral("mpv:") << msgText;
}

void MpvPlayer::onPropertyChange(const mpv_event *event) {
    auto *prop = static_cast<mpv_event_property *>(event->data);
    if (event->reply_userdata >= kSubTextObserved) {
        const size_t place = event->reply_userdata - kSubTextObserved;
        // the list grows as mpv reads on, and is asked for once per line
        if (m_readOut[place] && m_places[place])
            m_mpv.ask_node(place == 0 ? "sub-lines" : "secondary-sub-lines", kSubLinesReply + uint64_t(m_places[place]->track));
        return;
    }
    if (prop->data == nullptr) return;

    const Mpv::Node &value = *static_cast<Mpv::Node *>(prop->data);
    if (value.type() == MPV_FORMAT_NONE) return;

    switch (static_cast<Observed>(event->reply_userdata)) {
    case Observed::PlaybackTime:
        onPlaybackTime(static_cast<double>(value));
        break;

    case Observed::Duration:
        m_duration.store(static_cast<double>(value), std::memory_order_relaxed);
        emit durationChanged();
        rebuildDanmakuHeat();
        lookForDanmaku();
        break;

    case Observed::AudioDelay:
        if (value.type() == MPV_FORMAT_DOUBLE) {
            const double delay = static_cast<double>(value);
            if (!qFuzzyCompare(m_audioDelay + 1.0, delay + 1.0)) {
                m_audioDelay = delay;
                emit audioDelayChanged();
            }
        }
        break;

    case Observed::Pause:
        if (value && m_state == Playing) {
            m_state = Paused;
            Platform::allowDisplaySleep();
        } else if (!value && m_state == Paused) {
            m_state = Playing;
            // the sound device starts some 0.2 s after the picture, which has to wait for it
            if (m_smoothing) letCatchUp(true);
            Platform::keepDisplayAwake();
        }
        emit mpvStateChanged();
        break;

    case Observed::PausedForCache:
        m_buffering = bool(value);
        emit bufferingChanged();
        if (m_buffering && m_fileLoaded) {
            m_stallMark = m_bufferedTime;
            m_stallTimer.start();
        } else {
            m_stallTimer.stop();
            if (m_smoothing) letCatchUp(true);
        }
        break;

    case Observed::CacheEnd:
        m_bufferedTime = value.type() == MPV_FORMAT_DOUBLE ? static_cast<double>(value) : 0;
        emit bufferedTimeChanged();
        break;

    case Observed::EofReached:
        m_atEnd = bool(value);
        if (value && !m_openPending && endOfFileIsNew()) {
            if (endedEarly()) reportStreamFailure(tr("the stream ended early"));
            else emit playNext();
        }
        break;

    case Observed::Speed:
        // a held 2x ends in seconds, too soon for another step
        if (!m_speedBoost) m_upscaler.onSpeedChanged();
        break;

    case Observed::ChapterList: {
        QVariantList chapters;
        if (value.type() == MPV_FORMAT_NODE_ARRAY)
            for (const Mpv::Node &chapter : value) {
                if (chapter.type() != MPV_FORMAT_NODE_MAP) continue;
                double time = -1;
                QString title;
                const mpv_node_list *map = chapter.list();
                for (int i = 0; i < map->num; i++) {
                    const mpv_node &field = map->values[i];
                    if (strcmp(map->keys[i], "time") == 0 && field.format == MPV_FORMAT_DOUBLE) time = field.u.double_;
                    else if (strcmp(map->keys[i], "title") == 0 && field.format == MPV_FORMAT_STRING)
                        title = QString::fromUtf8(field.u.string);
                }
                if (time >= 0) chapters.append(QVariantMap{{"time", time}, {"title", title}});
            }
        if (chapters != m_chapters) {
            m_chapters = chapters;
            emit chaptersChanged();
        }
        break;
    }

    case Observed::LoopA:
    case Observed::LoopB: {
        const double point = value.type() == MPV_FORMAT_DOUBLE ? static_cast<double>(value) : -1;
        (static_cast<Observed>(event->reply_userdata) == Observed::LoopA ? m_loopA : m_loopB) = point;
        emit abLoopChanged();
        break;
    }

    case Observed::AudioId:
        if (value.type() == MPV_FORMAT_INT64)
            m_audioListModel.setCurrentId(static_cast<int64_t>(value));
        break;

    case Observed::VideoId:
        if (value.type() == MPV_FORMAT_INT64)
            m_videoListModel.setCurrentId(static_cast<int64_t>(value));
        break;

    case Observed::TrackList:
        parseTrackList(value);
        break;
    }
}

void MpvPlayer::onPlaybackTime(double time) {
    if (!std::isfinite(time)) return;
    const double before = m_time.load(std::memory_order_relaxed);
    if (time == before) return;
    m_time.store(time, std::memory_order_relaxed);
    m_subtitles.setTime(time);
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    m_progressAtMs = now;
    if (m_streamFailed && now - m_streamFailedAtMs > 30000 && progressing()) m_streamFailed = false;
    // mpv reports every frame, and time reads whole seconds
    if (qint64(time) != qint64(before)) emit timeChanged();
    applyAutoSkip(time);
}

bool MpvPlayer::endOfFileIsNew() {
    if (m_eofEmitted) return false;
    if (m_playNextEmitted && !(m_endSkipped && Settings::instance().afterEpisode() != 0)) return false;
    m_eofEmitted = m_playNextEmitted = true;
    return true;
}

void MpvPlayer::applyAutoSkip(double time) {
    const double duration = preciseDuration();

    // per part like the control bar, as AniSkip often finds only one of the two
    const int64_t edLength = hasED() ? m_aniEDLength : m_EDLength;
    const bool hasOutro = edLength > 0 && edLength < duration;
    double endAt = duration;
    if (hasOutro && time > duration - edLength - 60
        && (hasED() ? Settings::instance().aniskipAuto() : m_skipED))
        endAt = duration - edLength;
    if (m_playNextEmitted && duration > 0 && time < endAt - 2) m_playNextEmitted = m_endSkipped = m_eofEmitted = false;
    // if the next episode never opened, going back before Up next rearms the ending
    if (m_endSkipped && !m_playNextEmitted && hasOutro && time < duration - edLength - 12) m_endSkipped = false;
    const int nextIn = duration > 0 && !m_playNextEmitted && endAt - time <= 60
                     ? int(std::ceil(std::max(0.0, endAt - time) / playbackSpeed())) : -1;
    if (nextIn != m_nextIn) {
        m_nextIn = nextIn;
        emit nextInChanged();
    }
    if (!m_playNextEmitted && duration > 0 && time >= endAt) {
        m_playNextEmitted = true;
        // the skip is counted only when another episode is picked, as the user may still watch it
        m_endSkipped = endAt < duration - 0.5;
        // Stop goes on to the file's own end, which reports itself
        if (m_endSkipped && Settings::instance().afterEpisode() == 2) seek(duration);
        else emit playNext();
        return;
    }

    const int64_t opStart = hasOP() ? m_aniOPStart : m_OPStart;
    const int64_t opEnd   = opStart + (hasOP() ? m_aniOPLength : m_OPLength);
    // once past a skipped opening, going back into it plays it
    if (time >= opEnd && opEnd == m_opSkipTarget && std::exchange(m_opSkipPassed, opEnd) != opEnd) emit openingPassedChanged();
    if (opEnd > opStart && time >= opStart && time < opEnd && opEnd <= duration && opEnd != m_opSkipPassed
        && (hasOP() ? Settings::instance().aniskipAuto() : m_skipOP)) {
        // the seek lands frames later, and each repeat would reset the decoder again
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (opEnd == m_opSkipTarget && now - m_opSkipAtMs < 1000) return;
        m_opSkipTarget = opEnd;
        m_opSkipAtMs = now;
        seek(opEnd, true);
    }
}

static QUrl externalTrackUrl(const QString &raw) {
    const QUrl parsed(raw);
    if (parsed.scheme().size() > 1) return parsed;
    return QUrl::fromLocalFile(QDir::fromNativeSeparators(raw));
}

struct TrackInfo {
    QString type;
    int64_t id = -1;
    QString title, lang, codec;
    QUrl    url;
    int64_t w = 0, h = 0;
    int64_t channels = 0, bitrate = 0;
    double  fps = 0.0;
};

QString prettyCodec(const QString &codec) {
    if (codec.isEmpty()) return {};
    static const QMap<QString, QString> names{
        {"aac", "AAC"},   {"ac3", "AC3"},   {"eac3", "E-AC3"}, {"truehd", "TrueHD"},
        {"dts", "DTS"},   {"opus", "Opus"}, {"vorbis", "Vorbis"}, {"flac", "FLAC"},
        {"mp3", "MP3"},
    };
    if (const QString name = names.value(codec.toLower()); !name.isEmpty()) return name;
    if (codec.startsWith(QLatin1String("pcm"), Qt::CaseInsensitive)) return QStringLiteral("PCM");
    return codec.toUpper();
}

QString channelLayout(int64_t channels) {
    switch (channels) {
    case 0:  return {};
    case 1:  return MpvPlayer::tr("mono");
    case 2:  return MpvPlayer::tr("stereo");
    case 6:  return QStringLiteral("5.1");
    case 8:  return QStringLiteral("7.1");
    default: return MpvPlayer::tr("%1 channels").arg(channels);
    }
}

QString externalBaseName(const QUrl &url) {
    if (url.isEmpty()) return {};
    return QFileInfo(url.isLocalFile() ? url.toLocalFile() : url.path()).completeBaseName();
}

// shown is the list's text; the plain form is what saved picks match
QString trackLabel(const TrackInfo &t, bool shown = false) {
    const QString lang = shown ? TrackLanguage::displayName(t.lang) : t.lang;
    const QString sep = shown ? QStringLiteral(" · ") : QStringLiteral(" - ");
    const bool isVideo = t.type == QLatin1String("video");
    const QString name = !t.title.isEmpty() ? t.title : externalBaseName(t.url);
    QString label;

    if (isVideo) {
        QString resolution;
        if (t.w > 0 && t.h > 0) {
            resolution = QString("%1×%2").arg(t.w).arg(t.h);
            if (t.fps > 0) resolution += QString(" %1 fps").arg(t.fps);
        }
        if (resolution.isEmpty()) resolution = prettyCodec(t.codec);
        label = (!name.isEmpty() && !resolution.isEmpty()) ? QString("%1 [%2]").arg(name, resolution)
              : name.isEmpty()                             ? resolution
                                                           : name;
        if (!lang.isEmpty())
            label = label.isEmpty() ? lang : shown ? label + sep + lang : QString("%1 (%2)").arg(label, lang);
        if (t.bitrate > 0) {
            if (!label.isEmpty()) label += sep;
            label += QString("%1 kbps").arg(t.bitrate / 1000);
        }
        return label.isEmpty() ? MpvPlayer::tr("Video %1").arg(t.id) : label;
    }

    if (!name.isEmpty()) {
        const bool isCode = name.compare(t.lang, Qt::CaseInsensitive) == 0;
        const bool same = lang.isEmpty() || isCode || name.compare(lang, Qt::CaseInsensitive) == 0;
        label = !same ? (shown ? name + sep + lang : QString("%1 [%2]").arg(name, lang))
              : isCode && lang != t.lang ? lang : name;
    } else {
        QStringList parts;
        if (const QString codec = prettyCodec(t.codec); !codec.isEmpty()) parts << codec;
        if (const QString channels = channelLayout(t.channels); !channels.isEmpty()) parts << channels;
        const QString description = parts.join(QChar(' '));
        label = lang.isEmpty()         ? description
              : description.isEmpty()  ? lang
                                       : lang + sep + description;
    }

    if (t.bitrate > 0) {
        if (!label.isEmpty()) label += sep;
        label += QString("%1 kbps").arg(t.bitrate / 1000);
    }
    return label.isEmpty() ? MpvPlayer::tr("Audio %1").arg(t.id) : label;
}

void MpvPlayer::parseTrackList(const Mpv::Node &trackList) {
    QList<Subtitle> subtitles;
    QString spoken;
    m_bakedDanmakuIds.clear();
    for (const Mpv::Node &track : trackList) {
        try {
            QString trackType = static_cast<const char *>(track["type"]);
            TrackListModel *listModel = nullptr;

            const bool isSubtitle = trackType == "sub";
            if (trackType == "audio") listModel = &m_audioListModel;
            else if (trackType == "video") listModel = &m_videoListModel;
            else if (!isSubtitle) continue;

            int64_t id = -1;
            QString title, lang, codec;
            QUrl url;
            bool hlsVariant = false, selected = false, forced = false, preferred = false;
            double fps = 0.0;
            int64_t bitrate = 0, w = 0, h = 0, channels = 0, stream = -1;

            auto map = track.list();
            for (int i = 0; i < map->num; i++) {
                const char *key = map->keys[i];
                mpv_node &v = map->values[i];

                if (strcmp(key, "id") == 0 && v.format == MPV_FORMAT_INT64)
                    id = v.u.int64;
                else if (strcmp(key, "title") == 0 && v.format == MPV_FORMAT_STRING)
                    title = QString::fromUtf8(v.u.string);
                else if (strcmp(key, "lang") == 0 && v.format == MPV_FORMAT_STRING)
                    lang = QString::fromUtf8(v.u.string);
                else if (strcmp(key, "external-filename") == 0 && v.format == MPV_FORMAT_STRING)
                    url = externalTrackUrl(QString::fromUtf8(v.u.string));
                else if (strcmp(key, "demux-fps") == 0 && v.format == MPV_FORMAT_DOUBLE)
                    fps = v.u.double_;
                else if ((strcmp(key, "demux-bitrate") == 0 || strcmp(key, "hls-bitrate") == 0) && v.format == MPV_FORMAT_INT64) {
                    if (bitrate == 0) bitrate = v.u.int64;
                    if (key[0] == 'h') hlsVariant = true;
                }
                else if (strcmp(key, "demux-w") == 0 && v.format == MPV_FORMAT_INT64)
                    w = v.u.int64;
                else if (strcmp(key, "demux-h") == 0 && v.format == MPV_FORMAT_INT64)
                    h = v.u.int64;
                else if (strcmp(key, "codec") == 0 && v.format == MPV_FORMAT_STRING)
                    codec = QString::fromUtf8(v.u.string);
                else if (strcmp(key, "demux-channel-count") == 0 && v.format == MPV_FORMAT_INT64)
                    channels = v.u.int64;
                else if (strcmp(key, "ff-index") == 0 && v.format == MPV_FORMAT_INT64)
                    stream = v.u.int64;
                else if (v.format == MPV_FORMAT_FLAG && v.u.flag) {
                    if (strcmp(key, "selected") == 0) selected = true;
                    else if (strcmp(key, "forced") == 0) forced = true;
                    else if (strcmp(key, "default") == 0) preferred = true;
                }
            }

            if (id <= 0) continue;

            if (isSubtitle && !url.isEmpty())
                if (const auto given = m_addedSubs.find(url); given != m_addedSubs.end()) {
                    *given = id;
                    if (url == m_danmakuFile) m_liveDanmakuId = id;
                    else                      m_subtitles.mpvHas(url, id, codec);
                    continue;
                }

            if (!url.isEmpty() && !title.isEmpty()) {
                const QString suffix =
                    QFileInfo(url.isLocalFile() ? url.toLocalFile() : url.path()).suffix();
                if (!suffix.isEmpty()) {
                    if (title.compare(suffix, Qt::CaseInsensitive) == 0)
                        title.clear();
                    else if (title.endsWith(QLatin1Char('.') + suffix, Qt::CaseInsensitive))
                        title.chop(suffix.size() + 1);
                }
            }

            if (isSubtitle) {
                if (url.isEmpty() && title.startsWith(QLatin1String("Danmaku"))) {
                    m_bakedDanmakuIds << id;
                    continue;
                }
                Subtitle row;
                row.id = row.track = id;
                // a file beside the video, which mpv found by its name
                if (url.isLocalFile()) { row.origin = Subtitle::Site; row.url = url; }
                row.title = title;
                row.lang = TrackLanguage::of(lang, title);
                row.codec = codec;
                row.stream = int(stream);
                row.forced = forced;
                row.preferred = preferred;
                subtitles << row;
                continue;
            }
            if (listModel == &m_audioListModel && selected) spoken = lang;

            const QUrl rowUrl = url.isEmpty() && listModel == &m_videoListModel && !hlsVariant ? m_mainVideoUrl : url;
            if (!rowUrl.isEmpty())
                listModel->setId(rowUrl, id);

            const TrackInfo info{trackType, id, title, lang, codec, url, w, h, channels, bitrate, fps};
            const bool derived = title.isEmpty();
            const QString label = trackLabel(info);
            const QString shown = trackLabel(info, true);

            if (listModel->indexForId(id) < 0)
                listModel->append(id, label, lang, derived, shown);
            else if (!listModel->hasFinalTitle(id))
                listModel->updateById(id, label, derived, shown);

            listModel->setStats(id, static_cast<int>(h), fps, static_cast<int>(bitrate));

        } catch (const std::exception &e) {
            logDebug() << "Player" << QStringLiteral("mpv:") << e.what();
        }
    }
    m_videoListModel.sortByQuality(true);
    m_audioListModel.sortByQuality(false);

    // with no tracks the read would wait on mpv's window and hold up the first frame
    auto syncSelection = [this](const char *prop, TrackListModel &model) {
        if (int64_t id = 0; model.count() > 0 && m_mpv.get_int64(prop, id)) model.setCurrentId(id);
    };
    syncSelection("vid", m_videoListModel);
    syncSelection("aid", m_audioListModel);

    m_subtitles.setVideoTracks(subtitles);
    m_subtitles.setAudioLanguage(spoken);
    syncDanmakuSubId();
    applySubtitleTracks();
    restoreTrackPrefs();
}

void MpvPlayer::setMpvProperty(const QString &name, const QVariant &value) {
    QByteArray nameData = name.toLatin1();
    switch (value.typeId()) {
    case QMetaType::Bool:
        m_mpv.set_property_async(nameData.constData(), value.toBool());
        break;
    case QMetaType::Int:
    case QMetaType::Long:
    case QMetaType::LongLong:
        m_mpv.set_property_async(nameData.constData(), value.toLongLong());
        break;
    case QMetaType::Float:
    case QMetaType::Double:
        m_mpv.set_property_async(nameData.constData(), value.toDouble());
        break;
    case QMetaType::QByteArray: {
        QByteArray v = value.toByteArray();
        m_mpv.set_property_async(nameData.constData(), v.constData());
        break;
    }
    case QMetaType::QString: {
        QByteArray v = value.toString().toUtf8();
        m_mpv.set_property_async(nameData.constData(), v.constData());
        break;
    }
    }
}

void MpvPlayer::showText(const QString &text, const QString &icon, double level) {
    emit osdMessage(text, icon, level);
}

void MpvPlayer::setResting(bool resting) {
    if (std::exchange(m_resting, resting) == resting) return;
    emit restingChanged();
    applySmoothMotion();
    m_upscaler.onPictureChanged();
}

void MpvPlayer::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size()) {
        m_composition.itemResized();
        checkDanmakuRoom();
    }
    update();
}

void MpvPlayer::itemChange(ItemChange change, const ItemChangeData &value) {
    QQuickItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged) update();
}

QSGNode *MpvPlayer::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    const QRectF rect = boundingRect();
    if (rect.isEmpty()) {
        delete old;
        return nullptr;
    }
    if (!m_composition.shown()) {
        auto *node = dynamic_cast<QSGSimpleRectNode *>(old);
        if (!node) {
            delete old;
            node = new QSGSimpleRectNode(rect, Qt::black);
        }
        node->setRect(rect);
        return node;
    }
    auto *node = dynamic_cast<HoleNode *>(old);
    if (!node) {
        delete old;
        node = new HoleNode;
    }
    node->update(rect);
    return node;
}

void MpvPlayer::setHeaders(const QMap<QString, QString> &headers) {
    m_playbackHeaders = headers;
    m_mpv.set_property_async("referrer", "");
    // as Client names itself, so a stream that passed the server check is not refused here
    m_mpv.set_property_async("user-agent", kChromeUserAgent);
    m_mpv.set_property_async("http-header-fields", "");
    m_mpv.set_property_async("stream-lavf-o", "");
    Mpv::applyHttpHeaders(m_mpv.raw(), headers);
}

void MpvPlayer::setSkipOP(bool skip) {
    m_skipOP = skip;
    emit skipOPChanged();
}

void MpvPlayer::setSkipED(bool skip) {
    m_skipED = skip;
    emit skipEDChanged();
}

void MpvPlayer::setOPStart(qint64 start) {
    m_OPStart = start;
    emit skipOPStartChanged();
}

void MpvPlayer::setOPLength(qint64 length) {
    m_OPLength = length;
    emit skipOPLengthChanged();
}

void MpvPlayer::setEDLength(qint64 length) {
    m_EDLength = length;
    emit skipEDLengthChanged();
}

void MpvPlayer::setAudioIndex(int index) {
    if (index < 0 || index >= m_audioListModel.count()) return;
    if (const Track *track = m_audioListModel.at(index); track && m_lazyTracks.remove(track->url)) {
        addTrack("audio-add", track->url, track->title, true);
        m_audioListModel.setCurrentIndex(index);
        rememberAudio(index);
        return;
    }
    // "aid -3" would clear the audio before mpv reports it
    if (!m_audioListModel.hasRealId(index)) { m_audioListModel.setCurrentIndex(index); return; }
    m_mpv.set_property_async("aid", m_audioListModel.idForIndex(index));
    m_audioListModel.setCurrentIndex(index);
    rememberAudio(index);
}

void MpvPlayer::setSubLift(int percent) {
    if (std::exchange(m_subLift, percent) != percent) applySubtitleTracks();
}

void MpvPlayer::takeLines(qint64 track, const mpv_event_property &lines) {
    if (lines.format != MPV_FORMAT_NODE) return;
    const mpv_node &node = *static_cast<const mpv_node *>(lines.data);
    if (node.format != MPV_FORMAT_NODE_ARRAY) return;
    QList<Cue> cues;
    for (int i = 0; i < node.u.list->num; ++i) {
        const mpv_node &line = node.u.list->values[i];
        if (line.format != MPV_FORMAT_NODE_MAP) continue;
        Cue cue;
        for (int k = 0; k < line.u.list->num; ++k) {
            const char *key = line.u.list->keys[k];
            const mpv_node &field = line.u.list->values[k];
            if (!std::strcmp(key, "text") && field.format == MPV_FORMAT_STRING) cue.text = QString::fromUtf8(field.u.string).trimmed();
            else if (!std::strcmp(key, "start") && field.format == MPV_FORMAT_DOUBLE) cue.start = field.u.double_;
            else if (!std::strcmp(key, "end") && field.format == MPV_FORMAT_DOUBLE) cue.end = field.u.double_;
        }
        if (!cue.text.isEmpty() && cue.end > cue.start) cues << cue;
    }
    std::stable_sort(cues.begin(), cues.end(), [](const Cue &a, const Cue &b) { return a.start < b.start; });
    m_subtitles.mpvReads(track, cues);
}

void MpvPlayer::saveTrackPrefs() {
    Choices::instance().set(m_showKey, Choice::Tracks, m_subtitles.prefs().toString());
}

void MpvPlayer::rememberAudio(int index) {
    if (m_applyingTrackPrefs) return;
    m_audioPrefApplied = true;
    const Track *audio = m_audioListModel.at(index);
    m_subtitles.prefs().audioTitle = m_audioListModel.isDerivedTitle(m_audioListModel.idForIndex(index)) ? QString() : audio->title;
    m_subtitles.prefs().audioIndex = index;
    saveTrackPrefs();
}

void MpvPlayer::restoreVideoPick() {
    // the file's own rows come a moment after it loads
    if (m_videoPrefApplied || m_videoListModel.count() == 0) return;
    const bool picked = !m_episodeKey.isEmpty() && m_videoPick.episode == m_episodeKey;
    QList<int> heights = m_videoListModel.heights();
    // a locked row cannot play, so a pick never lands on one, not even the nearest
    for (int row = 0; row < heights.size(); ++row)
        if (m_videoListModel.isLocked(row)) heights[row] = -1000000;
    const int target = picked ? TrackPrefs::pickVideo(heights, m_videoPick.height, m_videoPick.within) : -1;
    if (target < 0 || m_videoListModel.currentIndex() == target) {
        m_videoPrefApplied = true;
    } else if (const int64_t id = m_videoListModel.idForIndex(target); id > 0) {
        m_mpv.set_property_async("vid", id);
    } else if (const Track *track = m_videoListModel.at(target); track && m_lazyTracks.contains(track->url)) {
        m_applyingTrackPrefs = true;
        setVideoIndex(target);
        m_applyingTrackPrefs = false;
        m_videoPrefApplied = true;
    }
}

void MpvPlayer::restoreTrackPrefs() {
    // until this file loads, the lists still hold the previous file's rows
    if (!m_fileLoaded) return;
    restoreVideoPick();

    const TrackPrefs &prefs = m_subtitles.prefs();
    m_applyingTrackPrefs = true;
    if (!std::exchange(m_delaysRestored, true) && prefs.audioDelay != 0) setAudioDelay(prefs.audioDelay);
    if (!m_audioPrefApplied && m_audioListModel.count() > 0) {
        QStringList titles;
        for (int i = 0; i < m_audioListModel.count(); ++i) titles << m_audioListModel.at(i)->title;
        const int target = TrackPrefs::pickAudio(titles, prefs.audioTitle, prefs.audioIndex);
        if (target < 0 || m_audioListModel.currentIndex() == target) {
            m_audioPrefApplied = true;
        } else if (const int64_t id = m_audioListModel.idForIndex(target); id > 0) {
            m_mpv.set_property_async("aid", id);
        } else if (const Track *track = m_audioListModel.at(target); track && m_lazyTracks.contains(track->url)) {
            setAudioIndex(target);
            m_audioPrefApplied = true;
        }
    }
    m_applyingTrackPrefs = false;
}

void MpvPlayer::setVideoIndex(int index) {
    if (index < 0 || index >= m_videoListModel.count() || m_videoListModel.isLocked(index)) return;
    if (!m_applyingTrackPrefs) {
        const QList<int> heights = m_videoListModel.heights();
        m_videoPick = {m_episodeKey, heights[index], int(std::count(heights.begin(), heights.begin() + index, heights[index]))};
    }
    if (const Track *track = m_videoListModel.at(index); track && m_lazyTracks.remove(track->url)) {
        addTrack("video-add", track->url, {}, true);
        m_videoListModel.setCurrentIndex(index);
        m_currentVideoUrl = track->url;
        m_videoPrefApplied = true;
        return;
    }
    if (!m_videoListModel.hasRealId(index)) { m_videoListModel.setCurrentIndex(index); return; }
    m_mpv.set_property_async("vid", m_videoListModel.idForIndex(index));
    m_videoListModel.setCurrentIndex(index);
    auto *track = m_videoListModel.at(index);
    if (track && !track->url.isEmpty())
        m_currentVideoUrl = track->url;
    if (!m_applyingTrackPrefs) m_videoPrefApplied = true;
}

void MpvPlayer::setMuted(bool muted) {
    if (m_muted == muted) return;
    if (muted) m_lastVolume = m_volume;
    m_muted = muted;
    const int back = m_lastVolume > 0 ? m_lastVolume : Settings::instance().get(Config::Volume);
    applyVolume(muted ? 0 : (back > 0 ? back : 100));
    if (muted) showText(tr("Muted"), QStringLiteral("volume-x"));
    else showVolume();
    emit mutedChanged();
}
