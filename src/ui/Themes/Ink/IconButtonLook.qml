import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property IconButton control
    readonly property bool hot: control.hovered && control.enabled
    readonly property bool red: control.primary || control.size === "play"
    readonly property bool dark: control.onPicture || control.size === "overlay"
    readonly property bool framed: control.framed && !red && !dark
    readonly property bool chosen: control.active && !red && (control.framed || control.size === "bar")
    ink: red || dark ? "#ffffff" : chosen || (framed && hot) ? pal.chosenInk : control.destructive && hot ? pal.bad : control.active ? pal.link
         : control.size === "bar" || control.size === "top" || framed || hot || overlay ? pal.text : pal.sub
    InkStroke {
        visible: look.framed
        anchors.fill: parent
        name: "frame-" + (1 + Scenes.pick(look.control.iconName, 4))
        rim: Ui.sp(10)
        ink: look.pal.text
        opacity: 0.72
    }
    InkStroke {
        visible: look.red || look.dark
        anchors { fill: parent; leftMargin: -Ui.sp(5); rightMargin: -Ui.sp(5); topMargin: -Ui.sp(2); bottomMargin: -Ui.sp(2) }
        rim: Ui.sp(14)
        ink: look.red ? look.pal.primary : "#e6111317"
    }
    InkStroke {
        readonly property bool wide: look.framed || look.red || look.dark || look.chosen
        visible: run > 0
        anchors { fill: parent; leftMargin: -Ui.sp(wide ? 5 : 2); rightMargin: -Ui.sp(wide ? 5 : 2); topMargin: -Ui.sp(wide ? 2 : 0); bottomMargin: -Ui.sp(wide ? 2 : 0) }
        rim: Ui.sp(14)
        ink: look.red ? (Theme.night || look.overlay ? "#96291a" : "#8a1b12") : look.framed || look.chosen ? look.pal.chosen : look.dark ? "#4dffffff" : Qt.alpha(look.pal.text, 0.2)
        run: look.hot || look.chosen ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    }
}
