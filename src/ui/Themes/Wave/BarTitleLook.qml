import QtQuick

Skin {
    id: look
    required property var control
    implicitWidth: label.implicitWidth + Ui.sp(24)
    implicitHeight: Ui.sp(28)
    Rectangle {
        anchors.fill: parent
        radius: 3
        color: "#fbf4e2"
        border { width: 1; color: "#14233b" }
        Text {
            id: label
            anchors { fill: parent; leftMargin: Ui.sp(12); rightMargin: Ui.sp(12) }
            text: look.control.shown
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            color: "#14233b"
            font.pixelSize: Ui.tp(18)
        }
    }
}
