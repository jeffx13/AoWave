import QtQuick
import App

Skin {
    id: look
    required property FieldBackground control
    MangaBox { anchors.fill: parent; key: look.pal.key; fill: look.pal.card }
    Rectangle {
        visible: look.control.focused
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 2; bottomMargin: 1 }
        height: Ui.sp(5)
        color: look.pal.chosen
    }
}
