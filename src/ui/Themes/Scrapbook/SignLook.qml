import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property string sign: control.sign
    readonly property bool dark: overlay || Theme.night
    readonly property color sheet: ({ picked: look.pal.chosen, here: dark ? "#3f6b4e" : "#9fd3b0", running: dark ? "#2f5f8f" : "#9fc9ee",
                                      failed: look.pal.primary })[sign] ?? look.pal.card
    readonly property EpisodeTile tile: control as EpisodeTile
    Rectangle {
        visible: look.tile !== null
        x: parent.width - width - Ui.sp(9)
        y: Ui.sp(15) - (look.tile?.height ?? 0)
        width: Ui.sp(17)
        height: width
        radius: width / 2
        color: look.sign === "failed" ? "transparent" : look.sign === "here" ? Scenes.inks(look.dark).green : look.dark && look.sign !== "picked" ? "#f4ead9" : "#352c24"
        AppIcon {
            anchors.centerIn: parent
            name: look.icon
            size: Ui.sp(look.sign === "failed" ? 14 : 11)
            color: look.dark && look.sign !== "picked" && look.sign !== "here" && look.sign !== "failed" ? "#221c19" : "#ffffff"
        }
    }
    readonly property string icon: ({ picked: "check", here: "download-done", running: "download", waiting: "clock", paused: "pause", failed: "circle-alert" })[sign] ?? "check"
    ScrapCut {
        visible: look.tile === null
        anchors { fill: parent; margins: 1 }
        dark: look.dark
        cut: Scenes.cuts[1]
        color: look.sheet
        rest: [0, 1, 1, 3]
        line: Scenes.inks(look.dark).edge
        edge: 1
        AppIcon {
            anchors.centerIn: parent
            name: look.icon
            size: Math.round(parent.width * 0.66)
            color: look.sign === "failed" ? "#ffffff" : look.sign === "picked" ? Scenes.tabInk
                 : look.sign === "here" ? (look.dark ? "#f1f7ec" : "#1f3527") : look.sign === "running" ? (look.dark ? "#ffffff" : "#1d3550") : look.pal.text
        }
    }
}
