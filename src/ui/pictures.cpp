#include "ui/pictures.h"
#include "net/client.h"
#include <QBuffer>
#include <QCache>
#include <QFile>
#include <QImageReader>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlFile>
#include <QQmlNetworkAccessManagerFactory>
#include <QQuickImageProvider>
#include <QQuickWindow>
#include <QSGImageNode>
#include <QThread>
#include <QThreadPool>
#include <private/qimage_p.h>
#include <private/qquickitem_p.h>
#include <private/qquickpixmap_p.h>
#include <private/qsgcontext_p.h>
#include <atomic>
#include <functional>
#include <memory>

namespace {

struct Want {
    QSize size;
    QQuickImageProviderOptions options;
};

QImage read(QIODevice *from, const Want &want, QSize *original = nullptr, QString *wrong = nullptr) {
    QImageReader reader(from);
    const QSize own  = reader.size();
    const QSize size = QQuickImageProviderWithOptions::loadSize(own, want.size, reader.format(), want.options);
    // Qt blows a small one up to what is asked for, which costs memory and shows nothing more
    if (size.isValid() && (size.width() < own.width() || reader.format().startsWith("svg"))) reader.setScaledSize(size);
    QImage image = reader.read();
    if (original) *original = own.isValid() ? own : image.size();
    if (image.isNull()) {
        if (wrong) *wrong = reader.errorString();
        return image;
    }
    const bool clear = image.hasAlphaChannel() && image.data_ptr()->checkForAlphaPixels();
    image.convertTo(clear ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32);
    return image;
}

class Texture : public QQuickTextureFactory {
public:
    using Again = std::function<QImage()>;
    Texture(QImage image, Again again) : m_image(std::move(image)), m_size(m_image.size()), m_again(std::move(again)) {
        m_pixel.setColorSpace(m_image.colorSpace());
    }

    // asked once more only for a second window or after the graphics card was lost
    QSGTexture *createTexture(QQuickWindow *window) const override {
        const QImage image = m_image.isNull() ? m_again() : std::exchange(m_image, QImage());
        return window->createTextureFromImage(image, QQuickWindow::TextureCanUseAtlas);
    }
    QSize  textureSize() const override { return m_size; }
    int    textureByteCount() const override { return m_size.width() * m_size.height() * 4; }
    // every Image that shares the texture asks this for nothing but the colour space
    QImage image() const override { return m_image.isNull() ? m_pixel : m_image; }

private:
    mutable QImage m_image;
    QImage m_pixel{1, 1, QImage::Format_RGB32};
    const QSize m_size;
    const Again m_again;
};

QUrl addressIn(const QString &id) { return QUrl::fromEncoded(QByteArray::fromBase64(id.toLatin1(), QByteArray::Base64UrlEncoding)); }

// image://local/<address>, read at once or on Qt's own thread, as the Image asks
class LocalPictures : public QQuickImageProviderWithOptions {
public:
    LocalPictures() : QQuickImageProviderWithOptions(Texture) {}

    QQuickTextureFactory *requestTexture(const QString &id, QSize *size, const QSize &asked, const QQuickImageProviderOptions &options) override {
        const Want want{asked, options};
        const auto load = [path = QQmlFile::urlToLocalFileOrQrc(addressIn(id)), want](QSize *original) {
            QFile file(path);
            return file.open(QIODevice::ReadOnly) ? read(&file, want, original) : QImage();
        };
        QImage image = load(size);
        if (image.isNull()) return nullptr;
        return new ::Texture(std::move(image), [load] { return load(nullptr); });
    }
};

// image://glyph/<icon>/<colour>, whose shapes stay, as each is asked for in several colours
class Glyphs : public QQuickImageProvider {
public:
    Glyphs() : QQuickImageProvider(Texture) {}

    QQuickTextureFactory *requestTexture(const QString &id, QSize *size, const QSize &asked) override {
        const QString name = id.section(QLatin1Char('/'), 0, 0);
        const QRgb colour = id.section(QLatin1Char('/'), 1).toUInt(nullptr, 16);
        const QImage shape = shapeOf(name, asked.width());
        if (shape.isNull()) return nullptr;
        *size = shape.size();
        return new ::Texture(dyed(shape, colour), [shape, colour] { return dyed(shape, colour); });
    }

private:
    static QImage shapeOf(const QString &name, int wide) {
        static QCache<std::pair<QString, int>, QImage> shapes(4 << 20);
        static QMutex lock;
        QMutexLocker locker(&lock);
        const std::pair key(name, wide);
        if (const QImage *known = shapes.object(key)) return *known;
        QImageReader reader(QStringLiteral(":/App/resources/icons/%1.svg").arg(name));
        reader.setScaledSize(reader.size().scaled(wide, wide, Qt::KeepAspectRatio));
        const QImage shape = reader.read().convertToFormat(QImage::Format_Alpha8);
        if (!shape.isNull()) shapes.insert(key, new QImage(shape), shape.sizeInBytes());
        return shape;
    }
    static QImage dyed(const QImage &shape, QRgb colour) {
        QImage image(shape.size(), QImage::Format_ARGB32_Premultiplied);
        QRgb dyes[256];
        for (int a = 0; a < 256; ++a) dyes[a] = qPremultiply(qRgba(qRed(colour), qGreen(colour), qBlue(colour), (qAlpha(colour) * a + 127) / 255));
        for (int y = 0; y < shape.height(); ++y) {
            const uchar *from = shape.constScanLine(y);
            auto *to = reinterpret_cast<QRgb *>(image.scanLine(y));
            for (int x = 0; x < shape.width(); ++x) to[x] = dyes[from[x]];
        }
        return image;
    }
};

struct Job {
    Job(QUrl address, Want wanted) : url(std::move(address)), want(std::move(wanted)) {}

    const QUrl url;
    const Want want;
    std::atomic_bool given = false;
    QPointer<QNetworkReply> reply;
    QImage     image;
    QByteArray bytes;
    QString    wrong;

    void decode() {
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::ReadOnly);
        QString why;
        image = read(&buffer, want, nullptr, &why);
        if (image.isNull()) {
            wrong = QStringLiteral("Error decoding: %1: %2").arg(url.toString(), why);
            return;
        }
        // what a lost graphics card needs again is kept small
        if (bytes.size() <= qsizetype(image.width()) * image.height() / 2) return;
        QByteArray small;
        QBuffer packed(&small);
        packed.open(QIODevice::WriteOnly);
        if (image.save(&packed, image.hasAlphaChannel() ? "WEBP" : "JPG", 92)) {
            small.squeeze();
            bytes = small;
        }
    }

    void ask(QQuickImageResponse *asker) {
        QMutexLocker lock(&m_lock);
        m_asker = asker;
    }
    void finish() {
        QMutexLocker lock(&m_lock);
        // queued, as its own thread deletes it while a signal sent from here is still under way
        if (m_asker) QMetaObject::invokeMethod(m_asker, &QQuickImageResponse::finished, Qt::QueuedConnection);
    }

private:
    QMutex m_lock;
    QQuickImageResponse *m_asker = nullptr;
};

// on a thread of its own, with one manager, so that a site's pictures share its connections
class Loader : public QObject {
public:
    Loader() { m_readers.setMaxThreadCount(std::clamp(QThread::idealThreadCount() / 4, 2, 6)); }
    ~Loader() override {
        m_readers.clear();
        m_readers.waitForDone();
    }

    void take(const std::shared_ptr<Job> &job) {
        m_waiting.append(job);
        next();
    }
    void drop(const std::shared_ptr<Job> &job) {
        if (job->reply) job->reply->abort();
        else if (m_waiting.removeOne(job)) job->finish();
    }

private:
    void next() {
        while (m_running < 16 && !m_waiting.isEmpty()) start(m_waiting.takeFirst());
    }
    void start(const std::shared_ptr<Job> &job) {
        if (job->given) return job->finish();
        if (!m_web) m_web = imageNetworkFactory()->create(this);
        ++m_running;
        QNetworkReply *reply = m_web->get(QNetworkRequest(job->url));
        job->reply = reply;
        connect(reply, &QNetworkReply::finished, this, [this, job, reply] {
            --m_running;
            job->reply = nullptr;
            reply->deleteLater();
            if (reply->error()) job->wrong = reply->errorString();
            else {
                job->bytes = reply->readAll();
                job->bytes.squeeze();
            }
            if (job->given || !job->wrong.isEmpty()) job->finish();
            else m_readers.start([job] {
                if (!job->given) job->decode();
                job->finish();
            });
            next();
        });
    }

    QNetworkAccessManager *m_web = nullptr;
    QList<std::shared_ptr<Job>> m_waiting;
    int m_running = 0;
    QThreadPool m_readers;
};

class Response : public QQuickImageResponse {
public:
    Response(std::shared_ptr<Job> job, Loader *loader) : m_job(std::move(job)), m_loader(loader) { m_job->ask(this); }
    ~Response() override { m_job->ask(nullptr); }

    QQuickTextureFactory *textureFactory() const override {
        if (m_job->image.isNull()) return nullptr;
        return new Texture(std::exchange(m_job->image, QImage()), [bytes = m_job->bytes, want = m_job->want] {
            QBuffer buffer;
            buffer.setData(bytes);
            buffer.open(QIODevice::ReadOnly);
            return read(&buffer, want);
        });
    }
    QString errorString() const override { return m_job->wrong; }
    void cancel() override {
        m_job->given = true;
        QMetaObject::invokeMethod(m_loader, [loader = m_loader, job = m_job] { loader->drop(job); }, Qt::QueuedConnection);
    }

private:
    const std::shared_ptr<Job> m_job;
    Loader *const m_loader;
};

// image://web/<address>
class WebPictures : public QQuickImageProviderWithOptions {
public:
    WebPictures() : QQuickImageProviderWithOptions(ImageResponse, ForceAsynchronousImageLoading) {
        m_thread.setObjectName(QStringLiteral("Pictures"));
        m_loader->moveToThread(&m_thread);
        QObject::connect(&m_thread, &QThread::finished, m_loader, &QObject::deleteLater);
        m_thread.start();
    }
    ~WebPictures() override {
        m_thread.quit();
        m_thread.wait();
    }

    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &asked, const QQuickImageProviderOptions &options) override {
        const auto job = std::make_shared<Job>(addressIn(id), Want{asked, options});
        auto *response = new Response(job, m_loader);
        QMetaObject::invokeMethod(m_loader, [loader = m_loader, job] { loader->take(job); }, Qt::QueuedConnection);
        return response;
    }

private:
    QThread m_thread;
    Loader *const m_loader = new Loader;
};

QQmlEngine *served(const QObject *asker) {
    QQmlEngine *engine = qmlEngine(asker);
    if (engine && !engine->imageProvider(QStringLiteral("local"))) {
        engine->addImageProvider(QStringLiteral("local"), new LocalPictures);
        engine->addImageProvider(QStringLiteral("web"), new WebPictures);
        engine->addImageProvider(QStringLiteral("glyph"), new Glyphs);
    }
    return engine;
}

}

void Picture::load() {
    const QQmlContext *context = qmlContext(this);
    const QUrl url = context ? context->resolvedUrl(source()) : source();
    const QString scheme = url.scheme();
    const bool web = scheme == QLatin1String("https") || scheme == QLatin1String("http");
    const bool local = scheme == QLatin1String("qrc") || scheme == QLatin1String("file");
    // drawings are small and drawn anew at each size, which Qt does itself
    if ((!web && !local) || url.path().endsWith(QLatin1String(".svg"), Qt::CaseInsensitive)) {
        QQuickImage::load();
        return;
    }
    served(this);
    QUrl own;
    own.setScheme(QStringLiteral("image"));
    own.setHost(web ? QStringLiteral("web") : QStringLiteral("local"));
    own.setPath(QLatin1Char('/') + QString::fromLatin1(url.toEncoded().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals)));
    loadPixmap(own, LoadPixmapOptions(HandleDPR | UseProviderOptions));
}

void Glyph::setName(const QString &name) {
    if (m_name == name) return;
    m_name = name;
    redraw();
    emit nameChanged();
}

void Glyph::setFilled(bool filled) {
    if (m_filled == filled) return;
    m_filled = filled;
    redraw();
    emit filledChanged();
}

void Glyph::setColor(const QColor &color) {
    if (m_color == color) return;
    m_color = color;
    redraw();
    emit colorChanged();
}

void Glyph::setSize(int size) {
    if (m_size == size) return;
    m_size = size;
    setImplicitSize(size, size);
    redraw();
    emit sizeChanged();
}

void Glyph::redraw() {
    m_stale = true;
    polish();
}

// drawn once it is in sight, as many never are
void Glyph::updatePolish() {
    if (!m_stale || !isVisible() || !window()) return;
    m_stale = false;
    m_picture.clear();
    if (!m_name.isEmpty() && m_size > 0) {
        // twice as fine, so that it stays sharp between two pixels
        const int wide = qCeil(m_size * 2 * window()->effectiveDevicePixelRatio());
        const QString twin = m_filled && !m_name.endsWith(QLatin1String("-off")) ? QStringLiteral("-fill") : QString();
        m_picture.load(served(this), QUrl(QStringLiteral("image://glyph/%1%2/%3").arg(m_name, twin, QString::number(m_color.rgba(), 16))), QRect(), QSize(wide, wide));
        if (m_picture.isError()) qmlWarning(this) << "no icon " << m_name << twin;
    }
    update();
}

QSGNode *Glyph::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *node = static_cast<QSGImageNode *>(old);
    QSGTexture *texture = m_picture.isReady() ? QQuickItemPrivate::get(this)->sceneGraphRenderContext()->textureForFactory(m_picture.textureFactory(), window()) : nullptr;
    if (!texture) {
        delete node;
        return nullptr;
    }
    if (!node) node = window()->createImageNode();
    node->setTexture(texture);
    node->setFiltering(QSGTexture::Linear);
    node->setSourceRect(QRectF(QPointF(), texture->textureSize()));
    // on whole pixels, as an anchor to the middle puts it
    const auto middle = [](qreal length) { return (int(length) + 1) / 2; };
    node->setRect(middle(width()) - middle(m_size), middle(height()) - middle(m_size), m_size, m_size);
    return node;
}

void Glyph::itemChange(ItemChange change, const ItemChangeData &value) {
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange) redraw();
    else if (change == ItemVisibleHasChanged && value.boolValue && m_stale) polish();
    QQuickItem::itemChange(change, value);
}

void Glyph::geometryChange(const QRectF &now, const QRectF &was) {
    if (now.size() != was.size()) update();
    QQuickItem::geometryChange(now, was);
}
