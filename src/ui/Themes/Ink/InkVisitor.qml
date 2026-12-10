import QtQuick
import App

Item {
    id: visit
    property string kind: "frog"
    property real t: 0
    property bool fleeing: false

    readonly property bool hops: kind === "frog" || kind === "hare"
    // the painted ones face left, so they cross that way
    readonly property int way: hops ? 1 : -1
    readonly property real life: hops ? 8 : kind === "donkey" ? 15 : 17
    readonly property real size: Math.min(0.7, height / Ui.sp(kind === "insects" ? 180 : kind === "donkey" ? 190 : 250))
    readonly property real wide: Ui.sp(kind === "insects" ? 520 : kind === "donkey" ? 250 : 200) * size
    readonly property real along: t / life
    readonly property real stride: hops ? Math.floor(t / 0.75) + Math.min(1, (t % 0.75) / 0.45) : 0
    readonly property real lift: hops && t % 0.75 < 0.45 ? Math.sin((t % 0.75) / 0.45 * Math.PI) : 0
    function start(what: string) {
        kind = what
        fleeing = false
        t = 0
        crossing.restart()
        Sounds.play(what === "frog" ? "drop" : what === "donkey" ? "bell" : what === "hare" ? "rustle" : "pluck", what === "frog" ? 0.7 : 1, 0.5)
    }
    function stop() { crossing.stop(); t = 0 }
    visible: crossing.running
    NumberAnimation { id: crossing; target: visit; property: "t"; from: 0; to: visit.life; duration: (to - from) * (visit.fleeing ? 250 : 1000) } // uilint: ok a small visit

    Item {
        width: visit.wide
        height: picture.height
        x: visit.way > 0 ? -width + visit.along * (visit.width + width * 1.2) : visit.width - visit.along * (visit.width + width)
        y: visit.height - height - Ui.sp(6) - visit.lift * Ui.sp(visit.kind === "frog" ? 90 : 60) * visit.size
        rotation: visit.hops ? (visit.lift > 0 ? (visit.t % 0.75 / 0.45 - 0.5) * 22 : 0) : Math.sin(visit.t * 5) * 0.8

        InkSprite {
            id: picture
            name: visit.hops ? "frolic" : visit.kind
            from: visit.kind === "frog" ? Qt.rect(0.25, 0, 0.25, 0.5) : visit.kind === "hare" ? Qt.rect(0.5, 0, 0.25, 0.5) : Qt.rect(0, 0, 1, 1)
            solid: 1
            width: parent.width
            height: width * (visit.hops ? 220 / 260 : visit.kind === "donkey" ? 441 / 620 : 411 / 1200)
            y: visit.hops ? 0 : -Math.abs(Math.sin(visit.t * 4.4)) * Ui.sp(5)
        }
        MouseArea {
            anchors { fill: parent; topMargin: parent.height * 0.3; leftMargin: parent.width * 0.15; rightMargin: parent.width * 0.15 }
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (visit.fleeing) return
                const done = visit.t
                crossing.stop()
                visit.fleeing = true
                crossing.from = done
                crossing.restart()
                crossing.from = 0
                Sounds.play("whirl", 1.4, 0.6)
            }
        }
    }
}
