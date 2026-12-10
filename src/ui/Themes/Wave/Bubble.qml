pragma ComponentBehavior: Bound
import QtQuick
import App

// px, py is the bubble's middle
Item {
    id: bubble
    property real px: 0
    property real py: 0
    property real size: Ui.sp(60)
    property real vx: 0
    property real vy: 0
    property real age: 0
    property real wobble: 0.35
    property real seed: Math.random()
    // "fish", "pearl" or nothing
    property string what
    property bool popped: false
    signal burst()

    width: size
    height: size
    x: px - size / 2
    y: py - size / 2

    function pop() {
        if (popped) return
        popped = true
        going.restart()
    }
    NumberAnimation { id: going; target: film; property: "burst"; from: 0.001; to: 1; duration: 420; onFinished: bubble.burst() } // uilint: ok a bubble bursts at its own speed

    Loader {
        anchors.centerIn: parent
        active: bubble.what === "fish"
        visible: !bubble.popped
        sourceComponent: Creature {
            picture: bubble.seed < 0.5 ? "goldfish-1" : "goldfish-2"
            width: bubble.size * 0.62
            pace: 1.3
            reach: 0.34
        }
    }
    Loader {
        anchors.centerIn: parent
        active: bubble.what === "pearl"
        visible: !bubble.popped
        sourceComponent: Pearl { width: bubble.size * 0.26 }
    }
    ShaderEffect {
        id: film
        anchors.centerIn: parent
        width: bubble.size / 0.6 + 4
        height: width
        property real t: bubble.age
        property real wobble: bubble.wobble
        property real burst: 0
        property real seed: bubble.seed
        property real size: width * Screen.devicePixelRatio
        property real tint: 0
        property real night: Theme.night ? 1 : 0
        property color depth: "#1f4a78"
        fragmentShader: "qrc:/App/src/ui/shaders/wave_bubble.frag.qsb"
    }
}
