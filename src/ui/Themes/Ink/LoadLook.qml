import QtQuick
import App

Skin {
    id: look
    required property var control
    InkStroke {
        visible: !look.control.head && look.control.hovered
        anchors { fill: parent; leftMargin: -Ui.sp(10); rightMargin: -Ui.sp(10); topMargin: Ui.sp(2); bottomMargin: Ui.sp(2) }
        name: "stroke-3"
        rim: Ui.sp(30)
        ink: Qt.alpha(look.pal.text, 0.09)
    }
}
