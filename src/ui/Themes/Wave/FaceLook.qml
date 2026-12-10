import QtQuick
import App

Skin {
    id: look
    required property Item control
    room: inside
    Rectangle { anchors.fill: parent; color: look.pal.tint; border { width: 1.5; color: look.pal.key } }
    Item { id: inside; anchors { fill: parent; margins: 1.5 } }
}
