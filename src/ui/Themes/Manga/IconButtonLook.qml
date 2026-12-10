import QtQuick
import App

Skin {
    id: look
    required property IconButton control
    readonly property bool hot: control.hovered && control.enabled
    readonly property bool lit: hot || control.active
    // a button in the title bar lies over the page's own top
    readonly property bool inBar: control.size === "top"
    readonly property bool onArt: Ui.page === MainWindow.Details || Ui.page === MainWindow.Player
    readonly property bool onYellow: Ui.page === MainWindow.Browse || Ui.page === MainWindow.Library
    readonly property bool onColour: Ui.page === MainWindow.History
                                     || Ui.page === MainWindow.Downloads && (control.iconName !== "bell" || Window.width < Ui.sp(1042))
                                     || Ui.page === MainWindow.Settings && control.iconName === "bell"
    readonly property bool bare: control.size === "" && control.iconName === "pin"
    readonly property bool solid_: control.primary || control.size === "play"
    ink: bare ? (lit ? pal.chosen : pal.deepInk)
         : inBar ? (onYellow ? (hot ? "#ffe200" : "#1b1718") : onArt ? (hot ? "#1b1718" : "#fffdf8") : hot ? "#1b1718" : onColour ? "#fffdf8" : pal.text)
         : solid_ || hot && control.destructive ? "#ffffff" : lit || control.onPicture && !control.framed ? "#1b1718" : pal.text
    transform: Translate { y: look.control.down ? 1 : 0 }

    MangaBox {
        anchors.fill: parent
        visible: look.control.framed || look.solid_ || look.control.size === "overlay"
        snug: look.hot
        key: look.pal.key
        fill: look.solid_ ? (look.hot ? "#c8000f" : look.pal.primary) : look.hot && look.control.destructive ? look.pal.primary
              : look.lit ? look.pal.chosen : look.pal.card
    }
    Rectangle { anchors.fill: parent; visible: look.control.onPicture && !look.control.framed && !look.lit; color: "#fffdf8"; opacity: 0.9 }
    Rectangle {
        anchors { fill: parent; topMargin: look.inBar ? 1 : 0; bottomMargin: anchors.topMargin }
        visible: !look.bare && !look.control.framed && !look.solid_ && look.control.size !== "overlay" && (look.lit || look.inBar && look.onArt)
        color: look.inBar ? (look.onYellow ? "#1b1718" : look.hot ? "#ffe200" : "#1b1718")
               : look.hot && look.control.destructive ? look.pal.primary : look.pal.chosen
    }
}
