import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    ink: pal.link
    opacity: control.early ? 0.7 : 1
    Rectangle { anchors.fill: parent; visible: look.control.hovered; color: look.pal.card }
    Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: look.pal.line }
}
