import QtQuick
import App

Skin {
    id: look
    required property var control
    draws: true
    Rectangle { anchors { fill: parent; margins: -2 } color: "#f7f1e6" }
    MangaPane {
        anchors.fill: parent
        source: look.control.still
        decodeWidth: Math.ceil(Ui.sp(260) * 1.5)
        light: 1
        blank: gone
    }
    Rectangle {
        visible: look.control.played > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Ui.sp(4) + 1
        color: "#1b1718"
        Rectangle { y: 1; width: parent.width * look.control.played; height: parent.height - 1; color: "#00a0e9" }
    }
}
