import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real down: Math.min(1, (control["stamp"] ?? 1) * 3)
    readonly property bool box: control["sign"] === "seen"
    opacity: down
    scale: 2.4 - 1.4 * down * down
    Rectangle { visible: look.box; anchors { fill: parent; margins: -1 } color: look.pal.key }
    AppIcon { visible: !look.box; anchors.centerIn: parent; name: "check"; filled: true; size: Math.round(Math.min(look.width, Ui.sp(26)) * 0.76); color: look.pal.text }
}
