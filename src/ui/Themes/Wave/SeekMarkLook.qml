import QtQuick

Skin {
    id: look
    required property var control
    Rectangle { anchors.fill: parent; color: "#2effd36a" }
    Rectangle {
        x: look.control.ending ? -width / 2 : parent.width - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(3)
        height: Ui.sp(18)
        color: "#ffd36a"
    }
}
