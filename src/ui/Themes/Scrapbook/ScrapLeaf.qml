import QtQuick
import App

ShaderEffect {
    property real first: Ui.sp(14) + pitch - 1
    property real pitch: Ui.sp(24)
    property real margin: Ui.sp(28)
    // sheet is the leaf itself, margin the room its shadow takes round it
    property Item sheet: parent
    readonly property real pad: 16
    readonly property real dark: Theme.night ? 1 : 0
    readonly property size size: Qt.size(sheet.width, sheet.height)
    property Image source: Picture { source: "qrc:/App/resources/themes/scrapbook/stock.webp"; asynchronous: true; mipmap: true }
    visible: source.status === Image.Ready
    anchors { fill: sheet; margins: -pad }
    fragmentShader: "qrc:/App/src/ui/shaders/scrapbook_note.frag.qsb"
}
