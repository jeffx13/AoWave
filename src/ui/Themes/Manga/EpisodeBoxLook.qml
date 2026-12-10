import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    readonly property string sign: control.sign
    readonly property bool failed: sign === "failed"
    readonly property bool lit: control.hovered || control.picked
    readonly property bool dark: control.seen && !lit && !control.now && !failed
    ink: lit ? "#1b1718" : control.now || failed ? "#ffffff" : dark ? pal.card : pal.text
    opacity: control.early ? 0.55 : 1
    figure: 20
    nook: control.picking
    draws: true
    Rectangle { visible: !look.control.aside; anchors { fill: parent; margins: -2 } color: look.pal.key }
    Rectangle { anchors.fill: parent; color: look.lit ? "#ffe200" : look.control.now || look.failed ? "#e60012" : look.dark ? look.pal.key : look.pal.card }
    Rectangle {
        visible: look.sign === "running"
        anchors.bottom: parent.bottom
        width: parent.width
        height: parent.height * (look.control.load?.progress ?? 0)
        color: look.pal.accent
    }
    Rectangle {
        id: bar
        visible: look.control.progress >= 0 && look.sign !== "running"
        anchors.bottom: parent.bottom
        width: parent.width
        height: Ui.sp(7)
        color: "#1b1718"
        Rectangle { width: parent.width * look.control.progress; height: parent.height; color: "#00a0e9" }
    }
    Dashes { visible: look.sign === "waiting"; anchors { fill: parent; margins: Ui.sp(4) } pencil: look.ink; thick: 2 }
    AppIcon {
        visible: look.sign !== ""
        anchors { right: parent.right; bottom: parent.bottom; margins: Ui.sp(6); bottomMargin: Ui.sp(bar.visible ? 9 : 6) }
        name: ({ picked: "check", here: "download-done", running: "download", waiting: "clock", paused: "pause", failed: "circle-alert" })[look.sign] ?? ""
        size: Ui.sp(14)
        color: look.ink
    }
}
