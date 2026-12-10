import QtQuick
import App

Skin {
    id: look
    required property SideBar control
    inset: Ui.sp(27)
    readonly property bool away: Ui.film && !hover.hovered
    glow: away ? 0.5 : Ui.film ? 0.8 : Theme.night ? 0.74 : 1
    Behavior on glow { NumberAnimation { duration: Theme.dur(300) } }
    HoverHandler { id: hover }
    Rectangle {
        anchors { left: parent.right; top: parent.top; bottom: parent.bottom }
        width: Ui.sp(10)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#5a000000" }
            GradientStop { position: 0.4; color: "#26000000" }
            GradientStop { position: 1; color: "#00000000" }
        }
    }
    ShaderEffect {
        property real dim: look.away ? 0.42 : look.glow
        Behavior on dim { NumberAnimation { duration: Theme.dur(300) } }
        readonly property real stitch: Ui.sp(18)
        readonly property size size: Qt.size(width, height)
        readonly property size lap: Qt.size(Ui.sp(62), Ui.sp(900))
        property Image source: Picture { source: "qrc:/App/resources/themes/scrapbook/cloth.webp"; mipmap: true }
        anchors.fill: parent
        fragmentShader: "qrc:/App/src/ui/shaders/scrapcloth.frag.qsb"
    }
}
