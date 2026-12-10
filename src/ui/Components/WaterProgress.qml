import QtQuick

ShaderEffect {
    id: water

    property real progress: 0
    property real buffered: 0
    property bool turbulentFront: false
    property bool animating: true
    property color waterColor: Theme.accent
    property color trackColor: "transparent"
    property real waterOpacity: 1
    property real bubbles: 1
    property real bubbleScale: 1

    property real time: 0
    readonly property real aspect: height > 0 ? width / height : 1
    readonly property real turbulent: turbulentFront ? 1 : 0
    readonly property real intensity: waterOpacity
    readonly property vector4d waterRgba: Qt.vector4d(waterColor.r, waterColor.g, waterColor.b, waterColor.a)
    readonly property vector4d trackRgba: Qt.vector4d(trackColor.r, trackColor.g, trackColor.b, trackColor.a)

    fragmentShader: "qrc:/App/src/ui/shaders/water.frag.qsb"
    blending: true

    // 30 steps a second: a frame animation kept the whole window drawing at the display's rate
    Timer {
        interval: 33
        repeat: true
        running: water.visible && water.animating && water.progress > 0 && !Theme.reduceMotion
        onTriggered: water.time = (water.time + interval / 1000) % 3600
    }
}
