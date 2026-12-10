import QtQuick

Skin {
    id: look
    required property var control
    implicitWidth: words.implicitWidth + Ui.sp(16)
    implicitHeight: words.implicitHeight + Ui.sp(3)
    Rectangle {
        anchors.fill: parent
        color: "#fbf4e2"
        border { width: 1; color: "#14233b" }
        Text { id: words; anchors.centerIn: parent; text: look.control.shown; color: "#14233b"; font.pixelSize: Ui.tp(Theme.captionSize) }
    }
}
