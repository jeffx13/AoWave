import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: label.implicitWidth
    implicitHeight: Ui.sp(32)
    Text {
        id: label
        anchors.fill: parent
        text: look.control.shown
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        color: look.pal.text
        font.pixelSize: Ui.tp(20)
    }
}
