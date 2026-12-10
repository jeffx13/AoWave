import QtQuick
import App

Skin {
    id: look
    required property AppButton control
    readonly property bool hot: control.hovered && control.enabled
    readonly property bool plain: control.primary && control.iconName === "" && side !== 2
    // a disabled button fades as a whole, which ink on card survives and red does not
    readonly property bool off: !control.enabled
    ink: off ? pal.text : plain ? (hot ? "#1b1718" : pal.card) : control.primary || hot && control.destructive ? "#ffffff"
         : control.on || hot ? "#1b1718" : pal.text
    transform: Translate { y: look.control.down ? 1 : 0 }
    MangaBox {
        anchors.fill: parent
        visible: !look.control.flat
        snug: look.hot
        key: look.pal.key
        fill: look.off ? look.pal.card : look.plain ? (look.hot ? look.pal.chosen : look.pal.key) : look.control.primary ? (look.hot ? "#c8000f" : look.pal.primary)
              : look.hot && look.control.destructive ? look.pal.primary
              : look.control.on || look.hot ? look.pal.chosen : look.pal.card
    }
    Rectangle {
        anchors.fill: parent
        visible: look.control.flat && look.hot
        color: look.control.destructive ? look.pal.primary : look.pal.chosen
    }
}
