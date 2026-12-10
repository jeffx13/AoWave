pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: show
    property real t: 0
    readonly property real size: Math.min(1, height / Ui.sp(300))
    function start() { t = 0; going.restart() }
    visible: going.running
    NumberAnimation { id: going; target: show; property: "t"; from: 0; to: 4.6; duration: 4600 } // uilint: ok a feast's greeting
    Repeater {
        model: [[0.62, 0.30, 0, 1], [0.80, 0.20, 0.6, 0], [0.45, 0.22, 1.2, 1], [0.72, 0.46, 1.9, 0], [0.55, 0.38, 2.5, 1]]
        Item {
            id: burst
            required property var modelData
            readonly property real age: show.t - modelData[2]
            x: show.width * modelData[0]
            y: show.height * modelData[1]
            visible: age > 0 && age < 1.8
            onVisibleChanged: if (visible) Sounds.play("knock", 0.6, 0.4)
            Repeater {
                model: 44
                Tinted {
                    required property int index
                    readonly property real turn: index * 0.2856 + (index % 2) * 0.12
                    readonly property real far: show.size * Ui.sp([60, 112, 160][index % 3]) * (1 - Math.exp(-burst.age * 3.2))
                    width: show.size * Ui.sp([30, 44, 58][index % 3]) * (1 - burst.age / 2.4)
                    height: width * 0.36
                    x: Math.cos(turn) * far - width / 2
                    y: Math.sin(turn) * far + Ui.sp(36) * burst.age * burst.age - height / 2
                    rotation: Math.atan2(Math.sin(turn) * far + Ui.sp(40) * burst.age, Math.cos(turn) * far) * 180 / Math.PI
                    source: "qrc:/App/resources/themes/ink/dot-1.webp"
                    ink: burst.modelData[3] ? Theme.pal.primary : (Theme.night ? "#e7bd5c" : "#b8862b")
                    opacity: 1 - burst.age / 1.8
                }
            }
        }
    }
}
