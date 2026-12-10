#include "ui/stage.h"
#include <QColor>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QImageReader>
#include <QLoggingCategory>
#include <QMutex>
#include <QPointer>
#include <QQuickWindow>
#include <QRunnable>
#include <QSet>
#include <QThreadPool>
#include <QTimer>
#include <QVarLengthArray>
#include <rhi/qrhi.h>
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstring>
#include <map>
#include <unordered_map>
#include <vector>

struct StageAsset {
    enum State { Reading, Here, Missing };

    explicit StageAsset(const QString &file) : path(file) {}

    const QString path;
    State  state = Reading;
    QSizeF size;
    bool   flows = false;
    // a rig's, to be read only once state is Here
    int    columns = 0, rows = 0, frames = 0;
    float  ratio = 1;

    bool isRig() const { return path.endsWith(QLatin1String(".rig")); }

    bool read() {
        QMutexLocker lock(&m_lock);
        return isRig() ? readPoses() : readPixels();
    }

    // moved out since the GPU keeps a copy; a window made again reads them anew
    QImage pixels() {
        QMutexLocker lock(&m_lock);
        if (m_pixels.isNull()) readPixels();
        return std::exchange(m_pixels, QImage());
    }
    QByteArray poses() {
        QMutexLocker lock(&m_lock);
        if (m_poses.isEmpty()) readPoses();
        return std::exchange(m_poses, QByteArray());
    }

private:
    bool readPixels() {
        m_pixels = QImageReader(path).read();
        // kept unpremultiplied, as the shader applies opacity after the water has run
        m_pixels.convertTo(QImage::Format_RGBA8888);
        return !m_pixels.isNull();
    }

    // columns, rows, frames (int32), the picture's ratio (float), then each corner's x and y (uint16)
    bool readPoses() {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly)) return false;
        const QByteArray bytes = file.readAll();
        if (bytes.size() < 16) return false;
        qint32 grid[3];
        std::memcpy(grid, bytes.constData(), sizeof(grid));
        if (qint64(grid[0] + 1) * (grid[1] + 1) * grid[2] * 4 != bytes.size() - 16) return false;
        if (frames == 0) {
            std::memcpy(&ratio, bytes.constData() + 12, sizeof(ratio));
            columns = grid[0];
            rows    = grid[1];
            frames  = grid[2];
        }
        m_poses = bytes.sliced(16);
        return true;
    }

    QMutex     m_lock;
    QImage     m_pixels;
    QByteArray m_poses;
};

namespace {

QString resource(QLatin1StringView path) { return QStringLiteral(":/" MAIN_MODULE_URI "/") + path; }

void warnOnce(const QString &message) {
    static QMutex lock;
    static QSet<QString> told;
    QMutexLocker locker(&lock);
    if (told.contains(message)) return;
    told.insert(message);
    qWarning().noquote() << message;
}

// stage.glsl's Layer, name by name
struct Values {
    float at[4]{}, view[4]{0, 0, 1, 1}, soft[4]{}, grid[4]{}, place[4]{}, box[4]{}, edge[4]{}, jig[4]{};
    float ink[3]{}, t = 0, mul[3]{1, 1, 1}, run = 0.02f, air[3]{}, claw = 0, c1[3]{}, fade = 1, c2[3]{}, tint = 0, c3[3]{}, gone = 0;
    float fill[3]{0.98f, 0.94f, 0.84f}, ratio = 1, rim[3]{0.07f, 0.13f, 0.24f}, q = 0;
    float size[2]{}, px[2]{}, spot[2]{}, jam[2]{};
    float turn = 0, k = 1, dark = 0, glow = 0, flash = 0, lw = 0, unused[2]{};
};
static_assert(sizeof(Values) == 320);

struct Field { QLatin1StringView name; int first, count; };
#define FIELD(name) Field{QLatin1StringView(#name), int(offsetof(Values, name) / sizeof(float)), int(sizeof(Values::name) / sizeof(float))}
constexpr Field kFields[] = {
    FIELD(at), FIELD(view), FIELD(soft), FIELD(grid), FIELD(place), FIELD(box), FIELD(edge), FIELD(jig),
    FIELD(ink), FIELD(t), FIELD(mul), FIELD(run), FIELD(air), FIELD(claw), FIELD(c1), FIELD(fade), FIELD(c2), FIELD(tint),
    FIELD(c3), FIELD(gone), FIELD(fill), FIELD(ratio), FIELD(rim), FIELD(q), FIELD(size), FIELD(px), FIELD(spot), FIELD(jam),
    FIELD(turn), FIELD(k), FIELD(dark), FIELD(glow), FIELD(flash), FIELD(lw),
};
#undef FIELD

// what a scene hands over that is no value of the shader's
bool isPlacing(const QString &key) {
    static const QSet<QString> known{"pic", "flow", "shader", "id", "x", "y", "w", "h", "s", "sy"};
    return known.contains(key);
}

void take(Values &values, const QVariantMap &look) {
    for (auto it = look.cbegin(); it != look.cend(); ++it) {
        // an undefined one keeps its usual value, as with ??
        if (!it->isValid() || it->isNull()) continue;
        if (it.key() == QLatin1String("u")) {
            take(values, it->toMap());
            continue;
        }
        const auto field = std::find_if(std::begin(kFields), std::end(kFields), [&it](const Field &f) { return it.key() == f.name; });
        if (field == std::end(kFields)) {
            if (!isPlacing(it.key())) warnOnce(QStringLiteral("Stage: no layer knows \"%1\"").arg(it.key()));
            continue;
        }
        float *to = reinterpret_cast<float *>(&values) + field->first;
        const int type = it->typeId();
        if (field->count == 1) {
            *to = it->toFloat();
        } else if (type == QMetaType::QColor || type == QMetaType::QString) {
            const QColor color = type == QMetaType::QColor ? it->value<QColor>() : QColor::fromString(it->toString());
            const float parts[] = {color.redF(), color.greenF(), color.blueF(), color.alphaF()};
            std::copy_n(parts, field->count, to);
        } else {
            const QVariantList list = it->toList();
            for (int i = 0; i < std::min(field->count, int(list.size())); ++i) to[i] = list[i].toFloat();
        }
    }
}

template <int N>
void set(float (&to)[N], const float (&from)[N]) { std::copy_n(from, N, to); }

float number(const QVariantMap &look, const char *key, double otherwise) {
    const QVariant value = look.value(QLatin1String(key));
    return value.isValid() && !value.isNull() ? value.toFloat() : float(otherwise);
}

constexpr int kDotFloats = 6;

enum class Kind { Plate, Puppet, Dots };

// what one graphics device keeps for all stages, touched by its render thread alone
class Store {
public:
    struct Kept {
        std::weak_ptr<StageAsset>    asset;
        std::unique_ptr<QRhiTexture> texture;
        // a rig's triangles, the lowest row first so that a falling lip lies on top
        std::unique_ptr<QRhiBuffer>  corners;
        int count = 0;
    };

    static std::shared_ptr<Store> of(QRhi *gpu) {
        QMutexLocker locker(&s_lock);
        std::shared_ptr<Store> &store = s_stores[gpu];
        if (!store) {
            store = std::make_shared<Store>(gpu);
            gpu->addCleanupCallback([](QRhi *gone) {
                QMutexLocker locker(&s_lock);
                if (const std::shared_ptr<Store> store = s_stores.take(gone)) store->release();
            });
        }
        return store;
    }

    static void prune(QRhi *gpu) {
        QMutexLocker locker(&s_lock);
        if (const auto store = s_stores.constFind(gpu); store != s_stores.cend())
            std::erase_if((*store)->m_kept, [](const auto &entry) { return entry.second.asset.expired(); });
    }

    explicit Store(QRhi *gpu) : m_gpu(gpu) {
        const auto sampler = [gpu](QRhiSampler::Filter filter, QRhiSampler::Filter between, QRhiSampler::AddressMode edges) {
            std::unique_ptr<QRhiSampler> made(gpu->newSampler(filter, filter, between, edges, edges));
            made->create();
            return made;
        };
        m_mirrored = sampler(QRhiSampler::Linear, QRhiSampler::Linear, QRhiSampler::Mirror);
        m_clamped  = sampler(QRhiSampler::Linear, QRhiSampler::Linear, QRhiSampler::ClampToEdge);
        m_exact    = sampler(QRhiSampler::Nearest, QRhiSampler::None, QRhiSampler::ClampToEdge);
    }

    QRhi *gpu() const { return m_gpu; }

    const Kept &kept(const std::shared_ptr<StageAsset> &asset, QRhiResourceUpdateBatch *batch) {
        Kept &kept = m_kept[asset.get()];
        // another one may have had its address
        if (kept.asset.lock() == asset) return kept;
        kept = {};
        kept.asset = asset;
        if (asset->isRig()) keepPoses(kept, *asset, batch);
        else keepPixels(kept, asset->pixels(), batch);
        return kept;
    }

    // for a plate that draws all by itself
    QRhiTexture *blank(QRhiResourceUpdateBatch *batch) {
        if (!m_blank.texture) {
            QImage image(1, 1, QImage::Format_RGBA8888);
            image.fill(Qt::white);
            keepPixels(m_blank, image, batch);
        }
        return m_blank.texture.get();
    }

    std::unique_ptr<QRhiShaderResourceBindings> bindings(Kind kind, QRhiBuffer *values, QRhiTexture *picture, QRhiTexture *flow, QRhiTexture *poses) {
        using Binding = QRhiShaderResourceBinding;
        QVarLengthArray<Binding, 4> list{Binding::uniformBufferWithDynamicOffset(0, Binding::VertexStage | Binding::FragmentStage, values, sizeof(Values))};
        if (kind != Kind::Dots) {
            QRhiSampler *sampler = kind == Kind::Puppet ? m_clamped.get() : m_mirrored.get();
            list << Binding::sampledTexture(1, Binding::FragmentStage, picture, sampler) << Binding::sampledTexture(2, Binding::FragmentStage, flow, sampler);
        }
        if (kind == Kind::Puppet) list << Binding::sampledTexture(3, Binding::VertexStage, poses, m_exact.get());
        std::unique_ptr<QRhiShaderResourceBindings> made(m_gpu->newShaderResourceBindings());
        made->setBindings(list.cbegin(), list.cend());
        made->create();
        return made;
    }

    // null for a shader that is not there or does not compile
    QRhiGraphicsPipeline *pipeline(Kind kind, const QString &shader, const QRhiRenderPassDescriptor *pass) {
        const auto [at, fresh] = m_pipelines.try_emplace({kind, shader});
        std::unique_ptr<QRhiGraphicsPipeline> &made = at->second;
        if (!fresh) return made.get();
        if (!m_pass) m_pass.reset(pass->newCompatibleRenderPassDescriptor());
        std::unique_ptr<QRhiShaderResourceBindings> &layout = m_layouts[int(kind)];
        if (!layout) layout = bindings(kind, nullptr, nullptr, nullptr, nullptr);
        made.reset(m_gpu->newGraphicsPipeline());
        const QLatin1StringView vertex = kind == Kind::Plate ? QLatin1StringView("plate.vert")
                                       : kind == Kind::Puppet ? QLatin1StringView("puppet.vert") : QLatin1StringView("dots.vert");
        made->setShaderStages({{QRhiShaderStage::Vertex, code(vertex)}, {QRhiShaderStage::Fragment, code(shader + QLatin1String(".frag"))}});
        QRhiGraphicsPipeline::TargetBlend over;
        over.enable = true;
        made->setTargetBlends({over});
        made->setTopology(kind == Kind::Puppet ? QRhiGraphicsPipeline::Triangles : QRhiGraphicsPipeline::TriangleStrip);
        if (kind == Kind::Dots) {
            QRhiVertexInputLayout dots;
            dots.setBindings({{kDotFloats * sizeof(float), QRhiVertexInputBinding::PerInstance}});
            dots.setAttributes({{0, 0, QRhiVertexInputAttribute::Float4, 0}, {0, 1, QRhiVertexInputAttribute::Float2, 4 * sizeof(float)}});
            made->setVertexInputLayout(dots);
        }
        made->setShaderResourceBindings(layout.get());
        made->setRenderPassDescriptor(m_pass.get());
        if (!made->create()) {
            warnOnce(QStringLiteral("Stage: no pipeline for %1").arg(shader));
            made.reset();
        }
        return made.get();
    }

private:
    void release() {
        m_kept.clear();
        m_pipelines.clear();
        for (auto &layout : m_layouts) layout.reset();
        m_blank = {};
        m_pass.reset();
        m_mirrored.reset();
        m_clamped.reset();
        m_exact.reset();
    }

    void keepPixels(Kept &kept, const QImage &image, QRhiResourceUpdateBatch *batch) {
        kept.texture.reset(m_gpu->newTexture(QRhiTexture::RGBA8, image.size(), 1, QRhiTexture::MipMapped | QRhiTexture::UsedWithGenerateMips));
        kept.texture->create();
        batch->uploadTexture(kept.texture.get(), image);
        batch->generateMips(kept.texture.get());
    }

    void keepPoses(Kept &kept, StageAsset &rig, QRhiResourceUpdateBatch *batch) {
        const QByteArray poses = rig.poses();
        const int across = rig.columns + 1;
        kept.texture.reset(m_gpu->newTexture(QRhiTexture::RG16, QSize(across, (rig.rows + 1) * rig.frames)));
        kept.texture->create();
        batch->uploadTexture(kept.texture.get(), QRhiTextureUploadDescription({0, 0, QRhiTextureSubresourceUploadDescription(poses)}));
        std::vector<quint16> corners;
        corners.reserve(size_t(rig.columns) * rig.rows * 6);
        for (int row = rig.rows - 1; row >= 0; --row)
            for (int column = 0; column < rig.columns; ++column) {
                const int a = row * across + column, b = a + 1, c = a + across, d = c + 1;
                for (const int corner : {a, c, b, b, c, d}) corners.push_back(quint16(corner));
            }
        kept.count = int(corners.size());
        kept.corners.reset(m_gpu->newBuffer(QRhiBuffer::Immutable, QRhiBuffer::IndexBuffer, quint32(corners.size() * sizeof(quint16))));
        kept.corners->create();
        batch->uploadStaticBuffer(kept.corners.get(), corners.data());
    }

    static QShader code(const QString &name) {
        QFile file(resource(QLatin1StringView("src/ui/shaders/stage_")) + name + QLatin1String(".qsb"));
        if (!file.open(QIODevice::ReadOnly)) {
            warnOnce(QStringLiteral("Stage: no shader %1").arg(name));
            return {};
        }
        return QShader::fromSerialized(file.readAll());
    }

    static inline QMutex s_lock;
    static inline QHash<QRhi *, std::shared_ptr<Store>> s_stores;

    QRhi *m_gpu;
    std::unique_ptr<QRhiSampler> m_mirrored, m_clamped, m_exact;
    // without textures, since a pipeline only asks where they go
    std::unique_ptr<QRhiShaderResourceBindings> m_layouts[3];
    std::unordered_map<const StageAsset *, Kept> m_kept;
    Kept m_blank;
    std::map<std::pair<Kind, QString>, std::unique_ptr<QRhiGraphicsPipeline>> m_pipelines;
    std::unique_ptr<QRhiRenderPassDescriptor> m_pass;
};

}

struct Stage::Layer {
    Kind    kind = Kind::Plate;
    QString shader;
    std::shared_ptr<StageAsset> picture, flow, rig;
    Values  values;
    int     first = 0, count = 0;

    template <typename Each>
    bool all(Each each) const {
        return (!picture || each(*picture)) && (!flow || each(*flow)) && (!rig || each(*rig));
    }
};

struct Stage::Painting {
    QSizeF size;
    std::vector<Layer> layers;
    std::vector<float> dots;
};

class Stage::Renderer : public QQuickRhiItemRenderer {
protected:
    void initialize(QRhiCommandBuffer *) override {
        if (m_store && m_store->gpu() != rhi()) {
            m_bound.clear();
            m_values.reset();
            m_dots.reset();
            m_target.reset();
            m_store.reset();
        }
        if (!m_store) m_store = Store::of(rhi());
        if (m_target && m_canvas == colorTexture() && m_target->pixelSize() == m_canvas->pixelSize()) return;
        // of its own, since the item's comes with a depth buffer nobody here reads
        m_canvas = colorTexture();
        m_target.reset(rhi()->newTextureRenderTarget({QRhiColorAttachment(m_canvas)}));
        m_pass.reset(m_target->newCompatibleRenderPassDescriptor());
        m_target->setRenderPassDescriptor(m_pass.get());
        m_target->create();
        m_empty = true;
    }

    void synchronize(QQuickRhiItem *item) override {
        auto *stage = static_cast<Stage *>(item);
        m_painting = stage->m_shown;
        m_moving = stage->m_running;
    }

    void render(QRhiCommandBuffer *cb) override {
        // a stage that let its pictures go keeps the last image
        if (!m_painting && !m_empty) {
            m_bound.clear();
            return;
        }
        m_empty = false;
        QRhiResourceUpdateBatch *batch = rhi()->nextResourceUpdateBatch();
        const QSize pixels = m_target->pixelSize();
        const size_t count = m_painting ? m_painting->layers.size() : 0;
        const quint32 step = quint32(rhi()->ubufAligned(sizeof(Values)));
        std::vector<Bound *> bound(count);
        if (count > 0) {
            hold(m_values, QRhiBuffer::UniformBuffer, quint32(count) * step);
            char *to = m_values->beginFullDynamicBufferUpdateForCurrentFrame();
            for (size_t i = 0; i < count; ++i) {
                Values values = m_painting->layers[i].values;
                // pixels a point, whatever size the texture was given
                values.k = float(pixels.width() / m_painting->size.width());
                std::memcpy(to + i * step, &values, sizeof(values));
            }
            m_values->endFullDynamicBufferUpdateForCurrentFrame();
            if (const std::vector<float> &dots = m_painting->dots; !dots.empty()) {
                hold(m_dots, QRhiBuffer::VertexBuffer, quint32(dots.size() * sizeof(float)));
                std::memcpy(m_dots->beginFullDynamicBufferUpdateForCurrentFrame(), dots.data(), dots.size() * sizeof(float));
                m_dots->endFullDynamicBufferUpdateForCurrentFrame();
            }
            for (size_t i = 0; i < count; ++i) bound[i] = bind(m_painting->layers[i], batch);
        }

        cb->beginPass(m_target.get(), Qt::transparent, {1.0f, 0}, batch);
        cb->setViewport({0, 0, float(pixels.width()), float(pixels.height())});
        QRhiGraphicsPipeline *last = nullptr;
        for (size_t i = 0; i < count; ++i) {
            const Layer &layer = m_painting->layers[i];
            QRhiGraphicsPipeline *pipeline = m_store->pipeline(layer.kind, layer.shader, m_pass.get());
            if (!pipeline) continue;
            if (pipeline != last) cb->setGraphicsPipeline(last = pipeline);
            const QRhiCommandBuffer::DynamicOffset values(0, quint32(i) * step);
            cb->setShaderResources(bound[i]->bindings.get(), 1, &values);
            if (layer.kind == Kind::Puppet) {
                cb->setVertexInput(0, 0, nullptr, bound[i]->corners, 0, QRhiCommandBuffer::IndexUInt16);
                cb->drawIndexed(quint32(bound[i]->count));
            } else if (layer.kind == Kind::Dots) {
                const QRhiCommandBuffer::VertexInput dots(m_dots.get(), quint32(layer.first * kDotFloats * sizeof(float)));
                cb->setVertexInput(0, 1, &dots);
                cb->draw(4, quint32(layer.count));
            } else {
                cb->draw(4);
            }
        }
        cb->endPass();

        // a splash is back within seconds, so what one frame leaves out stays bound for a while
        std::erase_if(m_bound, [this](const std::unique_ptr<Bound> &entry) {
            entry->idle = entry->used ? 0 : entry->idle + 1;
            entry->used = false;
            return entry->idle > (m_moving ? 240 : 0);
        });
    }

private:
    struct Bound {
        Kind kind;
        std::shared_ptr<StageAsset> picture, flow, rig;
        std::unique_ptr<QRhiShaderResourceBindings> bindings;
        QRhiBuffer *corners = nullptr;
        int  count = 0, idle = 0;
        bool used = false;
    };

    void hold(std::unique_ptr<QRhiBuffer> &buffer, QRhiBuffer::UsageFlag use, quint32 bytes) {
        if (!buffer) buffer.reset(rhi()->newBuffer(QRhiBuffer::Dynamic, use, 0));
        if (buffer->size() >= bytes) return;
        buffer->setSize(std::max(bytes + bytes / 2, 8192u));
        buffer->create();
    }

    Bound *bind(const Layer &layer, QRhiResourceUpdateBatch *batch) {
        const auto same = std::find_if(m_bound.cbegin(), m_bound.cend(), [&layer](const std::unique_ptr<Bound> &b) {
            return b->kind == layer.kind && b->picture == layer.picture && b->flow == layer.flow && b->rig == layer.rig;
        });
        if (same != m_bound.cend()) {
            (*same)->used = true;
            return same->get();
        }
        auto made = std::make_unique<Bound>();
        made->kind    = layer.kind;
        made->picture = layer.picture;
        made->flow    = layer.flow;
        made->rig     = layer.rig;
        made->used    = true;
        QRhiTexture *picture = layer.picture ? m_store->kept(layer.picture, batch).texture.get() : m_store->blank(batch);
        QRhiTexture *flow = layer.flow ? m_store->kept(layer.flow, batch).texture.get() : picture;
        QRhiTexture *poses = nullptr;
        if (layer.rig) {
            const Store::Kept &rig = m_store->kept(layer.rig, batch);
            poses = rig.texture.get();
            made->corners = rig.corners.get();
            made->count   = rig.count;
        }
        made->bindings = m_store->bindings(layer.kind, m_values.get(), picture, flow, poses);
        m_bound.push_back(std::move(made));
        return m_bound.back().get();
    }

    std::shared_ptr<Store> m_store;
    std::shared_ptr<const Painting> m_painting;
    bool m_moving = false, m_empty = true;
    QRhiTexture *m_canvas = nullptr;
    std::unique_ptr<QRhiRenderPassDescriptor> m_pass;
    std::unique_ptr<QRhiTextureRenderTarget> m_target;
    std::unique_ptr<QRhiBuffer> m_values, m_dots;
    std::vector<std::unique_ptr<Bound>> m_bound;
};

// one clock and one shelf of pictures for all stages, on the GUI thread
class Stage::Room : public QObject {
public:
    static Room *here(bool make = true) {
        static QPointer<Room> room;
        if (!room && make) room = new Room(QCoreApplication::instance());
        return room;
    }

    std::shared_ptr<StageAsset> asset(const QString &path) {
        Shelved &shelved = m_shelf[path];
        if (!shelved.asset) shelved.asset = fetch(path);
        return shelved.asset;
    }

    void clockChanged() {
        int fastest = 0;
        for (const Stage *stage : std::as_const(stages))
            if (ticks(stage)) fastest = std::max(fastest, stage->m_fps);
        if (fastest == 0) {
            m_ticks.stop();
            return;
        }
        // all paint in the same frames, or the window would be drawn for each of them
        m_ticks.setInterval(fastest > 30 ? 16 : 33);
        if (m_ticks.isActive()) return;
        m_watch.start();
        m_ticks.start();
    }

    static QString flowOf(const QString &path) { return path.chopped(5) + QLatin1String("-f.webp"); }

    QSet<Stage *> stages;
    // windows drawn into, whose graphics devices keep textures
    QList<QPointer<QQuickWindow>> windows;
    double time = 0;

private:
    struct Shelved {
        std::shared_ptr<StageAsset> asset;
        int idle = 0;
    };

    explicit Room(QObject *parent) : QObject(parent) {
        m_readers.setMaxThreadCount(4);
        m_ticks.setTimerType(Qt::PreciseTimer);
        m_ticks.callOnTimeout(this, [this] { tick(); });
        m_sweeps.setInterval(20'000);
        m_sweeps.callOnTimeout(this, [this] { sweep(); });
    }
    ~Room() override {
        m_readers.clear();
        m_readers.waitForDone();
    }

    static bool ticks(const Stage *stage) { return stage->m_running && stage->isVisible() && stage->window(); }

    void tick() {
        // a stall, or the time asleep, must not make the sea jump
        time += std::min(m_watch.nsecsElapsed() / 1e9, 0.1);
        m_watch.start();
        for (Stage *stage : std::as_const(stages)) {
            if (!ticks(stage) || time < stage->m_due - 0.004) continue;
            const double gap = 1.0 / stage->m_fps;
            stage->m_due = std::clamp(stage->m_due + gap, time, time + gap);
            stage->m_ran = true;
            stage->m_time = time;
            stage->repaint();
        }
    }

    std::shared_ptr<StageAsset> fetch(const QString &path) {
        auto asset = std::make_shared<StageAsset>(path);
        if (!asset->isRig()) {
            asset->size  = QImageReader(path).size();
            asset->flows = QFile::exists(flowOf(path));
        }
        if (!QFile::exists(path)) {
            warnOnce(QStringLiteral("Stage: no picture %1").arg(path));
            asset->state = StageAsset::Missing;
            return asset;
        }
        if (!m_sweeps.isActive()) m_sweeps.start();
        m_readers.start([this, asset] {
            const bool read = asset->read();
            QMetaObject::invokeMethod(this, [this, asset, read] {
                asset->state = read ? StageAsset::Here : StageAsset::Missing;
                if (!read) warnOnce(QStringLiteral("Stage: %1 cannot be read").arg(asset->path));
                for (Stage *stage : std::as_const(stages))
                    if (!stage->m_ready) stage->repaint();
            }, Qt::QueuedConnection);
        });
        return asset;
    }

    // pictures outlast their last stage by a minute or two, since the way back to a page is short
    void sweep() {
        constexpr int kSweeps = 3;
        for (Stage *stage : std::as_const(stages)) {
            stage->m_unseen = stage->isVisible() ? 0 : stage->m_unseen + 1;
            if (stage->m_unseen >= kSweeps && stage->m_shown) stage->forget();
        }
        const auto gone = m_shelf.removeIf([](QHash<QString, Shelved>::iterator it) {
            it->idle = it->asset.use_count() > 1 ? 0 : it->idle + 1;
            return it->idle >= kSweeps;
        });
        if (m_shelf.isEmpty()) m_sweeps.stop();
        if (gone == 0) return;
        for (const QPointer<QQuickWindow> &window : std::as_const(windows))
            if (window) window->scheduleRenderJob(QRunnable::create([window = window.data()] { Store::prune(window->rhi()); }), QQuickWindow::NoStage);
        windows.removeIf([](const QPointer<QQuickWindow> &window) { return !window; });
    }

    QTimer m_ticks, m_sweeps;
    QElapsedTimer m_watch;
    QHash<QString, Shelved> m_shelf;
    QThreadPool m_readers;
};

Stage::Stage(QQuickItem *parent)
    : QQuickRhiItem(parent)
{
    setAlphaBlending(true);
    setAutoRenderTarget(false);
    Room::here()->stages.insert(this);
}

Stage::~Stage() {
    if (Room *room = Room::here(false)) {
        room->stages.remove(this);
        room->clockChanged();
    }
}

void Stage::setFolder(const QString &folder) {
    if (m_folder == folder) return;
    m_folder = folder;
    emit folderChanged();
    repaint();
}

void Stage::setRunning(bool running) {
    if (m_running == running) return;
    m_running = running;
    emit runningChanged();
    clockChanged();
}

void Stage::setFps(int fps) {
    fps = std::clamp(fps, 1, 60);
    if (m_fps == fps) return;
    m_fps = fps;
    emit fpsChanged();
    clockChanged();
}

void Stage::setStill(double still) {
    if (m_still == still) return;
    m_still = still;
    emit stillChanged();
    if (!m_ran) repaint();
}

void Stage::clockChanged() {
    m_due = 0;
    Room::here()->clockChanged();
}

void Stage::repaint() {
    // a repaint asked for by the painting itself would never end
    if (m_next) return;
    m_dirty = true;
    polish();
}

// pages stay loaded, so one nobody sees hands its pictures back and keeps only its last image
void Stage::forget() {
    m_shown.reset();
    m_dirty = true;
    update();
}

QString Stage::pathOf(const QString &name) const {
    const QString place = name.contains(QLatin1Char('/')) ? name : m_folder + QLatin1Char('/') + name;
    return resource(QLatin1StringView("resources/themes/")) + place;
}

QSizeF Stage::pictureSize(const QString &name) const {
    return Room::here()->asset(pathOf(name) + QLatin1String(".webp"))->size;
}

void Stage::updatePolish() {
    // the rest waits for itemChange or geometryChange
    if (!m_dirty || !isVisible() || width() < 1 || height() < 1) return;
    m_dirty = false;
    if (!m_ran) m_time = m_running ? Room::here()->time : m_still;
    emit timeChanged();
    m_next = std::make_unique<Painting>();
    m_next->size = size();
    if (m_shown) m_next->layers.reserve(m_shown->layers.size() + 4);
    emit paint(m_time);
    const std::shared_ptr<Painting> painted(std::move(m_next));
    const bool ready = std::all_of(painted->layers.cbegin(), painted->layers.cend(), [](const Layer &layer) {
        return layer.all([](const StageAsset &asset) { return asset.state != StageAsset::Reading; });
    });
    if (ready) {
        std::erase_if(painted->layers, [](const Layer &layer) {
            return !layer.all([](const StageAsset &asset) { return asset.state == StageAsset::Here; });
        });
        m_shown = painted;
        QQuickWindow *shownIn = window();
        QList<QPointer<QQuickWindow>> &windows = Room::here()->windows;
        if (shownIn && !windows.contains(shownIn)) windows << shownIn;
        update();
    }
    if (m_ready == ready) return;
    m_ready = ready;
    emit readyChanged();
}

void Stage::dress(Layer &layer, const QVariantMap &look, const QString &picture) {
    layer.values.t = float(m_time);
    take(layer.values, look);
    set(layer.values.size, {float(m_next->size.width()), float(m_next->size.height())});
    if (picture.isEmpty()) return;
    const QString path = pathOf(picture) + QLatin1String(".webp");
    layer.picture = Room::here()->asset(path);
    if (const QString flow = look.value(QStringLiteral("flow")).toString(); !flow.isEmpty())
        layer.flow = Room::here()->asset(pathOf(flow) + QLatin1String(".webp"));
    else if (layer.picture->flows)
        layer.flow = Room::here()->asset(Room::flowOf(path));
}

void Stage::plate(const QVariantMap &look) {
    if (!m_next) return;
    Layer &layer = m_next->layers.emplace_back();
    const QString shader = look.value(QStringLiteral("shader")).toString();
    layer.shader = shader.isEmpty() ? QStringLiteral("stream") : shader;
    dress(layer, look, look.value(QStringLiteral("pic")).toString());
    set(layer.values.at, {number(look, "x", 0), number(look, "y", 0), number(look, "w", width()), number(look, "h", height())});
    if (layer.picture && !layer.picture->size.isEmpty())
        layer.values.ratio = float(layer.picture->size.height() / layer.picture->size.width());
}

void Stage::puppet(const QVariantMap &look) {
    if (!m_next) return;
    const QString id = look.value(QStringLiteral("id")).toString(), picture = look.value(QStringLiteral("pic")).toString();
    Layer &layer = m_next->layers.emplace_back();
    layer.kind = Kind::Puppet;
    layer.shader = QStringLiteral("puppet");
    dress(layer, look, picture.isEmpty() ? id : picture);
    layer.rig = Room::here()->asset(pathOf(id) + QLatin1String(".rig"));
    const float s = number(look, "s", 0);
    set(layer.values.place, {number(look, "x", 0), number(look, "y", 0), s, s * number(look, "sy", 1)});
    if (layer.rig->state == StageAsset::Here) {
        set(layer.values.grid, {float(layer.rig->columns), float(layer.rig->rows), float(layer.rig->frames), layer.rig->ratio});
        layer.values.ratio = layer.rig->ratio;
    }
    layer.values.q = std::clamp(layer.values.q, 0.0f, 1.0f);
}

void Stage::dots(const QVariantList &dots, const QVariantMap &look) {
    if (!m_next || dots.isEmpty()) return;
    Layer &layer = m_next->layers.emplace_back();
    layer.kind = Kind::Dots;
    layer.shader = QStringLiteral("dots");
    dress(layer, look, {});
    std::vector<float> &all = m_next->dots;
    layer.first = int(all.size() / kDotFloats);
    layer.count = int(dots.size());
    all.reserve(all.size() + dots.size() * kDotFloats);
    for (const QVariant &dot : dots) {
        const QVariantList parts = dot.toList();
        float full[kDotFloats] = {0, 0, 0, 0, 0, 1};
        for (int i = 0; i < std::min(kDotFloats, int(parts.size())); ++i) full[i] = parts[i].toFloat();
        all.insert(all.end(), std::begin(full), std::end(full));
    }
}

QQuickRhiItemRenderer *Stage::createRenderer() { return new Renderer; }

void Stage::geometryChange(const QRectF &now, const QRectF &before) {
    QQuickRhiItem::geometryChange(now, before);
    if (now.size() != before.size()) repaint();
}

void Stage::itemChange(ItemChange change, const ItemChangeData &data) {
    QQuickRhiItem::itemChange(change, data);
    if (change != ItemVisibleHasChanged && change != ItemSceneChange) return;
    clockChanged();
    if (m_dirty) polish();
}
