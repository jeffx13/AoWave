import QtQuick
import App

Skin {
    id: look
    required property FieldBackground control
    Rectangle {
        anchors.fill: parent
        color: look.pal.card
        border { width: 1.5; color: look.pal.key }
    }
    Rectangle {
        anchors { fill: parent; margins: -2 }
        visible: look.control.focused
        color: "transparent"
        border { width: 2; color: look.pal.accent }
    }
}
