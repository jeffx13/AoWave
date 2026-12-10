import QtQuick
import App

Skin {
    id: look
    required property ListRow control
    ink: control.current ? "#fff4dc" : pal.text
    Rectangle {
        anchors.fill: parent
        color: look.control.current ? look.pal.primary : look.control.selected ? Qt.alpha(look.pal.accent, 0.22)
             : look.control.hovered ? (look.overlay ? Theme.overlayFill : look.pal.card) : "transparent"
    }
    Rectangle {
        visible: look.control.lined && !look.control.current
        y: parent.height - 1
        width: parent.width
        height: 1
        color: look.pal.line
    }
}
