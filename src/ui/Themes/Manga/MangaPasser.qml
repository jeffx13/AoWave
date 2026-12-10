pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: passer
    objectName: "mangaPasser"
    property string who: "runner"
    property real t: 0
    readonly property bool fast: who === "runner"
    readonly property bool lively: visible && App.settings.visitors && Theme.alive && !Theme.reduceMotion
    onLivelyChanged: if (!lively) run.stop()
    clip: true

    function pass(kind) {
        if (!lively) return
        who = kind
        run.restart()
        if (fast) Sounds.play("whoosh", 1, 0.5)
    }
    NumberAnimation { id: run; target: passer; property: "t"; from: 0; to: 1; duration: passer.fast ? 2300 : 16000 } // uilint: ok passes by itself, with motion on
    Connections {
        target: Ui
        // every other visit is MangaPeek's
        function onVisit() {
            if (Math.floor(Date.now() / 5000) % 2 === 0) passer.pass(World.hour >= 22 || World.hour < 6 || Math.random() < 0.35 ? "tortoise" : "runner")
        }
    }

    Item {
        visible: run.running && passer.fast
        height: passer.height - Ui.sp(8)
        width: Math.round(height * 190 / 220)
        x: -width + (passer.width + 2 * width) * passer.t
        y: passer.height - height - 3
        Item {
            anchors.fill: parent
            clip: true
            Picture {
                x: -(Math.floor(passer.t * 40) % 10) * parent.width
                width: parent.width * 14
                height: parent.height
                source: passer.fast && run.running ? "qrc:/App/resources/themes/manga/runner.webp" : ""
                mipmap: true
            }
        }
        Repeater {
            model: 4
            Rectangle {
                required property int index
                x: -width - Ui.sp(4 + (index * 17) % 23)
                y: Ui.sp(8 + index * 10)
                width: Ui.sp(40 + (index * 31) % 50)
                height: 2
                color: "#1b1718"
            }
        }
    }
    Picture {
        visible: run.running && !passer.fast
        width: Ui.sp(64)
        height: Math.round(width * 202 / 340)
        source: visible ? "qrc:/App/resources/themes/manga/tortoise.webp" : ""
        mipmap: true
        readonly property real step: passer.t * 46
        x: passer.width - (passer.width * 0.4 + width) * (Math.floor(step) + Math.min(1, (step % 1) * 1.6)) / 46
        y: passer.height - height - 3 - (step % 1 < 0.6 ? Ui.sp(2) : 0)
        opacity: passer.t > 0.92 ? (1 - passer.t) / 0.08 : 1
        rotation: step % 2 < 1 ? 1.5 : -1.5
    }
}
