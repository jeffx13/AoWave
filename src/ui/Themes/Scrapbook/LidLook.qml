import QtQuick
import App

Skin {
    id: look
    required property PageTop control
    property real down: control.scrolled > 6 ? 1 : 0
    Behavior on down { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    ScrapLid {
        visible: look.down > 0
        y: look.control.gone - Ui.sp(66) * (1 - look.down)
        width: parent.width
        height: Ui.sp(56)
    }
}
