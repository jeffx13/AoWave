pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: dragon
    signal done()

    readonly property real life: 5.6
    property real t
    function ease(a: real, b: real): real { const q = Math.max(0, Math.min(1, (t - a) / (b - a))); return q * q * (3 - 2 * q) }
    readonly property real come: ease(0, 3.8)
    readonly property real push: ease(3.3, 4.9)
    readonly property real span: Math.min(height * 1.1, width) * (0.2 + 0.8 * come * come) * (1 + 0.55 * push)
    readonly property point head: Qt.point(width * (0.66 - 0.17 * come), height * (0.28 + 0.1 * come + 0.1 * push) + Math.sin(t * 2.2) * height * 0.01)
    readonly property color mist: Theme.night ? "#1c1f29" : "#d9d3c5"

    NumberAnimation on t { from: 0; to: dragon.life; duration: dragon.life * 1000; onFinished: dragon.done() } // uilint: ok the dragon's one coming
    Component.onCompleted: Sounds.play("whoosh", 0.7)
    Timer { interval: 3300; running: true; onTriggered: Sounds.play("thunder") }

    opacity: 1 - ease(life - 0.6, life)

    // nothing under it can be seen, so the click that ends it opens nothing
    MouseArea { anchors.fill: parent; z: 1; acceptedButtons: Qt.AllButtons; onPressed: dragon.done() }

    Rectangle { anchors.fill: parent; color: Theme.night ? "#0d0e12" : "#e9e2d2"; opacity: dragon.ease(0, 0.3) }

    component Cloud: ShaderEffect {
        property size px: Qt.size(width, height)
        property real t: dragon.t
        property real kind: 3
        property real much: 1
        property real wind: 0.6
        property point moon
        property real radius: 0
        property real night: 0
        property real foot: 0
        property color ink: Theme.night ? "#565d70" : "#3b3f4a"
        fragmentShader: "qrc:/App/src/ui/shaders/ink_sky.frag.qsb"
    }

    Cloud { anchors.fill: parent; much: 0.62 * dragon.ease(0, 0.5); wind: 0.35 }
    Cloud {
        readonly property real wide: dragon.span * 1.5
        x: dragon.head.x - wide / 2
        y: dragon.head.y - height * 0.4
        width: wide
        height: wide * 0.8
        radius: 1
        much: 0.8 * dragon.ease(0, 0.6)
        wind: 0.5
    }

    ShaderEffect {
        anchors.fill: parent
        blending: true
        mesh: GridMesh { resolution: Qt.size(96, 104) }
        property var skin: Picture { source: "qrc:/App/resources/themes/ink/dragon-front.webp"; mipmap: true }
        property point anchor: Qt.point(0.333, 0.29)
        property point place: dragon.head
        property real span: dragon.span
        property real aspect: 840 / 900
        property real t: dragon.t
        property real yaw: -0.6 * (1 - dragon.come) + 0.09 * Math.sin(dragon.t * 1.6)
        property real pitch: 0.3 * (1 - dragon.come) - 0.05 * dragon.push
        property real rise: 0.2 + 0.18 * dragon.push + 0.02 * Math.sin(dragon.t * 3)
        property real reveal: 0.12 + 1.4 * dragon.ease(0, 2.4)
        property real night: Theme.night ? 1 : 0
        property color mist: dragon.mist
        vertexShader: "qrc:/App/src/ui/shaders/ink_dragon.vert.qsb"
        fragmentShader: "qrc:/App/src/ui/shaders/ink_dragon.frag.qsb"
    }

    Cloud { y: parent.height * 0.66; width: parent.width; height: parent.height * 0.46; much: 0.55 * dragon.ease(0, 0.8) * (1 - 0.6 * dragon.push); wind: 1.4; radius: 1; ink: dragon.mist }
    Cloud {
        readonly property real puff: dragon.ease(3.2, 4.8)
        visible: puff > 0
        width: dragon.span * (0.25 + 0.55 * puff)
        height: width * 0.55
        x: dragon.head.x - width / 2
        y: dragon.head.y + dragon.span * 0.04 + height * 0.1 * puff
        radius: 1
        much: 0.6 * dragon.ease(3.2, 3.6) * (1 - dragon.ease(4.6, 5.3))
        wind: 1.8
        ink: Theme.night ? "#8d93a4" : "#f1ece0"
    }
}
