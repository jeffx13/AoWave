import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real ring: Math.max(1, width / 17)
    readonly property real down: Math.min(1, (control.stamp ?? 1) / 0.45)
    readonly property real rest: Math.max(0, ((control.stamp ?? 1) - 0.45) / 0.55)
    opacity: Math.min(1, down * 1.4)
    rotation: -24 + 18 * down
    scale: down < 1 ? 2.6 - 1.68 * down * down : 0.92 + 0.08 * rest
    Rectangle { anchors.fill: parent; radius: width / 2; color: "#b8321c" }
    Rectangle {
        anchors { fill: parent; margins: look.ring }
        radius: width / 2
        color: "transparent"
        border { width: Math.max(1, look.ring * 0.6); color: "#fff4dc" }
    }
    Text {
        anchors.centerIn: parent
        text: "済"
        color: "#fff4dc"
        font { family: "Yu Mincho"; bold: true; pixelSize: Math.max(8, look.width * 0.5) }
    }
}
