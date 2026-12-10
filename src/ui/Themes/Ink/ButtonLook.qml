import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property AppButton control
    readonly property bool hot: control.hovered && control.enabled
    readonly property bool full: hot || control.on
    readonly property bool bare: control.flat || control.parent?.parent?.parent instanceof SelectionBar
    // a disabled one is only framed, since white on a faded red cannot be read
    readonly property bool red: control.primary && !bare && control.enabled
    readonly property bool grave: control.destructive || control.primary && bare
    ink: red || full && grave ? pal.primaryInk : full && !bare ? pal.chosenInk : bare && grave ? pal.link : pal.text
    InkStroke {
        visible: !look.red && !look.bare
        anchors.fill: parent
        name: "frame-" + (1 + Scenes.pick(look.control.text + look.control.iconName, 4))
        rim: Ui.sp(10)
        ink: look.pal.text
        opacity: 0.72
    }
    InkStroke {
        visible: look.red
        anchors { fill: parent; leftMargin: -Ui.sp(9); rightMargin: -Ui.sp(9); topMargin: -Ui.sp(3); bottomMargin: -Ui.sp(3) }
        name: "stroke-3"
        rim: Ui.sp(24)
        ink: look.pal.primary
    }
    InkStroke {
        readonly property bool red: look.red
        visible: run > 0
        anchors { fill: parent; leftMargin: -Ui.sp(red ? 9 : 8); rightMargin: -Ui.sp(red ? 9 : 8); topMargin: -Ui.sp(red ? 3 : 1); bottomMargin: -Ui.sp(red ? 3 : 1) }
        name: red ? "stroke-3" : "full"
        rim: Ui.sp(red ? 24 : 20)
        ink: red ? (Theme.night || look.overlay ? "#96291a" : "#8a1b12") : look.grave ? look.pal.primary : look.bare ? Qt.alpha(look.pal.text, 0.2) : look.pal.chosen
        run: look.full ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    }
}
