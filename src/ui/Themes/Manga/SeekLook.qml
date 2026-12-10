import QtQuick
import App

Skin {
    id: look
    required property var control
    Rectangle { anchors { fill: parent; margins: -2 } color: "#f7f1e6" }
    Rectangle { anchors.fill: parent; color: "#5d5557" }
    Rectangle { width: parent.width * look.control.buffered; height: parent.height; color: "#a79d9d" }
    Rectangle { width: parent.width * look.control.share; height: parent.height; color: "#00a0e9" }
}
