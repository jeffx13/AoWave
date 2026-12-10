#pragma once
#include <QCoreApplication>
#include <QPointer>
#include <QQuickItem>
#include <qqmlintegration.h>

// hands the wheel to a list that is clipped away here, where Qt looks for nothing of it
class WheelPass : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickItem *to READ to WRITE setTo NOTIFY toChanged FINAL)
public:
    QQuickItem *to() const { return m_to; }
    void setTo(QQuickItem *to)
    {
        if (m_to == to) return;
        m_to = to;
        emit toChanged();
    }

signals:
    void toChanged();

protected:
    void wheelEvent(QWheelEvent *event) override
    {
        event->ignore();
        if (m_to && m_to->isVisible() && m_to->isEnabled()) QCoreApplication::sendEvent(m_to, event);
    }

private:
    QPointer<QQuickItem> m_to;
};
