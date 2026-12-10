import QtQuick
import App

ShaderEffect {
    id: fall
    property int place: 0
    property real rimmed: 0
    readonly property SlowClock clock: SlowClock { on: fall.visible && fall.held < 0 && Theme.alive }
    readonly property real k: clock.time / 2.2 % 1
    property real held: -1
    property color ink: Theme.pal.text
    readonly property real at: [0.38, 0.12, 0.64, 1][place % 4]
    // the first shows a third of its way, so that rows do not start in step
    readonly property real beat: (k + [0, 0.77, 0.23, 0.59][(place * 3 + Math.floor(place / 4)) % 4]) % 1
    property Image mask: Picture { source: "qrc:/App/resources/themes/ink/cover.webp"; asynchronous: true; mipmap: true }
    property Image picture: Picture { source: "qrc:/App/resources/themes/ink/waterfall.webp"; asynchronous: true; mipmap: true }
    readonly property point rim: rimmed > 0 && width > 0 && height > 0 ? Qt.point(Math.min(0.5, rimmed / width), Math.min(0.5, rimmed / height)) : Qt.point(0, 0)
    fragmentShader: "qrc:/App/src/ui/shaders/ink_fall.frag.qsb"
}
