import QtQuick
import App

Skin {
    id: look
    required property ListRow control
    ink: control.current ? "#ffffff" : pal.text
    readonly property real over: overlay ? 0 : -Ui.sp(10)
    InkStroke {
        visible: look.control.current || look.control.selected || look.control.hovered
        anchors { fill: parent; leftMargin: look.over; rightMargin: look.over; topMargin: Ui.sp(1); bottomMargin: Ui.sp(1) }
        name: "stroke-3"
        rim: Ui.sp(look.control.current ? 26 : 30)
        ink: look.control.current ? "#b8362a" : Qt.alpha(look.pal.text, look.control.selected ? 0.17 : 0.09)
    }
    Rectangle {
        visible: look.control.lined && !look.control.last && !look.control.current
        y: parent.height - 1
        width: parent.width
        height: 1
        color: look.pal.line
    }
}
