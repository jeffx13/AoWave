pragma ComponentBehavior: Bound
import QtQuick
import App
import "../scene.js" as Scene
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property real share: control.share
    // keyed by file, {lane, k, goal, status, row, title, leapt, sunk}
    property var shoal: ({})
    property int many: 0
    property real rate: 0
    // the carp change in place, which no binding sees
    property int counted: 0
    function count() {
        const here = {}
        let speed = 0
        for (const one of App.downloads.underWay()) {
            here[one.key] = true
            const lanes = Object.values(shoal).map(carp => carp.lane)
            const carp = shoal[one.key] ?? (shoal[one.key] = { lane: Array.from({ length: 40 }, (_, i) => i).find(i => !lanes.includes(i)), k: one.progress / 100, leapt: -1, sunk: -1 })
            Object.assign(carp, { row: one.row, title: one.title, status: one.status, goal: one.progress / 100 })
            speed += one.rate
        }
        for (const key in shoal) {
            const carp = shoal[key]
            // nothing swims or leaps then, so each stands where it is and goes at once
            if (Theme.reduceMotion) {
                if (here[key]) carp.k = carp.goal
                else delete shoal[key]
                continue
            }
            if (here[key] || carp.leapt >= 0 || carp.sunk >= 0) continue
            const done = carp.goal > 0.95
            carp[done ? "leapt" : "sunk"] = falls.clock
            if (done && look.visible && Theme.alive) Sounds.play("splash", 1.25, 0.5)
        }
        rate = speed
        many = Object.keys(shoal).length
        ++counted
        falls.repaint()
    }
    Component.onCompleted: count()
    Connections { target: App.downloads; function onOverviewChanged() { look.count() } }

    Stage {
        id: falls
        property real clock: 2
        property real last: -1
        // [key, x, y, size] of where each was last painted, for the pointer
        property var spots: []
        // without downloads one swims where it looks best
        property real climbed: look.share < 0 ? 0.62 : look.share
        Behavior on climbed { NumberAnimation { duration: Theme.dur(900); easing.type: Easing.InOutQuad } }
        onClimbedChanged: repaint()
        anchors { fill: parent; leftMargin: 2 }
        folder: "wave"
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion
        still: 2
        onPaint: t => {
            const dt = last < 0 ? 0 : Scene.clamp(t - last, 0, 0.1)
            last = t
            clock += dt * (0.7 + Math.min(1.7, look.rate / 6e6))
            if (look.many === 0) return Scenes.waterfall(falls, clock, Theme.night, climbed)
            spots = Scenes.shoal(falls, clock, dt, Theme.night, look.shoal)
            for (const key in look.shoal)
                if (look.shoal[key].gone) { delete look.shoal[key]; look.many = Object.keys(look.shoal).length }
        }
        Connections {
            target: Theme
            function onNightChanged() { falls.repaint() }
        }
    }
    MouseArea {
        id: over
        anchors.fill: falls
        hoverEnabled: true
        readonly property string at: {
            void falls.time
            const hit = falls.spots.find(spot => Math.hypot(mouseX - spot[1], mouseY - spot[2]) < spot[3] * 0.62)
            return containsMouse && hit ? hit[0] : ""
        }
        readonly property var carp: look.shoal[at] ?? null
        readonly property int status: { void look.counted; return carp?.status ?? -1 }
        readonly property int percent: { void look.counted; return Math.round((carp?.goal ?? 0) * 100) }
        readonly property bool resting: status >= DownloadTask.Paused
        cursorShape: resting ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (resting) { Sounds.play("splash", 1.3, 0.5); App.downloads.resumeTask(carp.row) }
        AppToolTip {
            visible: over.at !== ""
            x: over.mouseX + Ui.sp(14)
            y: over.mouseY + Ui.sp(14)
            text: over.carp ? over.carp.title + "\n" + (over.status === DownloadTask.Failed ? qsTr("Failed; a click tries again") : over.status === DownloadTask.Paused ? qsTr("Paused; a click goes on") : over.percent + "%") : ""
        }
    }
    Rectangle { width: 2; height: parent.height; color: look.pal.key }
    Rectangle {
        visible: look.share >= 0
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: Ui.sp(16); bottomMargin: Ui.sp(14) }
        width: words.implicitWidth + Ui.sp(28)
        height: words.implicitHeight + Ui.sp(16)
        color: Qt.alpha(Theme.slip.card, 0.94)
        border { width: 1.5; color: Theme.slip.key }
        Column {
            id: words
            anchors.centerIn: parent
            Text { anchors.right: parent.right; text: look.control.percent; color: Theme.slip.text; font.pixelSize: Ui.tp(34); lineHeight: 0.9 }
            Text { anchors.right: parent.right; text: look.control.caption; color: Theme.slip.text; font.pixelSize: Ui.tp(Theme.captionSize) }
        }
    }
}
