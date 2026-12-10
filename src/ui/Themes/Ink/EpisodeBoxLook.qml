pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EpisodeTile control
    readonly property string sign: control.sign
    readonly property int kind: Scenes.pick(control.tag, 6)
    readonly property bool here: sign === "here"
    readonly property bool picked: sign === "picked"
    readonly property bool running: sign === "running" || sign === "paused"
    readonly property real level: running ? control.load.progress : 0
    ink: here || level > 0.5 ? pal.chosenInk : control.now || picked ? pal.link : control.seen && !control.hovered || sign === "waiting" || sign === "failed" ? pal.sub : pal.text
    opacity: control.early ? 0.5 : 1
    InkStroke {
        visible: look.control.hovered && !look.here
        anchors { fill: parent; margins: Ui.sp(2) }
        rim: Ui.sp(14)
        ink: Qt.alpha(look.pal.text, 0.12)
    }
    Loader {
        anchors { fill: parent; margins: Ui.sp(3) }
        active: look.running
        sourceComponent: InkWell { level: look.level; ink: look.pal.chosen; moves: look.sign === "running" }
    }
    InkStroke {
        visible: !look.here && !look.picked && !look.control.aside
        anchors.fill: parent
        name: look.kind % 3 === 2 ? "frame-3" : "frame-1"
        rim: Ui.sp(12)
        ink: look.control.now || look.sign === "failed" ? look.pal.primary : look.pal.text
        opacity: look.control.now ? 1 : 0.85
    }
    Tinted { visible: look.here; anchors { fill: parent; leftMargin: -1; rightMargin: -1 } source: "qrc:/App/resources/themes/ink/full-box.webp"; ink: look.pal.chosen }
    Tinted {
        visible: look.picked
        anchors.centerIn: parent
        width: Math.min(parent.width - Ui.sp(6), parent.height - Ui.sp(2))
        height: width
        rotation: look.kind % 2 ? -12 : 140
        source: "qrc:/App/resources/themes/ink/ring.webp"
        ink: look.pal.primary
    }
    Tinted {
        // a download's sign has the corner before the seen mark
        visible: look.control.seen && !look.here && !look.picked && !look.running && look.sign !== "waiting" && look.sign !== "failed"
        anchors { right: parent.right; top: parent.top; margins: Ui.sp(4) }
        readonly property var set: Scenes.stamped(look.control.stamp * 2)
        scale: set[0]
        opacity: set[1]
        width: Ui.sp(14)
        height: width
        source: "qrc:/App/resources/themes/ink/tick.svg"
        ink: look.pal.primary
    }
    Tinted {
        visible: look.sign === "failed"
        anchors { right: parent.right; top: parent.top; margins: Ui.sp(4) }
        width: Ui.sp(14)
        height: width
        source: "qrc:/App/resources/themes/ink/cross.svg"
        ink: look.pal.primary
    }
    AppIcon { visible: look.sign === "waiting" || look.sign === "paused"; anchors { right: parent.right; top: parent.top; margins: Ui.sp(4) } name: look.sign === "paused" ? "pause" : "clock"; size: Ui.sp(14); color: look.level > 0.8 ? look.pal.chosenInk : look.pal.text }
}
