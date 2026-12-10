pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EpisodeTile control
    readonly property bool dark: Theme.night
    readonly property string sign: control.sign
    readonly property bool lit: sign === "picked"
    readonly property bool pick: control.picking
    draws: pick
    ink: lit ? Scenes.tabInk : sign === "here" ? (dark ? "#f1f7ec" : "#1f3527") : sign === "failed" ? "#ffffff"
         : control.seen ? (dark ? "#bcb09d" : "#6d6455") : pal.text
    opacity: control.early ? 0.5 : 1
    ScrapCut {
        anchors { fill: parent; topMargin: look.control.hovered ? -2 : 0; bottomMargin: look.control.hovered ? 2 : 0 }
        color: look.lit ? look.pal.chosen : look.sign === "here" ? (look.dark ? "#3f6b4e" : "#9fd3b0") : look.sign === "failed" ? look.pal.primary
             : look.control.seen ? (look.dark ? "#4a453f" : "#d9d3c6") : look.pal.card
        line: look.control.now ? look.pal.primary : look.sign === "waiting" || look.control.aside ? "transparent" : look.pal.line
        edge: look.control.now ? Ui.sp(3) : 1
        rest: [0, 1, 1, 2]
        raised: [1, 2, 4, 8]
        lift: look.control.hovered ? 1 : 0
        Rectangle {
            visible: look.sign === "running"
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
            height: (parent.height - 2) * (look.control.load?.progress ?? 0)
            color: look.dark ? "#2f5f8f" : "#9fc9ee"
        }
    }
    Loader {
        anchors.fill: parent
        active: look.sign === "waiting"
        sourceComponent: Dashes { pencil: Qt.alpha(look.pal.text, 0.6) }
    }
    Loader {
        x: look.pick ? (parent.width - width) / 2 : parent.width - width - Ui.sp(3)
        y: look.pick ? parent.height - height - Ui.sp(3) : Ui.sp(3)
        width: Ui.sp(look.pick ? 15 : 18)
        height: width
        active: look.control.seen
        sourceComponent: Skinned { part: "Seen"; control: look.control }
    }
}
