pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: chase
    signal done()
    property real t
    readonly property real life: 11
    opacity: Math.min(1, t * 3, (life - t) * 1.4)
    NumberAnimation on t { from: 0; to: chase.life; duration: chase.life * 1000; onFinished: chase.done() } // uilint: ok the one big wonder
    Component.onCompleted: Sounds.play("gallop", 1.2, 0.6)

    // a length of the scroll unrolls for them to run on, or their fine lines are lost on the covers
    Rectangle {
        width: parent.width * Math.min(1, chase.t / 0.9)
        y: parent.height - height
        height: Math.min(parent.height, Ui.sp(400))
        color: Theme.pal.paper
        // what it covers cannot be seen, so a click on it only ends the frolic
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: chase.done() }
        Tinted { y: -height / 2; width: parent.width; height: Ui.sp(22); source: "qrc:/App/resources/themes/ink/dry-4.webp"; ink: Theme.pal.text }
    }

    Tinted {
        x: 0
        y: parent.height - Ui.sp(66)
        width: parent.width * Math.min(1, chase.t / 1.4)
        height: Ui.sp(70)
        source: "qrc:/App/resources/themes/ink/dry-4.webp"
        ink: Theme.pal.text
        opacity: 0.55
    }
    Repeater {
        model: [[1, 0, 1.0, 300], [2, 0.55, 1.05, 270], [3, 1.3, 1.2, 240], [0, 2.1, 0.95, 265], [5, 2.9, 1.0, 285], [1, 3.7, 0.7, 320], [2, 4.2, 0.75, 300]]
        Item {
            id: one
            required property var modelData
            required property int index
            readonly property real age: Math.max(0, chase.t - modelData[1])
            readonly property real beat: (age * 1.5 + index * 0.3) % 1
            readonly property real lift: beat < 0.6 ? Math.sin(beat / 0.6 * Math.PI) : 0
            width: Ui.sp(250) * modelData[2]
            height: width * 220 / 260
            x: -width + age * Ui.sp(modelData[3])
            y: chase.height - height - Ui.sp(14) - lift * Ui.sp(one.modelData[0] === 0 || one.modelData[0] === 1 ? 110 : 64)
            visible: age > 0 && x < chase.width
            rotation: (beat < 0.6 ? beat / 0.6 - 0.5 : 0) * 18
            InkSprite {
                anchors.fill: parent
                name: "frolic"
                from: Qt.rect(one.modelData[0] % 4 * 0.25, Math.floor(one.modelData[0] / 4) * 0.5, 0.25, 0.5)
                solid: 1
            }
            Tinted {
                visible: one.beat > 0.6 && one.beat < 0.95
                x: parent.width * 0.05
                y: parent.height - height / 2 + one.lift
                width: parent.width * (0.3 + (one.beat - 0.6))
                height: width * 0.4
                source: "qrc:/App/resources/themes/ink/splash-1.webp"
                ink: Theme.pal.text
                opacity: (0.95 - one.beat) * 2.4
            }
        }
    }
}
