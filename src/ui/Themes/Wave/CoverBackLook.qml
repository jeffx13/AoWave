import QtQuick
import App

Skin {
    id: look
    required property ShowItem control
    readonly property real up: control.hovered && !control.selecting ? 1 : 0
    Rectangle {
        x: Ui.sp(2 + 2 * look.up)
        y: Ui.sp(3 + 4 * look.up)
        width: parent.width
        height: look.control.framed
        color: "#3314233b"
        Behavior on y { NumberAnimation { duration: Theme.dur(200) } }
    }
    Rectangle {
        visible: look.control.selected
        x: -Ui.sp(4)
        y: x
        width: parent.width - 2 * x
        height: look.control.framed - 2 * x
        color: "#b8321c"
    }
    Rectangle {
        width: parent.width
        height: look.control.framed
        color: Theme.night ? "#efe2c2" : "#fbf4e2"
        border { width: 1.5; color: Theme.night ? "#000000" : "#14233b" }
    }
}
