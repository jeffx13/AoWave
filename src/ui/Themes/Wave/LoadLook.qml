import QtQuick

Skin {
    id: look
    required property var control
    readonly property bool head: control.head
    Rectangle { visible: !look.head && look.control.hovered; anchors { fill: parent; leftMargin: -Ui.sp(6); rightMargin: -Ui.sp(6) } color: look.pal.card }
    Rectangle {
        y: look.head ? 0 : parent.height - height
        width: parent.width
        height: look.head ? 1.5 : 1
        color: look.head ? look.pal.key : look.pal.line
    }
}
