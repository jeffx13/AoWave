import QtQuick
import App

ShaderEffect {
    id: hatch
    // its column and row, so the strokes run on from one to the next
    property real place: 0
    property color ink: Qt.alpha(Theme.pal.text, 0.34)
    readonly property size size: Qt.size(width, height)
    readonly property SlowClock clock: SlowClock { on: hatch.visible && Theme.alive }
    readonly property real t: Theme.reduceMotion ? 0.5 : (clock.time / 1.2 + 10 - place * 0.1) % 1
    fragmentShader: "qrc:/App/src/ui/shaders/scraphatch.frag.qsb"
}
