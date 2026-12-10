import QtQuick
import App

Item {
    id: row
    property real share: 0
    // running, waiting, paused, failed or done
    property string stage: ""
    property bool busy: false
    readonly property real step: Ui.sp(10)
    readonly property int slots: Math.floor(width / step)
    readonly property int done: Math.floor(share * slots)
    readonly property bool failed: stage === "failed"
    implicitHeight: Ui.sp(18)
    ShaderEffect {
        readonly property real step_: row.step
        readonly property real done: row.done
        readonly property SlowClock clock: SlowClock { on: row.busy && row.visible && Theme.alive }
        readonly property real busy: row.busy && !Theme.reduceMotion ? clock.time / 2.6 % 1 : -1
        readonly property size size: Qt.size(width, height)
        readonly property color line: Theme.night ? "#66f1e5cf" : "#804a3420"
        readonly property color hole: row.failed ? (Theme.night ? "#d8452c" : "#b3301c") : Theme.night ? "#eeddb8" : "#3a2a1c"
        readonly property color shade: Theme.night && !row.failed ? "#00000000" : row.failed ? "#80000000" : "#b0000000"
        readonly property color shine: Theme.night || row.failed ? "#00ffffff" : "#66ffffff"
        anchors.fill: parent
        fragmentShader: "qrc:/App/src/ui/shaders/scrapslots.frag.qsb"
    }
    property int before: -1
    onDoneChanged: {
        if (before >= 0 && done > before && stage === "running" && Theme.alive && !Theme.reduceMotion) chip.fall(done - 1)
        before = done
    }
    Rectangle {
        id: chip
        property real from: 0
        property real k: 1
        property real way: 1
        function fall(slot) {
            from = (slot + 0.2) * row.step
            way = slot % 2 ? 1 : -1
            drop.restart()
        }
        visible: k < 1
        x: from + way * Ui.sp(9) * k
        y: Ui.sp(2) + Ui.sp(58) * k * k
        width: Ui.sp(6)
        height: Ui.sp(14)
        rotation: way * 190 * k
        opacity: k < 0.6 ? 1 : (1 - k) / 0.4
        color: Theme.night ? "#b7a37c" : "#f3e4bd"
        NumberAnimation { id: drop; target: chip; property: "k"; from: 0; to: 1; duration: 460 } // uilint: ok a falling chip, only while a download runs
    }
}
