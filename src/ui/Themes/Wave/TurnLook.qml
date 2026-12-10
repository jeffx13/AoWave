pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property PageTurn control
    readonly property real edge: Scenes.passed(width, control.k)
    ready: sea.ready
    room: old
    Item {
        id: pane
        x: look.control.back ? 0 : look.edge
        width: parent.width - look.edge
        height: parent.height
        clip: true
        Item { id: old; x: -pane.x; width: look.width; height: look.height }
    }
    Stage {
        id: sea
        anchors.fill: parent
        folder: "wave"
        transform: Scale { origin.x: sea.width / 2; xScale: look.control.back ? -1 : 1 }
        onPaint: t => Scenes.turn(sea, look.control.k, t)
        Connections {
            target: look.control
            function onKChanged() { sea.repaint() }
        }
    }
}
