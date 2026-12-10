import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: control.chosen ? "#1f170f" : control.hovered ? "#ffffff" : pal.text
    ScrapCut {
        visible: look.control.chosen || look.control.hovered
        anchors { fill: parent; margins: Ui.sp(1) }
        dark: true
        cut: [0.02, 0.03, 0.98, 0, 1, 0.97, 0, 1]
        color: look.control.chosen ? "#ffd23d" : "#24fff1da"
        casts: look.control.chosen
        rest: [1, 2, 1, 3]
    }
}
