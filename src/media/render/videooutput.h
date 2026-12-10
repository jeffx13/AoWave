#pragma once
#include "media/player/mpv.h"
#include <QByteArray>
#include <QElapsedTimer>
#include <QFuture>
#include <QMutex>
#include <QObject>
#include <QRect>
#include <QSize>
#include <QString>
#include <QTimer>
#include <atomic>
#include <functional>
#include <memory>
#include <QStringList>

// one d3dcompiler everywhere, as libplacebo keys shaders by its version
namespace VideoOutput {

QByteArray highPerformanceAdapter();

void wakeGraphicsCard();

QString shaderCompilerPath();

void loadShaderCompiler();

QByteArray setOptions(const Mpv::Handle &mpv);

void syncConfig(const QString &shippedDir, const QString &userDir);

}

class QQuickItem;
class QQuickWindow;
class VideoUnderlay;
struct IDXGISwapChain2;

class VideoComposition : public QObject {
    Q_OBJECT
public:
    struct Shape { QSize size; bool fills = false; };
    VideoComposition(QQuickItem &item, Mpv::Handle &mpv, std::function<Shape()> shape);
    ~VideoComposition() override;

    void attach(QQuickWindow *window);
    void takeSwapchain();
    // the picture goes, before mpv ends its output
    void letGo();
    void itemResized() { m_resize.start(); }
    QSize size() const { return m_size; }
    bool shown() const { return m_shown.load(std::memory_order_relaxed); }
    void release();

signals:
    void resized();

private:
    void resize();
    void follow();

    QQuickItem &m_item;
    Mpv::Handle &m_mpv;
    std::function<Shape()> m_shape;

    // m_mutex guards the underlay and the swapchain; m_rect is the render thread's
    std::unique_ptr<VideoUnderlay> m_underlay;
    QMutex m_mutex;
    IDXGISwapChain2 *m_swapchain = nullptr;
    QRect m_rect;
    std::atomic<bool> m_shown{false};
    // until when mpv is watched for its new size
    std::atomic<qint64> m_followUntil{0};
    QFuture<void> m_following;
    QSize m_size;
    QTimer m_resize;
};

struct IDXGISwapChain1;
struct IDCompositionDevice;
struct IDCompositionTarget;
struct IDCompositionVisual;
struct ID3D11Device;
struct ID3D11DeviceContext1;

class VideoUnderlay {
public:
    ~VideoUnderlay() { release(); }

    bool sync(QQuickWindow *window, IDXGISwapChain2 *video, const QRect &deviceRect, QSize display, bool fills);
    // polled while mpv resizes, true when the window must draw again
    bool follow(IDXGISwapChain2 *video);
    void release();
    // DirectComposition needs a commit; Qt commits only its own
    void commit();

private:
    struct Fit { double scale = 1, x = 0, y = 0; };
    Fit wanted() const;
    // Qt's, never AddRef'd, or Qt cannot re-create its target
    IDCompositionDevice *m_device = nullptr;
    IDCompositionTarget *m_target = nullptr;
    IDCompositionVisual *m_qtVisual = nullptr;
    bool makeBlack(ID3D11Device *dev, ID3D11DeviceContext1 *context);

    IDCompositionVisual *m_root = nullptr;
    IDCompositionVisual *m_clip = nullptr;
    IDCompositionVisual *m_black = nullptr;
    IDCompositionVisual *m_video = nullptr;
    IDXGISwapChain1 *m_blackChain = nullptr;
    IDXGISwapChain2 *m_content = nullptr;
    QRect m_rect;
    QSize m_buffer, m_display;
    bool m_fills = false;
    // m_matrix is the swapchain's and m_visual the visual's; together they give wanted()
    Fit m_matrix, m_matrixBefore, m_visual;
    // a matrix was set and waits for mpv's next present, by its count
    bool m_waiting = false;
    unsigned m_sent = 0;
    QElapsedTimer m_waitingSince;
    bool m_moved = false;
    bool m_failed = false;
    bool m_dirty = false;
};

namespace ShaderCache {
// copies the shaders the build prepared, once for each set of them
void seed(const QString &prepared);
QString fingerprint(const QString &configDir);
// true when nothing is left to prepare
bool startWarmup();
void stopWarmup();
int warm(const QStringList &args);
}
