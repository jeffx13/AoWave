import QtQuick
import App
import "scenes.js" as Scenes

ShaderEffect {
    property string dim: "kraft"
    readonly property real pad: 14
    readonly property real dip: Ui.sp(8)
    readonly property size size: Qt.size(width - 2 * pad, height - 2 * pad)
    readonly property size lap: Qt.size(Ui.sp(240), Ui.sp(160))
    readonly property var tone: Scenes.tone(dim, Theme.night)
    readonly property vector4d red: tone[0]
    readonly property vector4d green: tone[1]
    readonly property vector4d blue: tone[2]
    readonly property color nearby: Scenes.inks(Theme.night).near
    readonly property color distant: Scenes.inks(Theme.night).far
    property Image source: Picture { source: "qrc:/App/resources/themes/scrapbook/kraft.webp"; mipmap: true }
    anchors.margins: -pad
    fragmentShader: "qrc:/App/src/ui/shaders/scrappocket.frag.qsb"
}
