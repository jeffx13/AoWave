import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool low: control.low
    implicitWidth: title.implicitWidth
    implicitHeight: title.implicitHeight
    Text { id: title; y: Ui.sp(3); text: look.control.text; color: look.pal.text; font.pixelSize: Ui.tp(look.low ? 40 : 46); lineHeight: 0.9 }
}
