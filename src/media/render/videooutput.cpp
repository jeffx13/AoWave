#include "media/render/videooutput.h"
#include "app/logger.h"
#include "app/settings.h"
#include "media/render/upscaler.h"
#include "system/platform.h"
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRunnable>
#include <QtGui/private/qrhid3d11_p.h>
#include <cmath>
#include <d3d11_1.h>
#include <dcomp.h>
#include <dxgi1_3.h>
#include <dxgi1_6.h>
#include <rhi/qrhi.h>
#include <windows.h>
#include <QCoreApplication>
#include <QDateTime>
#include <QElapsedTimer>
#include <QProcess>
#include <QScopeGuard>
#include <QSet>
#include <QScreen>
#include <QThread>
#include <QtConcurrentRun>
#include <QtEndian>

QByteArray VideoOutput::highPerformanceAdapter() {
    IDXGIFactory6 *factory = nullptr;
    if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) return {};
    QByteArray name;
    IDXGIAdapter1 *adapter = nullptr;
    if (SUCCEEDED(factory->EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IID_PPV_ARGS(&adapter)))) {
        DXGI_ADAPTER_DESC1 desc{};
        if (SUCCEEDED(adapter->GetDesc1(&desc)) && !(desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE))
            name = QString::fromWCharArray(desc.Description).toUtf8();
        adapter->Release();
    }
    factory->Release();
    return name;
}

// a hybrid laptop's fast card takes up to 2.5 s to wake, and sleeps again once no device is left
void VideoOutput::wakeGraphicsCard() {
    IDXGIFactory6 *factory = nullptr;
    if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) return;
    IDXGIAdapter1 *adapter = nullptr;
    DXGI_ADAPTER_DESC1 fast{}, drawing{};
    if (SUCCEEDED(factory->EnumAdapters1(0, &adapter))) {
        adapter->GetDesc1(&drawing);
        adapter->Release();
    }
    if (SUCCEEDED(factory->EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IID_PPV_ARGS(&adapter)))) {
        adapter->GetDesc1(&fast);
        static ID3D11Device *kept = nullptr;
        if (fast.AdapterLuid.LowPart != drawing.AdapterLuid.LowPart || fast.AdapterLuid.HighPart != drawing.AdapterLuid.HighPart)
            D3D11CreateDevice(adapter, D3D_DRIVER_TYPE_UNKNOWN, nullptr, 0, nullptr, 0, D3D11_SDK_VERSION, &kept, nullptr, nullptr);
        adapter->Release();
    }
    factory->Release();
    Log::mark("gpu-awake");
}

QString VideoOutput::shaderCompilerPath() {
    const QString bundled = Settings::toolPath(QStringLiteral("d3dcompiler_47.dll"));
    if (QFileInfo::exists(bundled)) return bundled;
    wchar_t system[MAX_PATH] = {};
    GetSystemDirectoryW(system, MAX_PATH);
    return QString::fromWCharArray(system) + QStringLiteral("\\d3dcompiler_47.dll");
}

void VideoOutput::loadShaderCompiler() {
    if (const QString compiler = Settings::toolPath(QStringLiteral("d3dcompiler_47.dll")); QFileInfo::exists(compiler))
        LoadLibraryW(reinterpret_cast<const wchar_t *>(QDir::toNativeSeparators(compiler).utf16()));
}

namespace {
// else mpv recompiles its last scaler for many window sizes, freezing for 0.6 to 2 s
constexpr char kRendererOptions[] = "dynamic_constants=yes";
}

QByteArray VideoOutput::setOptions(const Mpv::Handle &mpv) {
    const QDir mpvDir(Settings::dataDir() + QStringLiteral("/mpv"));
    if (mpvDir.exists()) {
        mpv.set_option("config-dir", mpvDir.absolutePath().toUtf8().constData());
        mpv.set_option("config", "yes");
    }
    mpv.set_option("gpu-shader-cache-dir", (Settings::tempDir() + QStringLiteral("/mpv")).toUtf8().constData());
    mpv.set_option("vo", "gpu-next");
    mpv.set_option("gpu-api", "d3d11");
    mpv.set_option("gpu-context", "d3d11");
    mpv.set_option("d3d11-output-mode", "composition");
    mpv.set_option("libplacebo-opts", kRendererOptions);
    mpv.set_option("force-window", "yes");
    // mpv would hold 200 MB for drawing subtitles on the graphics card, which it does not do
    mpv.set_option("sub-glyph-atlas-size", "64");
    // a hybrid laptop's default adapter is the iGPU, no RTX Video
    const QByteArray gpu = highPerformanceAdapter();
    if (!gpu.isEmpty()) mpv.set_option("d3d11-adapter", gpu.constData());
    return gpu;
}

VideoComposition::VideoComposition(QQuickItem &item, Mpv::Handle &mpv, std::function<Shape()> shape)
    : m_item(item), m_mpv(mpv), m_shape(std::move(shape)) {
    m_resize.setSingleShot(true);
    m_resize.setInterval(250);
    connect(&m_resize, &QTimer::timeout, this, &VideoComposition::resize);
}

VideoComposition::~VideoComposition() {
    release();
}

// the lock waits out a frame under way after disconnect
void VideoComposition::release() {
    QQuickWindow *win = m_item.window();
    if (win) win->disconnect(this);
    m_followUntil = 0;
    m_following.waitForFinished();
    QMutexLocker lock(&m_mutex);
    if (win && m_underlay) {
        VideoUnderlay *underlay = m_underlay.release();
        win->scheduleRenderJob(QRunnable::create([underlay] { delete underlay; }), QQuickWindow::NoStage);
    }
    if (m_swapchain) m_swapchain->Release();
    m_swapchain = nullptr;
}

void VideoComposition::attach(QQuickWindow *window) {
    if (!window) return;
    window->setPersistentGraphics(true);
    window->setPersistentSceneGraph(true);
    // an item moving with its parent gets no updatePaintNode
    connect(window, &QQuickWindow::beforeSynchronizing, this, [this, window] {
        const qreal dpr = window->effectiveDevicePixelRatio();
        const QRectF rect = m_item.mapRectToScene(m_item.boundingRect());
        m_rect = QRect(qRound(rect.x() * dpr), qRound(rect.y() * dpr),
                       qRound(rect.width() * dpr), qRound(rect.height() * dpr));
    }, Qt::DirectConnection);
    connect(window, &QQuickWindow::beforeRendering, this, [this, window] {
        QMutexLocker lock(&m_mutex);
        if (!m_underlay) m_underlay = std::make_unique<VideoUnderlay>();
        const Shape shape = m_shape();
        const bool shown = m_underlay->sync(window, m_swapchain, m_rect, shape.size, shape.fills) && m_swapchain;
        if (shown != m_shown.exchange(shown))
            QMetaObject::invokeMethod(&m_item, [this] { m_item.update(); }, Qt::QueuedConnection);
    }, Qt::DirectConnection);
    connect(window, &QQuickWindow::afterFrameEnd, this, [this] {
        QMutexLocker lock(&m_mutex);
        if (m_underlay) m_underlay->commit();
    }, Qt::DirectConnection);
    connect(window, &QQuickWindow::sceneGraphInvalidated, this, [this] {
        QMutexLocker lock(&m_mutex);
        if (m_underlay) m_underlay->release();
        m_shown = false;
    }, Qt::DirectConnection);
    connect(window, &QWindow::screenChanged, this, [this] { m_resize.start(); });
    m_resize.start();
}

void VideoComposition::takeSwapchain() {
    int64_t address = 0;
    m_mpv.get_int64("display-swapchain", address);
    IDXGISwapChain2 *swapchain = nullptr;
    if (auto *any = reinterpret_cast<IDXGISwapChain *>(address))
        any->QueryInterface(IID_PPV_ARGS(&swapchain));
    {
        QMutexLocker lock(&m_mutex);
        if (swapchain == m_swapchain) {
            if (swapchain) swapchain->Release();
            return;
        }
        if (m_swapchain) m_swapchain->Release();
        m_swapchain = swapchain;
    }
    if (m_item.window()) m_item.window()->update();
}

void VideoComposition::letGo() {
    {
        QMutexLocker lock(&m_mutex);
        if (m_swapchain) m_swapchain->Release();
        m_swapchain = nullptr;
    }
    if (m_item.window()) m_item.window()->update();
}

void VideoComposition::resize() {
    QQuickWindow *window = m_item.window();
    if (!window || QGuiApplication::platformName() == QLatin1String("offscreen")) return;
    const QSize size = (QSizeF(m_item.width(), m_item.height()) * window->effectiveDevicePixelRatio()).toSize()
                           .expandedTo(QSize(16, 16));
    if (size == m_size) return;
    m_size = size;
    const QByteArray box = QByteArray::number(size.width()) + 'x' + QByteArray::number(size.height());
    m_mpv.set_property_async("d3d11-composition-size", box.constData());
    m_followUntil = QDateTime::currentMSecsSinceEpoch() + 3000;
    if (!m_following.isRunning()) m_following = QtConcurrent::run([this] { follow(); });
    emit resized();
}

// a few ms lie between mpv's change of size and its first picture in it
void VideoComposition::follow() {
    while (QDateTime::currentMSecsSinceEpoch() < m_followUntil) {
        {
            QMutexLocker lock(&m_mutex);
            if (m_underlay && m_swapchain && m_underlay->follow(m_swapchain))
                QMetaObject::invokeMethod(&m_item, [this] { if (m_item.window()) m_item.window()->update(); }, Qt::QueuedConnection);
        }
        QThread::usleep(500);
    }
}

namespace {
// QRhiImplementation is protected; a pointer to member reaches it
struct RhiOf : QRhiResource {
    static constexpr QRhiImplementation *QRhiResource::*member() { return &RhiOf::m_rhi; }
};
}

VideoUnderlay::Fit VideoUnderlay::wanted() const {
    const QSizeF frame = m_buffer.isEmpty() ? QSizeF(m_rect.size()) : QSizeF(m_buffer);
    const QSizeF shape = m_display.isEmpty() ? frame : QSizeF(m_display);
    double scale = 1;
    if (frame.toSize() != m_rect.size() && frame.width() > 0 && frame.height() > 0) {
        const auto fit = [&](const QSizeF &box) {
            const double across = box.width() / shape.width(), down = box.height() / shape.height();
            return m_fills ? std::max(across, down) : std::min(across, down);
        };
        const double inFrame = fit(frame), inItem = fit(QSizeF(m_rect.size()));
        scale = inFrame > 0 && inItem > 0 ? inItem / inFrame : 1;
    }
    return {scale, std::round(m_rect.x() + m_rect.width() / 2.0 - scale * frame.width() / 2.0),
            std::round(m_rect.y() + m_rect.height() / 2.0 - scale * frame.height() / 2.0)};
}

// the visual changes apart from mpv's frames, the swapchain's matrix with its next one
bool VideoUnderlay::follow(IDXGISwapChain2 *video) {
    DXGI_SWAP_CHAIN_DESC1 desc{};
    UINT sent = 0;
    if (video != m_content || FAILED(video->GetDesc1(&desc)) || FAILED(video->GetLastPresentCount(&sent))) return false;
    const auto set = [this, video](const Fit &fit) {
        const DXGI_MATRIX_3X2_F matrix{float(fit.scale), 0, 0, float(fit.scale), float(fit.x), float(fit.y)};
        if (FAILED(video->SetMatrixTransform(&matrix))) return false;
        m_matrix = fit;
        return true;
    };
    const QSize size(int(desc.Width), int(desc.Height));
    if (size == m_buffer) {
        if (!m_waiting) return false;
        if (sent != m_sent) m_waiting = false;
        if (!m_waiting || m_waitingSince.elapsed() < 1000) return false;
        // it came before its matrix, and a paused picture has no next one
        m_waiting = false;
        m_moved = set(m_matrixBefore);
        return m_moved;
    }
    m_buffer = size;
    if (!m_waiting) m_matrixBefore = m_matrix;
    const Fit fit = wanted();
    m_waiting = set({fit.scale / m_visual.scale, (fit.x - m_visual.x) / m_visual.scale, (fit.y - m_visual.y) / m_visual.scale});
    m_sent = sent;
    m_waitingSince.start();
    m_moved = !m_waiting;
    return m_moved;
}

bool VideoUnderlay::sync(QQuickWindow *window, IDXGISwapChain2 *video, const QRect &deviceRect, QSize display, bool fills) {
    QRhiSwapChain *swapChain = window ? window->swapChain() : nullptr;
    if (!swapChain || !window->rhi() || window->rhi()->backend() != QRhi::D3D11) return false;
    auto *qtSwapChain = static_cast<QD3D11SwapChain *>(swapChain);
    auto *rhi = static_cast<QRhiD3D11 *>(swapChain->*RhiOf::member());
    IDCompositionDevice *device = rhi->dcompDevice;
    if (!device || !qtSwapChain->dcompTarget || !qtSwapChain->dcompVisual) return false;

    if (device != m_device || qtSwapChain->dcompTarget != m_target || qtSwapChain->dcompVisual != m_qtVisual) {
        release();
        m_device = device;
        m_target = qtSwapChain->dcompTarget;
        m_qtVisual = qtSwapChain->dcompVisual;
        const bool built = SUCCEEDED(device->CreateVisual(&m_root)) && SUCCEEDED(device->CreateVisual(&m_clip))
                           && SUCCEEDED(device->CreateVisual(&m_black)) && SUCCEEDED(device->CreateVisual(&m_video))
                           && makeBlack(rhi->dev, rhi->context)
                           && SUCCEEDED(m_target->SetRoot(nullptr))
                           && SUCCEEDED(m_clip->AddVisual(m_black, FALSE, nullptr))
                           && SUCCEEDED(m_clip->AddVisual(m_video, TRUE, m_black))
                           && SUCCEEDED(m_root->AddVisual(m_clip, FALSE, nullptr))
                           && SUCCEEDED(m_root->AddVisual(m_qtVisual, TRUE, m_clip))
                           && SUCCEEDED(m_target->SetRoot(m_root));
        m_failed = !built;
        m_dirty = true;
        if (m_failed) {
            logWarn() << "Player" << "could not place the video under the window; it shows no video";
            if (m_root) m_root->RemoveAllVisuals();
            m_target->SetRoot(m_qtVisual);
        }
    }
    if (m_failed) return false;

    if (video != m_content) {
        m_dirty = m_moved = true;
        m_video->SetContent(video);
        m_content = video;
        m_waiting = false;
        DXGI_SWAP_CHAIN_DESC1 desc{};
        m_buffer = video && SUCCEEDED(video->GetDesc1(&desc)) ? QSize(int(desc.Width), int(desc.Height)) : QSize();
        // a swapchain shown before keeps its matrix
        DXGI_MATRIX_3X2_F matrix{};
        m_matrix = video && SUCCEEDED(video->GetMatrixTransform(&matrix)) && matrix._11 > 0 ? Fit{matrix._11, matrix._31, matrix._32} : Fit{};
    } else if (video) {
        follow(video);
    }

    if (deviceRect == m_rect && display == m_display && fills == m_fills && !std::exchange(m_moved, false)) return true;
    m_rect = deviceRect;
    m_fills = fills;
    m_display = display;
    const Fit fit = wanted();
    m_visual.scale = fit.scale / m_matrix.scale;
    m_visual.x = fit.x - m_visual.scale * m_matrix.x;
    m_visual.y = fit.y - m_visual.scale * m_matrix.y;
    D2D_MATRIX_3X2_F place{};
    place._11 = place._22 = float(m_visual.scale);
    place._31 = float(m_visual.x);
    place._32 = float(m_visual.y);
    m_video->SetOffsetX(0.f);
    m_video->SetOffsetY(0.f);
    m_video->SetTransform(place);
    D2D_MATRIX_3X2_F fill{};
    fill._11 = float(deviceRect.width()) / 8.f;
    fill._22 = float(deviceRect.height()) / 8.f;
    fill._31 = float(deviceRect.x());
    fill._32 = float(deviceRect.y());
    m_black->SetTransform(fill);
    m_clip->SetClip(D2D_RECT_F{float(deviceRect.left()), float(deviceRect.top()),
                               float(deviceRect.right() + 1), float(deviceRect.bottom() + 1)});
    m_dirty = true;
    return true;
}

void VideoUnderlay::commit() {
    if (m_dirty && m_device && !m_failed) m_device->Commit();
    m_dirty = false;
}

// Qt's composition device cannot make drawing surfaces
bool VideoUnderlay::makeBlack(ID3D11Device *dev, ID3D11DeviceContext1 *context) {
    if (!dev || !context) return false;
    IDXGIDevice *dxgi = nullptr;
    IDXGIAdapter *adapter = nullptr;
    IDXGIFactory2 *factory = nullptr;
    bool made = SUCCEEDED(dev->QueryInterface(IID_PPV_ARGS(&dxgi))) && SUCCEEDED(dxgi->GetAdapter(&adapter))
                && SUCCEEDED(adapter->GetParent(IID_PPV_ARGS(&factory)));
    if (made) {
        DXGI_SWAP_CHAIN_DESC1 desc{};
        desc.Width = desc.Height = 8;
        desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        desc.SampleDesc.Count = 1;
        desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
        desc.BufferCount = 2;
        desc.Scaling = DXGI_SCALING_STRETCH;
        desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
        desc.AlphaMode = DXGI_ALPHA_MODE_IGNORE;
        made = SUCCEEDED(factory->CreateSwapChainForComposition(dev, &desc, nullptr, &m_blackChain));
    }
    if (factory) factory->Release();
    if (adapter) adapter->Release();
    if (dxgi) dxgi->Release();
    ID3D11Texture2D *buffer = nullptr;
    ID3D11RenderTargetView *view = nullptr;
    made = made && SUCCEEDED(m_blackChain->GetBuffer(0, IID_PPV_ARGS(&buffer)))
           && SUCCEEDED(dev->CreateRenderTargetView(buffer, nullptr, &view));
    if (made) {
        const float black[4] = {0.f, 0.f, 0.f, 1.f};
        context->ClearRenderTargetView(view, black);
        made = SUCCEEDED(m_blackChain->Present(0, 0));
    }
    if (view) view->Release();
    if (buffer) buffer->Release();
    return made && SUCCEEDED(m_black->SetContent(m_blackChain));
}

void VideoUnderlay::release() {
    if (m_root) {
        m_root->RemoveAllVisuals();
        m_root->Release();
    }
    if (m_clip) {
        m_clip->RemoveAllVisuals();
        m_clip->Release();
    }
    if (m_black) m_black->Release();
    if (m_video) m_video->Release();
    if (m_blackChain) m_blackChain->Release();
    m_root = m_clip = m_black = m_video = nullptr;
    m_blackChain = nullptr;
    m_device = nullptr;
    m_target = nullptr;
    m_qtVisual = nullptr;
    m_content = nullptr;
    m_rect = {};
    m_buffer = m_display = {};
    m_matrix = m_visual = {};
    m_waiting = m_moved = m_failed = false;
}

namespace {
QString hashOf(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return {};
    return QString::fromLatin1(QCryptographicHash::hash(file.readAll(), QCryptographicHash::Sha1).toHex());
}

// whole or not at all, since a file cut short would load as a broken shader or config
bool copyOver(const QString &from, const QString &to) {
    QDir().mkpath(QFileInfo(to).path());
    QFile in(from);
    if (!in.open(QIODevice::ReadOnly)) return false;
    const QByteArray bytes = in.readAll();
    QSaveFile out(to);
    return out.open(QIODevice::WriteOnly) && out.write(bytes) == bytes.size() && out.commit();
}
}

void VideoOutput::syncConfig(const QString &shippedDir, const QString &userDir) {
    if (!QDir(shippedDir).exists()) return;
    const QString manifestPath = userDir + QStringLiteral("/.shipped.json");
    QJsonObject copied;
    // closed before the save, since Windows replaces no open file
    if (QFile manifest(manifestPath); manifest.open(QIODevice::ReadOnly)) copied = QJsonDocument::fromJson(manifest.readAll()).object();
    QJsonObject now;

    QDirIterator files(shippedDir, QDir::Files, QDirIterator::Subdirectories);
    const QDir shipped(shippedDir);
    while (files.hasNext()) {
        const QString source = files.next();
        const QString name = shipped.relativeFilePath(source);
        const QString user = userDir + QLatin1Char('/') + name;
        const QString shippedHash = hashOf(source);
        const QString lastCopied = copied.value(name).toString();
        const bool data = name.startsWith(QLatin1String("shaders/"));
        if (!QFileInfo::exists(user) || data) {
            if (hashOf(user) != shippedHash && !copyOver(source, user)) logWarn() << "Player" << "could not copy" << name << "to the mpv folder";
            now.insert(name, shippedHash);
        } else if (hashOf(user) == shippedHash) {
            now.insert(name, shippedHash);
            QFile::remove(user + QStringLiteral(".new"));
        } else if (!lastCopied.isEmpty() && hashOf(user) == lastCopied) {
            if (copyOver(source, user)) now.insert(name, shippedHash);
            else now.insert(name, lastCopied);
            logInfo() << "Player" << QStringLiteral("mpv folder: %1 updated").arg(name);
        } else {
            now.insert(name, lastCopied);
            if (lastCopied != shippedHash && hashOf(user + QStringLiteral(".new")) != shippedHash && copyOver(source, user + QStringLiteral(".new")))
                logInfo() << "Player" << QStringLiteral("mpv folder: %1 has your changes; the new default is %1.new").arg(name);
        }
    }
    for (auto it = copied.constBegin(); it != copied.constEnd(); ++it) {
        if (now.contains(it.key())) continue;
        const QString user = userDir + QLatin1Char('/') + it.key();
        if (hashOf(user) == it.value().toString()) QFile::remove(user);
    }
    QDir().mkpath(userDir);
    QSaveFile out(manifestPath);
    const QByteArray bytes = QJsonDocument(now).toJson(QJsonDocument::Compact);
    if (!out.open(QIODevice::WriteOnly) || out.write(bytes) != bytes.size() || !out.commit())
        logWarn() << "Player" << "could not write" << manifestPath;
}

namespace {

QString buildStamp(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) return QStringLiteral("none");
    const QByteArray head = file.read(4096);
    const quint32 pe = head.size() >= 0x40 ? qFromLittleEndian<quint32>(head.constData() + 0x3C) : 0;
    if (pe == 0 || pe + 12 > quint32(head.size()) || !head.mid(pe, 4).startsWith("PE"))
        return QString::number(file.size());
    return QString::number(qFromLittleEndian<quint32>(head.constData() + pe + 8), 16) + QLatin1Char('/')
           + QString::number(file.size());
}

QByteArray readSmallFile(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.read(256) : QByteArray();
}

// shaders vary by colour, depth and planes, not size; no card decodes the last clip
const QStringList kWarmClips{
    QStringLiteral("-c:v libx264 -pix_fmt yuv420p -color_primaries bt709 -color_trc bt709 -colorspace bt709"),
    QStringLiteral("-c:v libx264 -pix_fmt yuv420p -color_primaries smpte170m -color_trc smpte170m -colorspace smpte170m"),
    QStringLiteral("-c:v libx265 -pix_fmt yuv420p10le -color_primaries bt709 -color_trc bt709 -colorspace bt709"),
    QStringLiteral("-c:v libx265 -pix_fmt yuv420p10le -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc"),
    QStringLiteral("-c:v mpeg4 -pix_fmt yuv420p -color_primaries bt709 -color_trc bt709 -colorspace bt709")};

// between them they meet every scaler mpv writes for any video in any window (dev/player.md)
const QStringList kWarmWindows{
    QStringLiteral("352x198"), QStringLiteral("480x270"), QStringLiteral("800x450"), QStringLiteral("1408x792"),
    QStringLiteral("704x396"), QStringLiteral("960x540"), QStringLiteral("1920x1080"), QStringLiteral("429x239"),
    QStringLiteral("425x241"), QStringLiteral("640x358"), QStringLiteral("636x360"), QStringLiteral("858x478"),
    QStringLiteral("850x482"), QStringLiteral("1280x716"), QStringLiteral("1272x720"), QStringLiteral("320x180"),
    QStringLiteral("340x175"), QStringLiteral("300x185"), QStringLiteral("680x350"), QStringLiteral("600x370"), QStringLiteral("288x162"),
    QStringLiteral("192x108"), QStringLiteral("144x81"), QStringLiteral("115x65")};
}

QString ShaderCache::fingerprint(const QString &configDir) {
    QCryptographicHash shaders(QCryptographicHash::Sha1);
    QSet<QString> done;
    for (const ShaderChain &chain : ShaderChains::all())
        for (const auto &files : {chain.files, chain.lighter, chain.clean})
            for (const char *file : files) {
                if (done.contains(QLatin1String(file))) continue;
                done.insert(QLatin1String(file));
                QFile glsl(configDir + QStringLiteral("/shaders/") + QLatin1String(file));
                if (!glsl.open(QIODevice::ReadOnly)) continue;
                const QByteArray text = glsl.readAll();
                shaders.addData(text);
                shaders.addData(ShaderChains::patched(QString::fromUtf8(text)).toUtf8());
            }
    QFile config(configDir + QStringLiteral("/mpv.conf"));
    if (config.open(QIODevice::ReadOnly)) shaders.addData(config.readAll());
    const QStringList parts{buildStamp(Platform::moduleDir() + QStringLiteral("/libmpv-2.dll")),
                            buildStamp(VideoOutput::shaderCompilerPath()), QString::fromLatin1(shaders.result().toHex()),
                            QString::fromUtf8(VideoOutput::highPerformanceAdapter()), QLatin1String(kRendererOptions),
                            kWarmClips.join(QLatin1Char(' ')), kWarmWindows.join(QLatin1Char(' '))};
    return QString::fromLatin1(QCryptographicHash::hash(parts.join(QLatin1Char('|')).toUtf8(),
                                                        QCryptographicHash::Sha1).toHex());
}

namespace {
// nothing made for another mpv or with other settings is looked for again
void emptyCache(const QString &cache) {
    for (const QFileInfo &file : QDir(cache).entryInfoList(QDir::Files))
        if (file.fileName() != QLatin1String("seeded.txt")) QFile::remove(file.filePath());
    QDir().mkpath(cache);
}

// the running app removes it to stop the helper, as a video opens
QString warmupLock() { return Settings::tempDir() + QStringLiteral("/mpv/warming.lock"); }
}

void ShaderCache::seed(const QString &prepared) {
    const QByteArray made = readSmallFile(prepared + QStringLiteral("/warmed.txt"));
    if (made.isEmpty()) return;
    const QString cache = Settings::tempDir() + QStringLiteral("/mpv");
    if (readSmallFile(cache + QStringLiteral("/seeded.txt")) == made) return;
    emptyCache(cache);
    bool whole = true;
    for (const QFileInfo &file : QDir(prepared).entryInfoList(QDir::Files))
        whole = QFile::copy(file.filePath(), cache + QLatin1Char('/') + file.fileName()) && whole;
    if (!whole) {
        logWarn() << "Player" << "could not copy all the prepared shaders to" << cache;
        // the app compiles what is missing
        QFile::remove(cache + QStringLiteral("/warmed.txt"));
    }
    QFile seeded(cache + QStringLiteral("/seeded.txt"));
    if (seeded.open(QIODevice::WriteOnly)) seeded.write(made);
}

bool ShaderCache::startWarmup() {
    // re-runs the app's exe; a test program would start its whole run
    if (QFileInfo(QCoreApplication::applicationFilePath()).completeBaseName() != QLatin1String(APP_NAME)) return true;
    const QString cache = Settings::tempDir() + QStringLiteral("/mpv");
    const QString config = Settings::dataDir() + QStringLiteral("/mpv");
    const QByteArray stamp = fingerprint(config).toLatin1();
    if (readSmallFile(cache + QStringLiteral("/warmed.txt")) == stamp) return true;
    const auto younger = [](const QFileInfo &file, int seconds) {
        return file.exists() && file.lastModified().secsTo(QDateTime::currentDateTime()) < seconds;
    };
    // a failed run waits a day, unless the player or its shaders changed since
    const QFileInfo failed(cache + QStringLiteral("/warm-failed.txt"));
    if (younger(failed, 86400) && readSmallFile(failed.filePath()) == stamp) return true;
    // one is at work; a killed one leaves its lock behind
    if (Platform::onBattery() || younger(QFileInfo(warmupLock()), 1800)) return false;
    if (QFile lock(warmupLock()); !QDir().mkpath(cache) || !lock.open(QIODevice::WriteOnly)) return false;
    logInfo() << "Player" << "preparing the shaders in the background";
    QProcess::startDetached(QCoreApplication::applicationFilePath(),
                            {QStringLiteral("--warm-shaders"), cache, config, warmupLock()});
    return false;
}

void ShaderCache::stopWarmup() {
    QFile::remove(warmupLock());
}

int ShaderCache::warm(const QStringList &args) {
    SetPriorityClass(GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS);
    if (args.size() < 2) return 2;
    const QString cacheDir = args[0], configDir = args[1], lock = args.value(2);
    const QString dir = Settings::tempDir() + QStringLiteral("/warmup");
    const auto cleanup = qScopeGuard([&] {
        if (!lock.isEmpty()) QFile::remove(lock);
        QDir(dir).removeRecursively();
    });
    const QByteArray stamp = fingerprint(configDir).toLatin1();
    if (const QByteArray made = readSmallFile(cacheDir + QStringLiteral("/warmed.txt")); made == stamp) return 0;
    else if (!made.isEmpty() && lock.isEmpty()) emptyCache(cacheDir);
    QDir().mkpath(cacheDir);
    const auto fail = [&](const char *why) {
        logWarn() << "Player" << "could not prepare the shaders:" << why;
        QFile failed(cacheDir + QStringLiteral("/warm-failed.txt"));
        if (failed.open(QIODevice::WriteOnly)) failed.write(stamp);
        return 1;
    };

    Mpv::Handle mpv;
    VideoOutput::setOptions(mpv);
    mpv.set_option("config-dir", configDir.toUtf8().constData());
    mpv.set_option("config", "yes");
    mpv.set_option("gpu-shader-cache-dir", cacheDir.toUtf8().constData());
    mpv.set_option("d3d11-composition-size", kWarmWindows.first().toUtf8().constData());
    // no window shows this, and one would set the pace
    mpv.set_option("d3d11-sync-interval", "0");
    mpv.set_option("framedrop", "no");
    mpv.set_option("keepaspect", "no");
    mpv.set_option("tscale", "oversample");
    mpv.set_option("hwdec", "auto-safe");
    mpv.set_option("ao", "null");
    mpv.set_option("audio", "no");
    mpv.set_option("loop-file", "inf");
    mpv.set_option("osd-level", "0");
    mpv.set_option("ytdl", "no");
    if (mpv.initialize() < 0) return fail("mpv did not start");
    // a frame is asked for once the one before the last is drawn, its shaders compiled
    const auto drawn = [&mpv] {
        std::string shown = mpv.get_string("time-pos");
        QElapsedTimer clock;
        clock.start();
        for (int frames = 0; frames < 4;) {
            // all of ArtCNN's shaders are compiled for one frame, 17 s each
            if (clock.elapsed() > 600000) return false;
            if (const mpv_event *event = mpv.wait_event(0.001); event->event_id == MPV_EVENT_END_FILE
                && static_cast<const mpv_event_end_file *>(event->data)->reason == MPV_END_FILE_REASON_ERROR) return false;
            if (std::string now = mpv.get_string("time-pos"); now != shown) {
                shown = std::move(now);
                ++frames;
            }
        }
        return true;
    };

    QStringList chains{QString()};
    chains += ShaderChains::lists(configDir);
    QDir().mkpath(dir);
    for (qsizetype i = 0; i < kWarmClips.size(); ++i) {
        const QString clip = QStringLiteral("%1/%2.mp4").arg(dir).arg(i);
        QProcess::execute(Settings::toolPath(QStringLiteral("ffmpeg.exe")),
                          QStringList{"-loglevel", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=100:duration=10"}
                              + kWarmClips[i].split(QLatin1Char(' ')) + QStringList{clip});
        const QByteArray path = clip.toUtf8();
        const char *load[] = {"loadfile", path.constData(), nullptr};
        if (!QFile::exists(clip) || mpv.command(load) < 0 || !drawn()) return fail("a test clip did not play");
        // a paused picture and one with Smooth motion are drawn in two steps, by shaders of their own
        for (const bool twoSteps : {false, true}) {
            mpv.set_property("display-fps-override", twoSteps ? "240" : "0");
            mpv.set_property("video-sync", twoSteps ? "display-resample" : "audio");
            mpv.set_property("interpolation", twoSteps ? "yes" : "no");
            for (const char *deband : {"no", "yes"}) {
                mpv.set_property("deband", deband);
                for (const QString &chain : std::as_const(chains)) {
                    const QByteArray list = chain.toUtf8();
                    const char *set[] = {"change-list", "glsl-shaders", list.isEmpty() ? "clr" : "set", list.constData(), nullptr};
                    mpv.command(set);
                    for (const QString &window : kWarmWindows) {
                        if (!lock.isEmpty() && !QFile::exists(lock)) return 3;
                        mpv.set_property("d3d11-composition-size", window.toUtf8().constData());
                        if (!drawn()) return fail("no frame came");
                    }
                }
            }
        }
    }
    QFile::remove(cacheDir + QStringLiteral("/warm-failed.txt"));
    QFile done(cacheDir + QStringLiteral("/warmed.txt"));
    if (done.open(QIODevice::WriteOnly)) done.write(stamp);
    return 0;
}
