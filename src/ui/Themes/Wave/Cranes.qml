pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: sky
    property real t: 0
    readonly property real u: t / 13
    clip: true
    visible: flight.running
    function fly() { flight.restart() }
    NumberAnimation { id: flight; target: sky; property: "t"; from: 0; to: 13; duration: 13000 } // uilint: ok a flight, only while Theme.alive
    Repeater {
        model: [[0, 0, 1], [-92, 30, 0.94], [-178, 66, 0.88], [-104, -34, 0.90], [-262, 96, 0.84]]
        Item {
            id: bird
            required property var modelData
            required property int index
            readonly property real p: index * 0.19
            readonly property real q: (sky.t * 0.92 + p) % 1
            readonly property int pose: q < 0.36 ? 0 : q < 0.47 ? 1 : q < 0.86 ? 2 : 1
            readonly property real size: Ui.sp(100) / 100 * 0.36 * modelData[2]
            x: Ui.sp(-140 + modelData[0]) + sky.u * (sky.width + Ui.sp(480)) - 143 * size
            y: Ui.sp(26) + sky.height * 0.20 + Ui.sp(modelData[1] * 0.62 - sky.u * 34 + Math.sin(sky.t * 0.8 + p * 9) * 5 + (pose === 2 ? -4 : 3)) - 228 * size
            width: 420 * size
            height: 380 * size
            clip: true
            opacity: Theme.night ? 0.85 : 1
            transform: [
                Scale { origin { x: 143 * bird.size; y: 228 * bird.size } yScale: bird.pose === 0 ? 0.90 + 0.10 * Math.sin(bird.q / 0.36 * Math.PI) : bird.pose === 2 ? 0.92 + 0.08 * Math.sin((bird.q - 0.47) / 0.39 * Math.PI) : 1 },
                Rotation { origin { x: 143 * bird.size; y: 228 * bird.size } angle: -5 }
            ]
            Picture {
                x: -bird.pose * bird.width
                width: 3 * bird.width
                height: bird.height
                source: "qrc:/App/resources/themes/wave/cranes.webp"
                sourceSize.width: 1260
                asynchronous: true
            }
        }
    }
}
