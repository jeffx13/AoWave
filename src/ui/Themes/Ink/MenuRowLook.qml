import QtQuick
import App

Skin {
    id: look
    required property MenuRow control
    ink: control.hot ? (control.danger ? pal.primaryInk : pal.chosenInk) : control.danger ? pal.bad : pal.text
    InkStroke {
        visible: run > 0
        anchors { fill: parent; leftMargin: -Ui.sp(2); rightMargin: -Ui.sp(2); topMargin: 1; bottomMargin: 1 }
        rim: Ui.sp(18)
        ink: look.control.danger ? look.pal.primary : look.pal.chosen
        run: look.control.hot ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(140); easing.type: Easing.OutCubic } }
    }
}
