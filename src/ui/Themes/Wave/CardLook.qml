import QtQuick
import App

Skin {
    id: look
    required property Card control
    Rectangle { anchors.fill: parent; color: look.pal.card; border { width: 1.5; color: look.pal.key } }
}
