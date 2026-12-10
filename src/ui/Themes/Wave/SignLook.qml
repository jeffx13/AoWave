import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property string sign: control.sign
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: look.sign === "failed" ? "#c8252c" : Theme.night ? "#f3e7cb" : "#14233b"
        AppIcon {
            anchors.centerIn: parent
            name: ({ picked: "check", here: "download-done", running: "download", waiting: "clock", paused: "pause", failed: "circle-alert" })[look.sign] ?? "check"
            size: Math.round(parent.width * 0.6)
            color: look.sign === "failed" || !Theme.night ? "#fff4dc" : "#14233b"
        }
    }
}
