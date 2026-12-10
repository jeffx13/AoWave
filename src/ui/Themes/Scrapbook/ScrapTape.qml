import QtQuick
import App

Item {
    id: tape
    // yellow, blue, pink, mint, asters, plum, cranes, garden or daisies
    property string pattern: "yellow"
    property bool dark: Theme.night
    // how tall the pattern lies there, as tall as the tape if 0
    property real grain: 0
    property bool upright: false
    property real pale: 0
    property real shade: 1
    property real body: 0.92
    property bool torn: true
    readonly property real across: upright ? width : height
    ShaderEffect {
        readonly property real pad: 3
        readonly property real dim: (tape.dark ? 0.8 : 1) * tape.shade
        readonly property real body: tape.body
        readonly property real pale: tape.pale
        readonly property real teeth: 4
        readonly property real bite: tape.torn ? tape.across * 0.10 : 0
        readonly property real upright: tape.upright ? 1 : 0
        readonly property size size: Qt.size(tape.width, tape.height)
        readonly property real tall: tape.grain || tape.across
        readonly property size lap: Qt.size(tall * (source.implicitWidth || 45) / 45, tall)
        readonly property point from: Qt.point(0, (tall - tape.across) / 2)
        property Image source: Picture {
            source: "qrc:/App/resources/themes/scrapbook/tape-" + tape.pattern + ".webp"
            asynchronous: true
            mipmap: true
        }
        anchors { fill: parent; margins: -pad }
        visible: source.status === Image.Ready
        fragmentShader: "qrc:/App/src/ui/shaders/scraptape.frag.qsb"
    }
}
