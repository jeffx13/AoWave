import QtQuick
import App

Item {
    id: burst
    property string text: ""
    property int size: 15
    property color fill: "#e5007f"
    property color ink: "#ffffff"
    property color edge: "#1b1718"
    property int rays: 13
    property real seed: 5
    // a five-pointed star without a line
    property bool starry: false
    // the width the words are shrunk into where a language needs more, 0 for any
    property real room: 0
    readonly property real wordWidth: words.implicitWidth
    width: Ui.sp(62)
    height: Ui.sp(56)
    ShaderEffect {
        readonly property size area: Qt.size(width, height)
        readonly property real rays: burst.rays
        readonly property real deep: burst.starry ? 0.42 : burst.rays > 16 ? 0.66 : 0.74
        readonly property real uneven: burst.starry ? 0 : burst.rays > 16 ? 0.2 : 0.13
        readonly property real seed: burst.seed
        readonly property real rim: burst.starry ? 0 : Ui.sp(3)
        readonly property color fill: burst.fill
        readonly property color edge: burst.edge
        anchors.fill: parent
        fragmentShader: "qrc:/App/src/ui/shaders/manga_star.frag.qsb"
    }
    Text {
        id: words
        anchors.centerIn: parent
        scale: burst.room > 0 ? Math.min(1, burst.room / implicitWidth) : 1
        rotation: -8
        horizontalAlignment: Text.AlignHCenter
        text: burst.text
        color: burst.ink
        font.pixelSize: Ui.tp(burst.size)
        lineHeight: 0.92
    }
}
