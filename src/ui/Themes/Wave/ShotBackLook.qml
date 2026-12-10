import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    inset: 2
    Rectangle {
        visible: look.control.now
        anchors { fill: parent; margins: -Ui.sp(3) }
        color: "#b8321c"
    }
    Rectangle { anchors.fill: parent; color: look.pal.accent; border { width: 1.5; color: Theme.night ? "#000000" : "#14233b" } }
}
