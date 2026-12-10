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
    // at quit the pictures still waiting are given up
    std::shared_ptr<std::atomic_bool> m_over = std::make_shared<std::atomic_bool>(false);
    // a site slow to answer holds up no drawing, and each that draws keeps some 40 MB
    QThreadPool m_fetches, m_drawings;
};
