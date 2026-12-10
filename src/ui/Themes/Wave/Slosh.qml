pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: flood
    // up is how high it stands, peak the most, as shares of the height
    property real up: 0
    property real peak: 0.56
    // false where nothing of it is seen
    property bool here: true
    // false for an owner that draws the water itself
    property bool drawn: true
    visible: up > 0
    clip: true
    Water { id: pool }
    Connections {
        target: Theme.look
        ignoreUnknownSignals: true
        function onRocked(by) { if (flood.up > 0) pool.tilt(by) }
        function onShaken() {
            if (!flood.here || !Theme.alive || Theme.reduceMotion) return
            if (tide.running || stay.running) { tide.stop(); flood.up = flood.peak; stay.restart() }
            else rise.restart()
        }
    }
    NumberAnimation { id: rise; target: flood; property: "up"; to: flood.peak; duration: 900; easing.type: Easing.OutBack; onFinished: { pool.tilt(0.7); stay.restart() } } // uilint: ok the sea takes its time
    Timer { id: stay; interval: 4200; onTriggered: tide.start() }
    NumberAnimation { id: tide; target: flood; property: "up"; to: 0; duration: 2600; easing.type: Easing.InOutSine } // uilint: ok the sea takes its time
    Loader {
        anchors.fill: parent
        active: flood.drawn && flood.up > 0
        sourceComponent: Stage {
            id: sea
            folder: "wave"
            running: flood.here && Theme.alive
            fps: 60
            onPaint: t => Scenes.slosh(sea, t, flood.up, pool.heights, Theme.night)
        }
    }
}
