import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    ink: control.now ? pal.link : pal.text
    opacity: control.early ? 0.7 : 1
    InkStroke {
        visible: look.control.hovered
        anchors { fill: parent; leftMargin: -Ui.sp(10); rightMargin: -Ui.sp(10); topMargin: Ui.sp(2); bottomMargin: Ui.sp(2) }
        name: "stroke-3"
        rim: Ui.sp(30)
        ink: Qt.alpha(look.pal.text, 0.09)
    }
    Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: look.pal.line }
}
