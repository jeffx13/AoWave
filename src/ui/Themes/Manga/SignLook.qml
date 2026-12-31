import QtQuick
import App

// only for the legend, as a box draws its own marks
Skin {
    id: look
    required property var control
    readonly property string sign: control.sign
    visible: control["form"] !== "box"
    Rectangle { anchors { fill: parent; margins: -1 } color: look.pal.key }
    Rectangle {
        anchors { fill: parent; margins: 1 }
        color: look.sign === "failed" ? "#e60012" : look.sign === "picked" ? "#ffe200" : look.sign === "running" ? "#00a0e9" : look.pal.card
        AppIcon {
            anchors.centerIn: parent
            name: ({ picked: "check", here: "download-done", running: "download", waiting: "clock", paused: "pause", failed: "circle-alert" })[look.sign] ?? "check"
            size: Math.round(parent.width * 0.72)
            color: look.sign === "failed" ? "#ffffff" : look.sign === "picked" || look.sign === "running" ? "#1b1718" : look.pal.text
        }
    }
}
