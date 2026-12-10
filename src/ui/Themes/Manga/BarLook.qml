pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property ProgressLine control
    readonly property bool runs: control.stage === "running"
    readonly property bool blank: runs && control.share === 0
    readonly property real line: control.onPicture || height < Ui.sp(5) ? 0 : 2
    Rectangle { anchors { fill: parent; margins: -look.line } color: look.control.onPicture ? "#1b1718" : look.line > 0 ? look.pal.key : look.pal.line }
    Rectangle { visible: look.line > 0; anchors.fill: parent; color: look.pal.card }
    Item {
        width: Math.round(parent.width * (look.blank ? 1 : look.control.share))
        height: parent.height
        clip: look.runs
        opacity: look.blank ? 0.45 : 1
        Rectangle { anchors.fill: parent; color: look.control.stage === "failed" ? look.pal.primary : look.pal.accent }
        Row {
            id: stripes
            readonly property real lap: Ui.sp(16)
            visible: look.runs
            readonly property SlowClock clock: SlowClock { on: look.runs && look.visible && Theme.alive }
            x: lap * (clock.time / 0.7 % 1 - 2)
            spacing: lap / 2
            Repeater {
                model: look.runs ? Math.max(0, Math.ceil(look.width / stripes.lap) + 3) : 0
                Rectangle {
                    width: stripes.lap / 2
                    height: look.height
                    color: "#5cc4f1"
                    antialiasing: true
                    transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.58, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
                }
            }
        }
    }
}
