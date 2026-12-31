#pragma once
#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QThreadPool>
#include <atomic>
#include <memory>

// image://ink/<draw|cut>/<w>x<h>/<zoom>/<address>; draw gives R lines and blacks, G dots, B lines
class Inker : public QQuickAsyncImageProvider {
public:
    Inker();
    ~Inker() override;
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    static QImage cut(const QImage &picture, QSize size, double zoom);
    static QImage draw(const QImage &picture, QSize size);

private:
    std::shared_ptr<std::atomic_bool> m_over = std::make_shared<std::atomic_bool>(false);
    // a slow site holds up no drawing, and each picture being drawn keeps some 40 MB
    QThreadPool m_fetches, m_drawings;
};
