pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: cry
    property string text: ""
    property int size: 40
    property color fill: "#ffe200"
    property color edge: "#1b1718"
    property real tilt: -10

    width: 0
    height: 0
    visible: run.running
    function shout() { run.restart() }

    Item {
        id: word
        anchors.centerIn: parent
        width: front.implicitWidth
        height: front.implicitHeight
        rotation: cry.tilt
        Repeater {
            model: 16
            Text {
                required property int index
                x: Math.cos(index / 8 * Math.PI) * Ui.sp(cry.size * 0.13)
                y: Math.sin(index / 8 * Math.PI) * Ui.sp(cry.size * 0.13)
                text: cry.text
                color: "#fffdf8"
                font.pixelSize: front.font.pixelSize
            }
        }
        Repeater {
            model: 16
            Text {
                required property int index
                x: Math.cos(index / 8 * Math.PI) * Ui.sp(cry.size * 0.075)
                y: Math.sin(index / 8 * Math.PI) * Ui.sp(cry.size * 0.075)
                text: cry.text
                color: cry.edge
                font.pixelSize: front.font.pixelSize
            }
        }
        Text {
            id: front
            text: cry.text
            color: cry.fill
            font.pixelSize: Ui.tp(cry.size)
        }
    }
    SequentialAnimation {
        id: run
        ParallelAnimation {
            NumberAnimation { target: word; property: "scale"; from: 0.35; to: 1; duration: Theme.dur(150); easing { type: Easing.OutBack; overshoot: 2.6 } }
            NumberAnimation { target: word; property: "opacity"; from: 0; to: 1; duration: Theme.dur(50) }
        }
        PauseAnimation { duration: 620 }
        ParallelAnimation {
            NumberAnimation { target: word; property: "scale"; to: 1.18; duration: Theme.dur(170) }
            NumberAnimation { target: word; property: "opacity"; to: 0; duration: Theme.dur(170) }
        }
    }
}
