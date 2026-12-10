#include "media/player/seekpreview.h"
#include "app/settings.h"
#include "media/player/mpvplayer.h"
#include "net/client.h"
#include "net/hlsproxy.h"
#include <QCoreApplication>
#include <QPainter>
#include <QPainterPath>
#include <QPointer>
#include <QQuickWindow>
#include <cmath>

namespace {

void onWakeup(void *item) {
    QMetaObject::invokeMethod(static_cast<SeekPreview *>(item), &SeekPreview::drainEvents, Qt::QueuedConnection);
}

void onRenderUpdate(void *item) {
    QMetaObject::invokeMethod(static_cast<SeekPreview *>(item), &SeekPreview::renderFrame, Qt::QueuedConnection);
}

constexpr qint64 kKeptBytes = 24 << 20;

}

SeekPreview::SeekPreview(QQuickItem *parent) : QQuickPaintedItem(parent) {
    setAntialiasing(true);
    // the file opens ahead of the first hover, once the player has video in hand
    m_warm.setSingleShot(true);
    m_warm.setInterval(3000);
    connect(&m_warm, &QTimer::timeout, this, [this] {
        if (m_mpv || !m_player || m_player->state() == MpvPlayer::Stopped || !Settings::instance().seekPreviewsEnabled()) return;
        if (m_player->shortOfVideo(false)) m_warm.start();
        else open(m_active && m_time >= 0 ? m_time : 0);
    });
    m_settle.setSingleShot(true);
    connect(&m_settle, &QTimer::timeout, this, &SeekPreview::settle);
    m_strip.setSingleShot(true);
    m_strip.setInterval(100);
    connect(&m_strip, &QTimer::timeout, this, &SeekPreview::stepStrip);
    connect(&Settings::instance(), &Settings::seekPreviewsEnabledChanged, this, [this] {
        if (!Settings::instance().seekPreviewsEnabled()) reset();
    });
}

SeekPreview::~SeekPreview() {
    close();
    if (m_player) m_player->setPreviewOpens(false);
}

void SeekPreview::setPlayer(MpvPlayer *player) {
    if (m_player == player) return;
    if (m_player) {
        disconnect(m_player, nullptr, this, nullptr);
        m_player->setPreviewOpens(false);
    }
    m_player = player;
    if (m_player) {
        connect(m_player, &QObject::destroyed, this, [this] { m_player = nullptr; });
        connect(m_player, &MpvPlayer::fileLoaded, this, [this] {
            reset();
            m_warm.start();
        });
        connect(m_player, &MpvPlayer::previewSkipped, this, [this] {
            // a broken stream tries every piece before failing and logs name none, so let the last end
            if (m_mpv && !m_loaded && m_ending == 0 && ++m_skipped == 3) giveUp();
        });
        connect(m_player, &MpvPlayer::mpvStateChanged, this, [this] {
            if (m_player->state() == MpvPlayer::Stopped) reset();
        });
        connect(m_player, &MpvPlayer::frameChanged, this, [this] {
            if (!m_mpv || shape() == m_shape) return;
            reset();
            m_warm.start();
        });
    }
    reset();
    emit playerChanged();
}

void SeekPreview::setActive(bool active) {
    if (m_active == active) return;
    m_active = active;
    if (m_active) {
        if (m_time >= 0) setTime(m_time);
    } else if (m_stripAt >= 0 && !m_seeking) {
        m_strip.start();
    }
    emit activeChanged();
    emit stateChanged();
}

void SeekPreview::setTime(double seconds) {
    if (!std::isfinite(seconds)) return;
    if (m_time != seconds) {
        m_time = seconds;
        emit timeChanged();
    }
    if (!m_active || !m_player) return;
    if (const auto kept = nearest(seconds); kept != m_frames.cend()) show(kept.value());
    if (!m_mpv) {
        if (!m_available && m_player->previewUrl() == m_failedUrl) return;
        open(seconds);
        return;
    }
    seekNow();
}

void SeekPreview::open(double at) {
    close();
    const QUrl url = m_player->previewUrl();
    if (url.isEmpty() || m_player->state() == MpvPlayer::Stopped) return;
    m_available = true;
    m_failedUrl.clear();

    m_mpv = mpv_create();
    if (!m_mpv) { m_available = false; emit stateChanged(); return; }
    for (const auto &[name, value] : {
             std::pair{"vo", "libmpv"}, {"hwdec", "no"}, {"audio", "no"}, {"sid", "no"},
             {"sub-auto", "no"}, {"audio-file-auto", "no"}, {"pause", "yes"}, {"keep-open", "yes"},
             {"idle", "yes"}, {"hr-seek", "no"}, {"ytdl", "no"}, {"load-scripts", "no"}, {"osc", "no"},
             {"input-default-bindings", "no"}, {"terminal", "no"}, {"msg-level", "all=no"},
             {"config", "no"}, {"demuxer-max-bytes", "4MiB"}, {"demuxer-max-back-bytes", "1MiB"},
             {"demuxer-readahead-secs", "0"}, {"cache-pause", "no"}, {"vd-lavc-skiploopfilter", "all"},
             {"vd-lavc-fast", "yes"}, {"vd-lavc-threads", "2"}, {"network-timeout", "10"},
             // as the player's, since mpv's curl never ends a stalled transfer and HTTP/2 reuses it
             {"curl-http-version", "1.1"}, {"curl-connect-timeout", "10"},
             {"tls-verify", Settings::lenientTls() ? "no" : "yes"}, {"sws-fast", "yes"}, {"sws-scaler", "fast-bilinear"},
             {"cookies", "no"}, {"hls-bitrate", "min"}, {"user-agent", kChromeUserAgent}})
        mpv_set_option_string(m_mpv, name, value);
    m_shape = shape();
    if (!m_shape.first.isEmpty()) mpv_set_option_string(m_mpv, "video-aspect-override", m_shape.first.constData());
    mpv_set_option_string(m_mpv, "video-rotate", m_shape.second.constData());
    m_inflight = qMax(0.0, at);
    mpv_set_option_string(m_mpv, "start", QByteArray::number(m_inflight, 'f', 3).constData());

    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_SW)},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    if (mpv_initialize(m_mpv) < 0 || mpv_render_context_create(&m_render, m_mpv, params) < 0) {
        m_render = nullptr;
        Mpv::terminate(m_mpv, {});
        m_mpv = nullptr;
        m_available = false;
        m_failedUrl = url;
        emit stateChanged();
        return;
    }
    mpv_render_context_set_update_callback(m_render, onRenderUpdate, this);
    mpv_set_wakeup_callback(m_mpv, onWakeup, this);
    Mpv::applyHttpHeaders(m_mpv, m_player->playbackHeaders());

    const HlsProxy *relay = HlsProxy::instance();
    const QByteArray target = Mpv::target(relay ? QUrl(relay->forCheck(url.toString(QUrl::FullyEncoded))) : url);
    const char *load[] = {"loadfile", target.constData(), nullptr};
    mpv_command_async(m_mpv, 0, load);
    m_skipped = 0;
    tellPlayer();
    // the start position is the first seek; a stalled open must not hold back every later one
    m_seeking = true;
    m_settle.start(openTimeoutMs);
    emit stateChanged();
}

std::pair<QByteArray, QByteArray> SeekPreview::shape() const {
    const QVariantMap frame = m_player->frame();
    return {frame.value(QStringLiteral("aspect")).toByteArray(), frame.value(QStringLiteral("rotate")).toByteArray()};
}

void SeekPreview::giveUp() {
    const double at = m_active && m_time >= 0 ? m_time : qMax(0.0, m_inflight);
    close();
    if (!m_player) return;
    if (m_player->nextPreviewUrl()) return open(at);
    m_failedUrl = m_player->previewUrl();
    m_available = false;
    emit stateChanged();
}

void SeekPreview::tellPlayer() {
    if (m_player) m_player->setPreviewOpens(m_ending > 0 || (m_mpv && !m_loaded));
}

void SeekPreview::close() {
    m_settle.stop();
    m_strip.stop();
    if (m_render) {
        mpv_render_context_set_update_callback(m_render, nullptr, nullptr);
        mpv_render_context_free(m_render);
        m_render = nullptr;
    }
    if (m_mpv) {
        mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
        // not waited on, as a preview closes on the GUI thread mid-stream
        ++m_ending;
        Mpv::terminate(m_mpv, {}, [here = QPointer(this)] {
            // queued after its last messages, which the player reads on the same thread
            QMetaObject::invokeMethod(qApp, [here] {
                if (!here) return;
                --here->m_ending;
                here->tellPlayer();
            }, Qt::QueuedConnection);
        });
        m_mpv = nullptr;
    }
    m_loaded = m_seeking = m_restarted = m_rendered = false;
    tellPlayer();
    m_inflight = -1;
    m_stripAt = -1;
    m_duration = 0;
    emit stateChanged();
}

void SeekPreview::reset() {
    m_warm.stop();
    close();
    m_frames.clear();
    m_keptBytes = 0;
    if (!m_shown.isNull()) {
        m_shown = QImage();
        update();
    }
    m_available = true;
    m_failedUrl.clear();
    emit stateChanged();
}

// one seek at a time, so each frame matches its seek and the latest hover goes next
void SeekPreview::seekNow() {
    if (!m_mpv || !m_loaded || m_seeking || !m_active || m_time < 0) return;
    if (m_frames.contains(int(std::floor(m_time)))) return;
    seekTo(m_time);
}

void SeekPreview::seekTo(double seconds) {
    const QByteArray at = QByteArray::number(qMax(0.0, seconds), 'f', 3);
    const char *seek[] = {"seek", at.constData(), "absolute+keyframes", nullptr};
    if (mpv_command_async(m_mpv, 0, seek) < 0) return;
    m_inflight = seconds;
    m_seeking = true;
    m_restarted = m_rendered = false;
    // a seek that never ends would hold back every later one
    m_settle.start(8000);
    emit stateChanged();
}

void SeekPreview::settle() {
    m_settle.stop();
    if (!m_seeking) return;
    if (!m_loaded) {
        close();
        // the next hover tries the next one
        if (m_player) m_player->nextPreviewUrl();
        return;
    }
    m_seeking = false;
    emit stateChanged();
    if (m_active) seekNow();
    else if (m_stripAt >= 0) m_strip.start();
}

// a local file's frames every few seconds, read while the pointer is away
void SeekPreview::stepStrip() {
    if (m_active || !m_mpv || !m_loaded || m_seeking || m_stripAt < 0 || !Settings::instance().seekPreviewsEnabled()) return;
    while (m_stripAt < m_duration && m_frames.contains(m_stripAt)) m_stripAt += m_stripStep;
    if (m_stripAt >= m_duration || m_keptBytes >= kKeptBytes) {
        m_stripAt = -1;
        return;
    }
    const int at = m_stripAt;
    m_stripAt += m_stripStep;
    seekTo(at);
}

void SeekPreview::show(const QImage &frame) {
    if (!m_shown.isNull() && m_shown.cacheKey() == frame.cacheKey()) return;
    const bool first = m_shown.isNull();
    m_shown = frame;
    update();
    if (first) emit stateChanged();
}

void SeekPreview::keep(int second, const QImage &frame) {
    if (const auto old = m_frames.constFind(second); old != m_frames.cend()) m_keptBytes -= old->sizeInBytes();
    m_frames.insert(second, frame);
    m_keptBytes += frame.sizeInBytes();
    const int around = m_time >= 0 ? int(m_time) : second;
    while (m_keptBytes > kKeptBytes && m_frames.size() > 1) {
        const auto far = qAbs(m_frames.firstKey() - around) > qAbs(m_frames.lastKey() - around)
                             ? m_frames.begin() : std::prev(m_frames.end());
        m_keptBytes -= far->sizeInBytes();
        m_frames.erase(far);
    }
}

QMap<int, QImage>::const_iterator SeekPreview::nearest(double seconds) const {
    const int second = int(std::floor(seconds));
    const auto after = m_frames.lowerBound(second);
    if (after == m_frames.cbegin()) return after;
    const auto before = std::prev(after);
    return after == m_frames.cend() || second - before.key() <= after.key() - second ? before : after;
}

void SeekPreview::drainEvents() {
    while (m_mpv) {
        const mpv_event *event = mpv_wait_event(m_mpv, 0);
        if (event->event_id == MPV_EVENT_NONE) break;
        switch (event->event_id) {
        case MPV_EVENT_FILE_LOADED: {
            m_loaded = true;
            tellPlayer();
            int64_t w = 0, h = 0;
            mpv_get_property(m_mpv, "dwidth", MPV_FORMAT_INT64, &w);
            mpv_get_property(m_mpv, "dheight", MPV_FORMAT_INT64, &h);
            if (w > 0 && h > 0) m_frameAspect = double(w) / double(h);
            mpv_get_property(m_mpv, "duration", MPV_FORMAT_DOUBLE, &m_duration);
            if (m_player && m_player->previewUrl().isLocalFile() && m_duration > 0) {
                m_stripStep = qMax(5, int(std::ceil(m_duration / 60)));
                m_stripAt = 0;
            }
            emit stateChanged();
            break;
        }
        case MPV_EVENT_PLAYBACK_RESTART:
            m_restarted = true;
            if (m_rendered) settle();
            // its frame may come a moment later, or not at all
            else if (m_seeking) m_settle.start(250);
            break;
        case MPV_EVENT_END_FILE: {
            const auto *end = static_cast<const mpv_event_end_file *>(event->data);
            if (end && end->reason == MPV_END_FILE_REASON_ERROR) return giveUp();
            break;
        }
        default:
            break;
        }
    }
}

void SeekPreview::renderFrame() {
    if (!m_render) return;
    if (!(mpv_render_context_update(m_render) & MPV_RENDER_UPDATE_FRAME)) return;
    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1.0;
    const QSize px = (size() * dpr).toSize();
    if (px.isEmpty()) return;
    // an image of its own, since the last one may be kept
    QImage frame(px, QImage::Format_RGB32);
    int dims[2] = {px.width(), px.height()};
    size_t stride = size_t(frame.bytesPerLine());
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_SW_SIZE, dims},
        {MPV_RENDER_PARAM_SW_FORMAT, const_cast<char *>("bgr0")},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride},
        {MPV_RENDER_PARAM_SW_POINTER, frame.bits()},
        {MPV_RENDER_PARAM_INVALID, nullptr},
    };
    if (mpv_render_context_render(m_render, params) < 0) return;
    if (!m_seeking || m_rendered) return;
    m_rendered = true;
    keep(int(std::floor(m_inflight)), frame);
    if (m_active) show(nearest(m_time).value());
    if (m_restarted) settle();
}

void SeekPreview::paint(QPainter *painter) {
    if (m_shown.isNull()) return;
    painter->setRenderHint(QPainter::SmoothPixmapTransform);
    painter->drawImage(boundingRect(), m_shown);
}
