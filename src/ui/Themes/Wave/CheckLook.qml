import QtQuick
import App

Skin {
    id: look
    required property AppCheckBox control
    Rectangle {
        anchors.fill: parent
        color: look.control.marked ? look.pal.primary : look.pal.card
        border { width: 1.5; color: look.control.hovered ? look.pal.accent : look.pal.key }
        Behavior on color { ColorAnimation { duration: Theme.dur(140) } }
        AppIcon {
            anchors.centerIn: parent
            visible: look.control.marked
            name: look.control.checkState === Qt.PartiallyChecked ? "minus" : "check"
            size: Math.round(parent.height * 0.75)
            color: look.pal.primaryInk
        }
    }
}
