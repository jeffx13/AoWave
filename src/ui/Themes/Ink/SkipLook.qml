import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: control.hovered ? pal.primaryInk : pal.chosenInk
    InkStroke {
        anchors { fill: parent; leftMargin: -Ui.sp(5); rightMargin: -Ui.sp(5); topMargin: -Ui.sp(1); bottomMargin: -Ui.sp(1) }
        name: "stroke-3"
        rim: Ui.sp(22)
        ink: look.control.hovered ? look.pal.primary : look.pal.chosen
    }
}
