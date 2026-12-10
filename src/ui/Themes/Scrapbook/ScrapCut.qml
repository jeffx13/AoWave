import QtQuick
import "scenes.js" as Scenes

Item {
    id: piece
    property color color: Theme.pal.card
    property bool dark: Theme.night
    readonly property var inks: Scenes.inks(dark)
    // its corners clockwise from the top left, in shares of its width and height
    property var cut: [0, 0, 1, 0, 1, 1, 0, 1]
    // lift is 0 to 1; each shadow list is down and blur of the close one, then of the wide one
    property real lift: 0
    property var rest: [1, 2, 4, 9]
    property var raised: rest
    property color line: "transparent"
    property real edge: 0
    property bool lit: false
    property bool casts: true
    ShaderEffect {
        readonly property var fits: piece.cut.concat(piece.cut.slice(-2), piece.cut.slice(-2), piece.cut.slice(-2))
        readonly property real pad: Math.ceil(Math.max(piece.rest[2] + piece.rest[3], piece.raised[2] + piece.raised[3], 2))
        readonly property size size: Qt.size(piece.width, piece.height)
        readonly property real edge: piece.edge
        readonly property vector4d ab: Qt.vector4d(fits[0], fits[1], fits[2], fits[3])
        readonly property vector4d cd: Qt.vector4d(fits[4], fits[5], fits[6], fits[7])
        readonly property vector4d ef: Qt.vector4d(fits[8], fits[9], fits[10], fits[11])
        readonly property color ink: piece.color
        readonly property color shine: piece.lit ? "#17ffffff" : "transparent"
        readonly property color rim: piece.line
        readonly property color nearby: piece.casts ? piece.inks.near : "transparent"
        readonly property color distant: piece.casts ? piece.inks.far : "transparent"
        readonly property vector4d fall: Qt.vector4d(Scenes.lerp(piece.rest[0], piece.raised[0], piece.lift), Scenes.lerp(piece.rest[1], piece.raised[1], piece.lift),
                                                     Scenes.lerp(piece.rest[2], piece.raised[2], piece.lift), Scenes.lerp(piece.rest[3], piece.raised[3], piece.lift))
        anchors { fill: parent; margins: -pad }
        fragmentShader: "qrc:/App/src/ui/shaders/scrapcut.frag.qsb"
    }
}
