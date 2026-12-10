import QtQuick
import App

Skin {
    id: look
    required property ChipBack control
    readonly property bool under: !control.picked && (control.held || control.hovered)
    ink: control.picked ? pal.chosenInk : control.tint.a > 0 && Theme.contrast(control.tint, pal.card) > 4.5 ? control.tint : pal.text
    Rectangle {
        anchors.fill: parent
        color: look.control.picked ? look.pal.chosen : look.pal.card
        border { width: look.control.interactive ? 1.5 : 1; color: look.control.interactive ? look.pal.key : look.pal.line }
        Rectangle {
            visible: look.under
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1.5 }
            height: Ui.sp(3)
            color: "#3f7fb5"
        }
    }
}
