import QtQuick
import App

Skin {
    id: look
    required property ChipBack control
    readonly property bool lit: control.picked || control.held || control.hovered
    ink: lit ? "#1b1718" : control.tint.a > 0 && Theme.contrast(control.tint, pal.card) > 4.5 ? control.tint : pal.text
    MangaBox {
        anchors.fill: parent
        snug: look.control.hovered || look.control.held
        key: look.pal.key
        fill: look.lit ? look.pal.chosen : look.pal.card
    }
}
