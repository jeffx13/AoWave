import QtQuick
import App
import "scenes.js" as Scenes

ShaderEffect {
    readonly property size size: Qt.size(width, height)
    readonly property real unit: Ui.sp(100) / 100
    readonly property real lap: Ui.sp(720)
    readonly property color shadow: Scenes.inks(Theme.night).near
    property Image source: Picture { source: "qrc:/App/resources/themes/scrapbook/" + (Theme.night ? "black" : "paper") + ".webp"; mipmap: true }
    fragmentShader: "qrc:/App/src/ui/shaders/scraplid.frag.qsb"
}
