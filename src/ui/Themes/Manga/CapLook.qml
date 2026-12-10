import QtQuick
import App

Skin {
    id: look
    required property ChipBack control
    ink: control.hovered || control.held ? "#1b1718" : pal.text
    Rectangle { visible: !look.control.interactive; anchors.fill: parent; color: "transparent"; border { width: 2; color: look.pal.key } }
    MangaBox { visible: look.control.interactive; anchors.fill: parent; key: look.pal.key; snug: look.control.hovered; fill: look.control.hovered || look.control.held ? look.pal.chosen : look.pal.card }
}
