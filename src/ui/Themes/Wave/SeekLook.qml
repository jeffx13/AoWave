pragma ComponentBehavior: Bound
import QtQuick

Skin {
    id: look
    required property var control
    readonly property real step: Ui.sp(20)
    Rectangle { anchors.fill: parent; color: "#47fff8e6" }
    Rectangle { width: parent.width * look.control.buffered; height: parent.height; color: "#5cfff8e6" }
    Rectangle {
        width: parent.width * look.control.share
        height: parent.height
        color: "#3f87ad"
        clip: true
        Row {
            x: -look.step
            spacing: look.step - Ui.sp(4)
            Repeater {
                model: Math.max(0, Math.ceil(look.width / look.step) + 2)
                Rectangle {
                    width: Ui.sp(4)
                    height: look.height
                    color: "#76b3c7"
                    transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.27, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
                }
            }
        }
    }
}
