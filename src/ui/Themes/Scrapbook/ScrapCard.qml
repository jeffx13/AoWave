import QtQuick
import App
import "scenes.js" as Scenes

ShaderEffect {
    // the card itself, without the room its shadow takes round it
    property size size
    property size corner
    property real first: 1
    property real last: 1
    property real at: 0
    property vector4d fall: Qt.vector4d(1, 2, 5, 14)
    readonly property real pad: 16
    readonly property size rim: Qt.size(Ui.sp(35), Ui.sp(30))
    readonly property var tone: Scenes.tone("card", Theme.night)
    readonly property vector4d red: tone[0]
    readonly property vector4d green: tone[1]
    readonly property vector4d blue: tone[2]
    readonly property color nearby: Scenes.inks(Theme.night).near
    readonly property color distant: Scenes.inks(Theme.night).far
    readonly property Image source: Picture { source: "qrc:/App/resources/themes/scrapbook/card-cream.webp"; mipmap: true }
    visible: source.status === Image.Ready
    fragmentShader: "qrc:/App/src/ui/shaders/scrapcard.frag.qsb"
}
