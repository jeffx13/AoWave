import QtQuick
import App

Skin {
    id: look
    required property var control
    Rectangle {
        anchors { fill: parent; topMargin: -Ui.sp(2); bottomMargin: -Ui.sp(2) }
        radius: height / 2
        color: "#a8000000"
        border { width: 1; color: "#2effffff" }
        Rectangle { x: 1; y: Ui.sp(3); width: (parent.width - 2) * look.control.buffered; height: parent.height - 2 * y; radius: height / 2; color: "#66ffffff" }
        Rectangle { x: 1; y: Ui.sp(2); width: (parent.width - 2) * look.control.share; height: parent.height - 2 * y; radius: height / 2; color: "#ea4b30" }
    }
}
