import QtQuick

Skin {
    id: look
    required property var control
    ink: control.chosen ? pal.primaryInk : control.hovered ? "#ffffff" : pal.text
    Rectangle {
        anchors.fill: parent
        radius: Math.min(Ui.sp(22), width / 2)
        color: look.control.chosen ? look.pal.primary : look.control.hovered ? Theme.overlayFill : "transparent"
        Rectangle { visible: look.control.chosen; anchors { fill: parent; margins: 2 } radius: parent.radius - 2; color: "transparent"; border { width: 1; color: "#80fff0d2" } }
    }
}
