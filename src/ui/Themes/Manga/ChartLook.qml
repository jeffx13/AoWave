pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    // a page is an episode's length, or a round share of it where that would be too thin or thick
    readonly property real page: {
        let one = control.peak > 0 ? plot.height * 1440 / control.peak : Ui.sp(28)
        while (one > 0 && one < Ui.sp(11)) one *= 2
        while (one > Ui.sp(60)) one /= 2
        return Math.max(4, one)
    }
    readonly property int total: 180 + control.values.length * 9 + Math.ceil(plot.height / page) * 32
    property real t: total
    NumberAnimation { id: fall; target: look; property: "t"; from: 0; to: look.total; duration: Theme.dur(look.total) }
    Connections {
        target: look.control
        enabled: Theme.alive && !Theme.reduceMotion
        function onGrownChanged() { if (look.control.grown < 0.5 && !fall.running) fall.start() }
    }
    ink: pal.sub
    foot: Ui.sp(9)
    room: plot
    Item {
        id: plot
        anchors { fill: parent; leftMargin: Math.max(Ui.sp(34), look.control.aside); topMargin: Ui.sp(52); bottomMargin: Ui.sp(24) }
        Repeater {
            model: look.control.figures
            Rectangle {
                required property int index
                y: plot.height * (1 - (index + 1) * look.control.step / look.control.peak)
                width: plot.width
                height: 1
                color: look.pal.line
            }
        }
        Rectangle { y: plot.height; width: parent.width; height: 4; color: look.pal.key }
        Repeater {
            model: look.control.values.length
            delegate: Item {
                id: bar
                required property int index
                readonly property real share: Math.min(1, (look.control.values[index] ?? 0) / look.control.peak)
                readonly property bool best: look.control.best === index
                readonly property bool lit: look.control.shown === index
                readonly property real gap: Math.min(Ui.sp(9), look.control.slot * 0.28)
                readonly property real high: plot.height * share
                width: Math.max(2, Math.min(look.control.slot - gap, Ui.sp(72)))
                x: (index + 0.5) * look.control.slot - width / 2
                height: plot.height
                Repeater {
                    model: Math.ceil(bar.high / look.page - 0.2)
                    delegate: Rectangle {
                        required property int index
                        readonly property real tall: Math.min(look.page, bar.high - index * look.page) - Ui.sp(3)
                        readonly property real down: fall.running ? Math.max(0, Math.min(1, (look.t - 30 - bar.index * 9 - index * 32) / 150)) : 1
                        visible: tall > 0 && down > 0
                        y: plot.height - index * look.page - tall - Ui.sp(3) + 2 - Ui.sp(150) * (1 - down * down)
                        width: bar.width
                        height: tall
                        color: look.pal.key
                        Rectangle {
                            visible: bar.best || bar.lit
                            anchors { fill: parent; margins: Math.min(2, parent.width / 4, parent.height / 4) }
                            color: bar.lit ? "#00a0e9" : "#ffe200"
                        }
                    }
                }
                MangaBurst {
                    visible: bar.best && !fall.running
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: plot.height - bar.high - height - Ui.sp(3)
                    width: Math.max(Ui.sp(104), wordWidth * 1.8)
                    height: Ui.sp(54)
                    rays: 19
                    size: 15
                    fill: look.pal.chosen
                    ink: "#1b1718"
                    text: look.control.bestText
                }
            }
        }
    }
}
