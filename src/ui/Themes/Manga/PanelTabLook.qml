import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: control.chosen ? "#1b1718" : control.hovered ? "#ffe200" : pal.text
    Rectangle { visible: look.control.chosen; anchors.fill: parent; color: "#ffe200" }
}
