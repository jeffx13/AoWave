import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EpisodeTile control
    readonly property bool dark: Theme.night
    readonly property int seed: Scenes.pick(control.tag + control.title, 3)
    readonly property real lap: Ui.sp(5)
    inset: Ui.sp(6)
    foot: -Ui.sp(6)
    brim: Ui.sp(9)
    // room beside and after the name for the stamp
    tail: control.seen ? Ui.sp(32) : 0
    tilt: [-0.4, 0.35, 0][seed]
    rise: 5
    sink: control.stamp < 1 ? Ui.sp(2) * Math.max(0, 1 - Math.abs((control.stamp - 0.8) / 0.18)) : 0
    grow: 0.02
    property real lift: control.hovered ? 1 : 0
    Behavior on lift { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    ScrapCut {
        x: look.dark ? Ui.sp(2) : 0
        y: x
        width: parent.width - 2 * x
        height: look.dark ? parent.height + Ui.sp(2) : look.control.height + look.lap
        color: Scenes.inks(look.dark).print
        line: look.pal.primary
        edge: look.control.now && !look.dark ? Ui.sp(3) : 0
        rest: [1, 2, 4, 8]
        raised: [2, 3, 12, 16]
        lift: look.lift
    }
    Rectangle {
        visible: look.dark && look.control.now
        anchors { fill: parent; margins: -Ui.sp(9); bottomMargin: parent.height - look.control.height - Ui.sp(9) }
        color: "transparent"
        antialiasing: true
        border { width: Ui.sp(3); color: look.pal.primary }
    }
    Rectangle {
        anchors { fill: parent; margins: look.inset; bottomMargin: 0 }
        color: look.dark ? "#3a322b" : "#ece2cd"
    }
}
