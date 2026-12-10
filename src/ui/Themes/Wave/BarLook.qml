pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property ProgressLine control
    readonly property bool runs: control.stage === "running"
    readonly property bool blank: runs && control.share === 0
    Rectangle { anchors.fill: parent; color: look.control.onPicture ? "#52fff4dc" : look.pal.line }
    Rectangle {
        width: parent.width * (look.blank ? 1 : look.control.share)
        opacity: look.blank ? 0.4 : 1
        height: parent.height
        color: look.control.onPicture ? "#ffcf6b" : look.control.stage === "done" ? "#4d8a6c"
             : look.control.stage === "failed" ? "#b8321c" : look.pal.accent
        clip: look.runs
        Loader {
            active: look.runs
            sourceComponent: Row {
                readonly property SlowClock clock: SlowClock { on: look.visible && Theme.alive }
                x: Ui.sp(73) * (clock.time / 1.4 % 1 - 1)
                spacing: Ui.sp(73) - Ui.sp(5)
                Repeater {
                    model: Math.max(0, Math.ceil(look.width / Ui.sp(73)) + 2)
                    Rectangle { width: Ui.sp(5); height: look.height; color: "#8fb9c4"; transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.27, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) } }
                }
            }
        }
    }
}
