import QtQuick
import App

Skin {
    required property SelectionBar control
    ink: "#ffffff"
    Rectangle { visible: !Theme.night; x: Ui.sp(6) - 3; y: Ui.sp(7) - 3; width: parent.width + 6; height: parent.height + 6; color: "#401b1718" }
    Rectangle { visible: Theme.night; anchors { fill: parent; margins: -3 } color: "#f7f1e6" }
    Rectangle { anchors { fill: parent; margins: Theme.night ? 0 : -3 } color: "#1b1718" }
}
