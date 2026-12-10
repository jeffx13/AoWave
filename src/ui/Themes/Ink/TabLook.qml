import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: control.chosen || control.hovered ? pal.text : pal.sub
    InkStroke {
        visible: run > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(4); rightMargin: Ui.sp(2); bottomMargin: -Ui.sp(5) }
        height: Ui.sp(13)
        name: "stroke-2"
        ink: look.pal.primary
        run: look.control.chosen ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    }
}
