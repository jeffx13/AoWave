import QtQuick
import App

Item {
    id: peek
    property string who: ""
    // ms since it came
    property real t: 0
    width: Ui.sp(190)
    height: Ui.barHeight + Ui.sp(40) - 3
    visible: asked || run.running
    opacity: run.running ? 1 : 0
    clip: true
    // a visit waits until the poster has loaded
    property bool asked: false
    function visit(cover) {
        if (run.running || cover === "") return
        asked = true
        who = cover
        if (face.ready) begin()
    }
    function begin() {
        if (!asked) return
        asked = false
        run.restart()
        word.land(260)
    }
    NumberAnimation { id: run; target: peek; property: "t"; from: 0; to: 2600; duration: 2600 } // uilint: ok started only with motion on
    function part(from, to) { return Math.max(0, Math.min(1, (t - from) / (to - from))) }
    MangaPoster {
        id: face
        onReadyChanged: if (ready) peek.begin()
        x: parent.width - width - Ui.sp(14)
        y: parent.height - (height - Ui.sp(2)) * (1 - Math.pow(1 - peek.part(0, 220), 3)) * (1 - Math.pow(peek.part(2400, 2600), 2))
        boxWide: Ui.sp(60)
        boxHigh: parent.height - Ui.sp(8)
        decode: 200
        source: peek.who
        transformOrigin: Item.Bottom
        rotation: 6 * (-peek.part(700, 790) + 2 * peek.part(1350, 1470) - peek.part(2050, 2140))
    }
    MangaSound {
        id: word
        x: face.x - width - Ui.sp(10)
        y: (parent.height - height) / 2
        word: "jiro"
        wide: 92
        rotation: -5
        opacity: 1 - peek.part(2418, 2600)
    }
}
