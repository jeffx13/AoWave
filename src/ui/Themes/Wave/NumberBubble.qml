import QtQuick
import App

Item {
    id: bubble
    property int count: 0
    property string words: count
    // whose count it is; a reused card changes both at once, and then nothing bursts
    property string key
    property string was
    property int seen: 0
    property color depth: "#1f4a78"
    property real wobble: 0
    readonly property bool going: way.running
    // until its last burst is over
    readonly property bool lasts: count > 0 || seen > 0 || going
    implicitHeight: Ui.sp(28)
    implicitWidth: height
    visible: count > 0 || going

    function settle() {
        if (key === was && count === 0 && seen > 0 && Theme.alive && !Theme.reduceMotion) { way.restart(); Sounds.play("pop", 1.5, 0.35) }
        else if (key === was && count > seen && Theme.alive && !Theme.reduceMotion) shiver.restart()
        seen = count
        was = key
    }
    onCountChanged: Qt.callLater(settle)
    onKeyChanged: Qt.callLater(settle)
    Component.onCompleted: settle()
    NumberAnimation { id: way; target: film; property: "burst"; from: 0.001; to: 1; duration: 420; onFinished: film.burst = 0 } // uilint: ok a bubble bursts at its own speed
    SequentialAnimation {
        id: shiver
        NumberAnimation { target: bubble; property: "wobble"; to: 1.4; duration: Theme.dur(120) }
        NumberAnimation { target: bubble; property: "wobble"; to: 0; duration: 700; easing.type: Easing.OutElastic } // uilint: ok a bubble that shivers
    }
    ShaderEffect {
        id: film
        anchors.centerIn: parent
        width: Math.max(bubble.width, bubble.height) / 0.6 + 2
        height: width
        property real t: 1.3
        property real wobble: 0.25 + bubble.wobble
        property real burst: 0
        property real seed: 0.4
        property real size: width * Screen.devicePixelRatio
        property real tint: 1.08
        property real night: 1
        property color depth: bubble.depth
        fragmentShader: "qrc:/App/src/ui/shaders/wave_bubble.frag.qsb"
    }
    Text {
        visible: !bubble.going
        anchors.centerIn: parent
        text: bubble.words
        color: "#fff8e6"
        font.pixelSize: Math.round(bubble.height * (text.length > 3 ? 0.36 : text.length > 2 ? 0.42 : 0.5)) // uilint: ok as large as its bubble
    }
}
