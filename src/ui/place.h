#pragma once
#include <QCursor>
#include <QPointer>
#include <QQuickItem>
#include <QQuickAttachedPropertyPropagator>
#include <qqmlintegration.h>

// something without a look of its own that belongs to the item it is written in
class Belonging : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickItem *parent READ owner WRITE setOwner NOTIFY ownerChanged FINAL)
public:
    using QObject::QObject;
    QQuickItem *owner() const;
    void setOwner(QQuickItem *owner);

signals:
    void ownerChanged();

private:
    QPointer<QQuickItem> m_owner;
};

// what an item lies on, handed down to all that lies on it, and its pointer's shape
class Place : public QQuickAttachedPropertyPropagator {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
    QML_ATTACHED(Place)
    // 0 on the page, 1 over a video, 2 on a slip of paper that lies on a painting
    Q_PROPERTY(int side READ side NOTIFY sideChanged FINAL)
    Q_PROPERTY(bool over READ over WRITE setOver NOTIFY ownChanged FINAL)
    Q_PROPERTY(bool slip READ slip WRITE setSlip NOTIFY ownChanged FINAL)
    Q_PROPERTY(Qt::CursorShape pointer READ pointer WRITE setPointer NOTIFY pointerChanged FINAL)
    Q_PROPERTY(Place *self READ self CONSTANT FINAL)
public:
    explicit Place(QObject *parent = nullptr);
    static Place *qmlAttachedProperties(QObject *object) { return new Place(object); }

    int  side() const { return m_side; }
    bool over() const { return m_over; }
    void setOver(bool over);
    bool slip() const { return m_slip; }
    void setSlip(bool slip);
    Qt::CursorShape pointer() const;
    void setPointer(Qt::CursorShape shape);
    Place *self() { return this; }

signals:
    void sideChanged();
    void ownChanged();
    void pointerChanged();

protected:
    void attachedParentChange(QQuickAttachedPropertyPropagator *newParent, QQuickAttachedPropertyPropagator *oldParent) override;

private:
    void settle();
    bool m_over = false;
    bool m_slip = false;
    int  m_side = 0;
};
