#include "ui/place.h"

QQuickItem *Belonging::owner() const {
    if (m_owner) return m_owner;
    for (QObject *at = parent(); at; at = at->parent())
        if (auto *item = qobject_cast<QQuickItem *>(at)) return item;
    return nullptr;
}

void Belonging::setOwner(QQuickItem *owner) {
    if (m_owner == owner) return;
    m_owner = owner;
    emit ownerChanged();
}

Place::Place(QObject *parent) : QQuickAttachedPropertyPropagator(parent) { initialize(); }

void Place::setOver(bool over) {
    if (m_over == over) return;
    m_over = over;
    emit ownChanged();
    settle();
}

void Place::setSlip(bool slip) {
    if (m_slip == slip) return;
    m_slip = slip;
    emit ownChanged();
    settle();
}

Qt::CursorShape Place::pointer() const {
    const auto *item = qobject_cast<QQuickItem *>(parent());
    return item ? item->cursor().shape() : Qt::ArrowCursor;
}

void Place::setPointer(Qt::CursorShape shape) {
    auto *item = qobject_cast<QQuickItem *>(parent());
    if (!item) return;
    item->setCursor(shape);
    emit pointerChanged();
}

void Place::attachedParentChange(QQuickAttachedPropertyPropagator *, QQuickAttachedPropertyPropagator *) { settle(); }

void Place::settle() {
    const auto *under = qobject_cast<Place *>(attachedParent());
    const int side = m_over ? 1 : m_slip ? 2 : under ? under->m_side : 0;
    if (m_side == side) return;
    m_side = side;
    emit sideChanged();
    const auto above = attachedChildren();
    for (auto *child : above) static_cast<Place *>(child)->settle();
}
