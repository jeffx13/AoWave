import QtQuick
import App

Skin {
    id: look
    required property Item control
    Rectangle { anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Ui.sp(14); rightMargin: Ui.sp(14) } height: 2; color: look.pal.key }
}
