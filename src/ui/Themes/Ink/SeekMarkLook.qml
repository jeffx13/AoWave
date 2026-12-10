import QtQuick
import App

Skin {
    id: look
    required property var control
    Rectangle {
        x: look.control.ending ? -width / 2 : parent.width - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(2, Ui.sp(2))
        height: Ui.sp(16)
        color: "#ffffff"
    }
}
