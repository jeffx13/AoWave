import QtQuick

Skin {
    id: look
    required property var control
    ink: control.hovered ? pal.primaryInk : "#fff4dc"
    Rectangle {
        anchors.fill: parent
        color: look.control.hovered ? look.pal.primary : "#db0e1c31"
        border { width: 1.5; color: "#d9cba6" }
        Rectangle { anchors { fill: parent; margins: 4 } color: "transparent"; border { width: 1; color: "#4df3e7cb" } }
        Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
    }
}
