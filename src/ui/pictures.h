#pragma once
#include <private/qquickimage_p.h>
#include <private/qquickpixmap_p.h>

// the app's Image: once drawn, only the graphics card keeps its pixels, where Qt's keeps a copy
class Picture : public QQuickImage {
    Q_OBJECT
    QML_ELEMENT
public:
    using QQuickImage::QQuickImage;

protected:
    void load() override;
};

// an icon in one colour, as large as size, in the middle of its item; those alike share one picture
class Glyph : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString name READ name WRITE setName NOTIFY nameChanged FINAL)
    // its -fill twin, for what is on or chosen; struck-out icons are off
    Q_PROPERTY(bool filled READ filled WRITE setFilled NOTIFY filledChanged FINAL)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged FINAL)
    Q_PROPERTY(int size READ size WRITE setSize NOTIFY sizeChanged FINAL)
public:
    explicit Glyph(QQuickItem *parent = nullptr) : QQuickItem(parent) { setFlag(ItemHasContents); }

    QString name() const { return m_name; }
    void setName(const QString &name);
    bool filled() const { return m_filled; }
    void setFilled(bool filled);
    QColor color() const { return m_color; }
    void setColor(const QColor &color);
    int size() const { return m_size; }
    void setSize(int size);

signals:
    void nameChanged();
    void filledChanged();
    void colorChanged();
    void sizeChanged();

protected:
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void geometryChange(const QRectF &now, const QRectF &was) override;

private:
    void redraw();
    QString m_name;
    QColor  m_color = Qt::black;
    int     m_size = 0;
    bool    m_filled = false;
    bool    m_stale = false;
    QQuickPixmap m_picture;
};
