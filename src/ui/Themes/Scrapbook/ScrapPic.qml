import QtQuick
import App
import "scenes.js" as Scenes

ShaderEffect {
    id: pic
    property string name: ""
    // the name of a night tone in scenes.js
    property string dim: ""
    property bool dark: Theme.night
    // strength of the light rim that sets dark paper off a dark page
    property real halo: 0
    property Image source: Picture {
        source: pic.name === "" ? "" : "qrc:/App/resources/themes/scrapbook/" + pic.name + ".webp"
        asynchronous: true
        mipmap: true
    }
    readonly property size size: Qt.size(width, height)
    property size lap: Qt.size(0, 0)
    property point from: Qt.point(0, 0)
    // rim in points, cut in shares of the picture, the fixed edges as left, top, right, bottom
    property vector4d rim: Qt.vector4d(0, 0, 0, 0)
    property vector4d cut: Qt.vector4d(0, 0, 0, 0)
    readonly property var tone: Scenes.tone(dim, dark)
    readonly property vector4d red: tone[0]
    readonly property vector4d green: tone[1]
    readonly property vector4d blue: tone[2]
    property color wash: "#ffffff"
    // the radius of each corner from the top left, clockwise
    property vector4d corners: Qt.vector4d(0, 0, 0, 0)
    // fall is down and blur of the close shadow, then the wide; the picture has room for both
    property bool casts: false
    property vector4d fall: Qt.vector4d(1, 2, 5, 12)
    readonly property color nearby: casts ? Scenes.inks(dark).near : "transparent"
    readonly property color distant: casts ? Scenes.inks(dark).far : "transparent"
    readonly property real wide: Math.max(1, source.implicitWidth)
    fragmentShader: "qrc:/App/src/ui/shaders/scrappic.frag.qsb"
}
