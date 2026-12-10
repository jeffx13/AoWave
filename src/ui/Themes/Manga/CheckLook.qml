import QtQuick
import App

Skin {
    id: look
    required property AppCheckBox control
    MangaBox {
        anchors { fill: parent; margins: 1 }
        key: look.pal.key
        snug: look.control.hovered
        fill: look.control.marked ? look.pal.chosen : look.control.hovered ? Qt.tint(look.pal.card, Qt.alpha(look.pal.chosen, 0.45)) : look.pal.card
        AppIcon {
            anchors.centerIn: parent
            visible: look.control.marked
            name: look.control.checkState === Qt.PartiallyChecked ? "minus" : "check"
            size: Math.round(parent.height * 0.9)
            color: "#1b1718"
        }
    }
}
