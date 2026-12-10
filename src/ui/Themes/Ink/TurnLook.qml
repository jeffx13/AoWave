import QtQuick
import App

Skin {
    id: look
    required property PageTurn control
    ready: strokes.status === Image.Ready
    room: held
    Item { id: held; visible: false }
    ShaderEffect {
        anchors { fill: parent; leftMargin: -Ui.sp(Theme.look.lead) }
        property var old: look.control.still
        property real edge: Ui.sp(Theme.look.lead) / Math.max(1, width)
        property Image frames: Picture { id: strokes; source: "qrc:/App/resources/themes/ink/turn.webp" }
        property real at: Math.min(1, look.control.k)
        property real back: look.control.back ? 1 : 0
        property color ink: Theme.night ? "#040405" : "#101216"
        fragmentShader: "qrc:/App/src/ui/shaders/ink_turn.frag.qsb"
    }
}
