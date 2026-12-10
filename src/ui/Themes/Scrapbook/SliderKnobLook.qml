import QtQuick
import App

Skin {
    id: look
    required property var control
    // plain is the volume's knob, which is smaller
    readonly property bool plain: control.plain === true
    ScrapPic {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Ui.sp(1)
        width: Ui.sp(look.plain ? 26 : 30)
        height: width
        name: "tack"
        dim: "tack"
        dark: look.overlay || Theme.night
        scale: look.control.hovered ? 1.12 : 1
        Behavior on scale { NumberAnimation { duration: Theme.dur(120) } }
    }
}
