import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool light: control.page < 0
    ink: light ? (control.hovered ? "#b8321c" : "#14233b") : control.isSelected ? "#fff4dc" : control.hovered ? "#ffffff" : "#e9dcb9"
    // deep water of its own, so no foam of the tide runs behind a sign or its name
    Rectangle {
        width: parent.width + Math.min(look.control.opened, look.control.labelWidth + Ui.sp(28))
        height: parent.height
        visible: !look.control.isSelected || look.control.opened > 0
        radius: height / 2
        color: "#e610294a"
    }
    Rectangle {
        anchors.fill: parent
        visible: look.control.isSelected
        radius: width / 2
        color: look.light ? "#fbf4e2" : "#b8321c"
        border { width: look.light ? 2 : 0; color: "#14233b" }
        Rectangle {
            visible: !look.light
            anchors { fill: parent; margins: 2 }
            radius: width / 2
            color: "transparent"
            border { width: 1; color: "#99fff0d2" }
        }
    }
}
