import QtQuick

Skin {
    id: look
    required property Item control
    Rectangle { anchors.fill: parent; color: look.pal.card; border { width: 1.5; color: look.pal.key } }
}
