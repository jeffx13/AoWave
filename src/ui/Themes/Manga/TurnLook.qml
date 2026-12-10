import QtQuick
import App

Skin {
    id: look
    required property PageTurn control
    room: held
    Item { id: held; visible: false }
    ShaderEffectSource { id: coming; visible: false; anchors.fill: parent; sourceItem: look.control.going ? look.control.pages : null }
    ShaderEffect {
        readonly property var old: look.control.still
        readonly property var next: coming
        readonly property real t: look.control.k * 0.42
        readonly property real gutter: Ui.sp(5)
        readonly property size area: Qt.size(width, height)
        readonly property color paper: Theme.pal.paper
        readonly property color key: Theme.pal.key
        anchors.fill: parent
        fragmentShader: "qrc:/App/src/ui/shaders/manga_turn.frag.qsb"
    }
}
