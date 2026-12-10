import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real k: control.slim ? 0.5 : 1
    ink: "#1b1718"
    tilt: control.slim ? 0 : -3
    Rectangle { visible: !look.control.slim; x: Ui.sp(9); y: Ui.sp(10); width: parent.width; height: parent.height; antialiasing: true; color: "#801b1718" }
    Rectangle { anchors { fill: parent; margins: -(4 + Ui.sp(5 * look.k)) } antialiasing: true; color: "#1b1718" }
    Rectangle { anchors { fill: parent; margins: -(2 + Ui.sp(5 * look.k)) } antialiasing: true; color: "#e60012" }
    Rectangle { anchors { fill: parent; margins: -2 } antialiasing: true; color: "#1b1718" }
    Rectangle { anchors.fill: parent; antialiasing: true; color: look.control.hovered ? "#ffe3e3" : "#fffdf8" }
}
