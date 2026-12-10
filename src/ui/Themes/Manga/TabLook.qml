import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real slant: control.stacked ? 0 : Ui.sp(11)
    ink: control.raised ? control.chosen ? pal.text : "#1b1718" : control.chosen ? "#1b1718" : pal.text
    foot: Ui.sp(control.stacked ? 0 : control.raised ? 8 : 4)
    // its words keep as far from the slanted edge as from the straight one
    inset: slant / 3
    MangaCut {
        visible: look.control.chosen
        anchors.fill: parent
        b: Qt.point(width - look.slant, 0)
        fill: look.pal.key
        MangaCut {
            anchors { fill: parent; leftMargin: Ui.sp(3); topMargin: Ui.sp(3); rightMargin: Ui.sp(3) }
            b: Qt.point(width - look.slant, 0)
            fill: look.control.raised ? Theme.pal.paper : "#ffe200"
        }
    }
    Rectangle { visible: look.control.hovered && !look.control.chosen; anchors.fill: parent; color: look.control.raised ? "#1b1718" : look.pal.chosen; opacity: look.control.raised ? 0.12 : 0.55 }
}
