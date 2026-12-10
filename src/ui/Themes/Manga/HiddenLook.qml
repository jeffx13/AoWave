pragma ComponentBehavior: Bound
import QtQuick
import App
import "../scene.js" as Scene

Skin {
    id: look
    required property var control
    Loader { anchors.fill: parent; sourceComponent: look.control.secret === "m-extra" ? extra : punch }
    Component { id: extra; MangaExtra { onDone: look.control.end() } }

    Component {
        id: punch
        Item {
            id: stage
            // ms since it began, which waits a moment for the picture
            property real t: 0
            function begin() {
                if (t !== 0 || run.running) return
                run.start()
                don.land(190)
                Secrets.find("m-gomu")
            }
            Timer { interval: 900; running: true; onTriggered: stage.begin() }
            NumberAnimation { id: run; target: stage; property: "t"; from: 0; to: 1180; duration: 1180; onFinished: look.control.end() } // uilint: ok a piece that plays only when called
            MangaCast { id: cast }
            function part(from, to) { return Math.max(0, Math.min(1, (t - from) / (to - from))) }
            readonly property real gone: { const k = part(900, 1180); return k * k * (2.4 * k - 1.4) }
            onTChanged: rush.repaint()

            Stage {
                id: rush
                anchors.fill: parent
                folder: "manga"
                opacity: stage.part(120, 170) * (1 - stage.part(880, 960))
                onPaint: t => {
                    const f = Math.floor(stage.t / 83)
                    Scene.fx(rush, "lines", f / 8 + 0.01, { box: [Ui.sp(200), Ui.sp(260), 120 / Scene.TAU, 2.5], spot: [width / 2, height / 2], c1: Theme.night ? [0.97, 0.945, 0.9] : [0.106, 0.09, 0.094], c2: [0.9, 0, 0.07] })
                }
            }
            Item {
                id: hole
                readonly property real come: stage.part(0, 150)
                readonly property real sit: stage.part(150, 230)
                x: (parent.width - width) / 2 + Ui.sp(1300) * stage.gone
                y: (parent.height - height) / 2 - Ui.sp(500) * stage.gone
                width: art.width + Ui.sp(20)
                height: art.height + Ui.sp(20)
                opacity: Math.min(1, come * 1.5)
                scale: (come < 1 ? 1.9 - 0.95 * come : 0.95 + 0.05 * sit) - 0.4 * Math.max(0, stage.gone)
                rotation: (come < 1 ? -9 + 10.5 * come : 1.5 - 2.5 * sit) + 39 * stage.gone
                Rectangle { anchors { fill: parent; margins: -6 } antialiasing: true; color: "#1b1718" }
                Rectangle { anchors { fill: parent; margins: -3 } antialiasing: true; color: "#fffdf8" }
                MangaPoster {
                    id: art
                    anchors.centerIn: parent
                    boxWide: Ui.sp(320)
                    boxHigh: Ui.sp(440)
                    source: cast.at(Math.floor(Date.now() / 1000))
                    onReadyChanged: if (ready) stage.begin()
                }
            }
            MangaSound {
                id: don
                visible: run.running
                readonly property real shake: stage.part(300, 470)
                x: hole.x + hole.width - Ui.sp(60) + Ui.sp(10) * Math.sin(shake * 14) * (1 - shake)
                y: hole.y + hole.height - Ui.sp(90) - Ui.sp(7) * Math.sin(shake * 14) * (1 - shake)
                word: "don"
                wide: 330
                rotation: -6 + 39 * stage.gone
            }
        }
    }
}
