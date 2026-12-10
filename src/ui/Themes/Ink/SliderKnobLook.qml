import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool hot: control.parent.hovered === true || control.parent.pressed === true
    Tinted {
        anchors.centerIn: parent
        width: Ui.sp(17)
        height: width
        scale: look.hot ? 1.25 : 1
        source: "qrc:/App/resources/themes/ink/dot-2.webp"
        ink: look.overlay ? "#d8432f" : look.pal.primary
        Behavior on scale { NumberAnimation { duration: Theme.dur(120) } }
    }
}
