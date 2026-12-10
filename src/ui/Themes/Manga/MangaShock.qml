pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: panel
    clip: true
    property real jolt: 1
    function strike() { if (Theme.alive && !Theme.reduceMotion) slam.restart() }
    Rectangle { anchors.fill: parent; color: "#1b1718" }
    MangaFx { anchors.fill: parent; mode: 0; from: Qt.point(width / 2, height / 2); to: Qt.point(width * 0.2, height * 0.3); ink: "#fffdf8"; seed: 3 }
    MangaFx {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height * 2.3)
        height: Math.min(parent.height * 1.04, parent.width * 0.9)
        mode: 2
        from: Qt.point(width / 2, height / 2)
        to: Qt.point(width * 0.36, height * 0.44)
        seed: 9
        ink: "#e60012"
        paper: "#fffdf8"
        scale: 0.6 + 0.4 * panel.jolt
    }
    Item {
        id: mark
        anchors.centerIn: parent
        width: front.implicitWidth
        height: front.implicitHeight
        rotation: -9
        scale: 2.6 - 1.6 * panel.jolt
        transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.2, 0, mark.height * 0.1, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
        readonly property real size: Math.min(panel.height, panel.width * 0.8) * 0.78
        Repeater {
            model: 16
            Text {
                required property int index
                x: Math.cos(index / 8 * Math.PI) * mark.size * 0.06
                y: Math.sin(index / 8 * Math.PI) * mark.size * 0.06
                text: "!?"
                color: "#1b1718"
                font.pixelSize: mark.size
            }
        }
        Text { id: front; text: "!?"; color: "#ffe200"; font.pixelSize: mark.size }
    }
    NumberAnimation { id: slam; target: panel; property: "jolt"; from: 0; to: 1; duration: Theme.dur(240); easing { type: Easing.OutBack; overshoot: 1.6 } }
}
