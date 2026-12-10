#pragma once
#include <QImage>
#include <QMap>
#include <QQuickPaintedItem>
#include <QTimer>
#include <QUrl>
#include <mpv/client.h>
#include <mpv/render.h>

class MpvPlayer;

class SeekPreview : public QQuickPaintedItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(MpvPlayer *player READ player WRITE setPlayer NOTIFY playerChanged)
    Q_PROPERTY(double time READ time WRITE setTime NOTIFY timeChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool hasFrame READ hasFrame NOTIFY stateChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY stateChanged)
    Q_PROPERTY(bool available READ available NOTIFY stateChanged)
    Q_PROPERTY(double frameAspect READ frameAspect NOTIFY stateChanged)
public:
    explicit SeekPreview(QQuickItem *parent = nullptr);
    ~SeekPreview() override;

    MpvPlayer *player() const { return m_player; }
    void setPlayer(MpvPlayer *player);
    double time() const { return m_time; }
    void setTime(double seconds);
    bool active() const { return m_active; }
    void setActive(bool active);
    bool hasFrame() const { return !m_shown.isNull(); }
    bool loading() const { return m_active && m_available && m_mpv && (!m_loaded || m_seeking); }
    bool available() const { return m_available; }
    double frameAspect() const { return m_frameAspect; }

    void paint(QPainter *painter) override;

    // on timeout the first load gives up, and the next hover tries again
    static inline int openTimeoutMs = 15000;

    void drainEvents();
    void renderFrame();

signals:
    void playerChanged();
    void timeChanged();
    void activeChanged();
    void stateChanged();

private:
    void open(double at);
    void close();
    // whether ffmpeg's messages may be about the preview, opening or not yet ended
    void tellPlayer();
    // gives up on this clarity, as the next one may work
    void giveUp();
    void reset();
    void seekNow();
    void seekTo(double seconds);
    void settle();
    void stepStrip();
    void show(const QImage &frame);
    void keep(int second, const QImage &frame);
    QMap<int, QImage>::const_iterator nearest(double seconds) const;
    // the aspect ratio and the turn the user gave the picture
    std::pair<QByteArray, QByteArray> shape() const;
    std::pair<QByteArray, QByteArray> m_shape;

    MpvPlayer *m_player = nullptr;
    mpv_handle *m_mpv = nullptr;
    mpv_render_context *m_render = nullptr;
    QUrl m_failedUrl;
    QImage m_shown;
    // frames by the second asked for, the farthest from the pointer dropped past a budget
    QMap<int, QImage> m_frames;
    qint64 m_keptBytes = 0;
    QTimer m_warm, m_settle, m_strip;
    double m_time = -1;
    double m_inflight = -1;  // the time of the seek mpv is on
    double m_duration = 0;
    double m_frameAspect = 16.0 / 9.0;
    int m_stripAt = -1;  // the next second a local file's strip reads, -1 when done
    int m_stripStep = 0;
    bool m_active = false;
    bool m_available = true;
    bool m_loaded = false;
    int m_skipped = 0;  // pieces the opening stream lacks
    int m_ending = 0;  // closed streams that have not ended yet
    bool m_seeking = false;
    bool m_restarted = false, m_rendered = false;  // of the seek in flight
};
