import QtQuick
import App

Skin {
    id: look
    // control has the card's picture and k, 0 there and 1 gone
    required property var control
    // one for all that go together
    Component.onCompleted: if (control.index === 0) Sounds.play(control.back ? "brush" : "splash", 1.1, 0.5)
    ShaderEffectSource { id: taken; sourceItem: look.control.picture; hideSource: true; visible: false }
    ShaderEffect {
        width: parent.width
        height: parent.height * below
        property var pic: taken
        property real k: look.control.k
        property real back: look.control.back ? 1 : 0
        property real below: 1.35
        property real night: Theme.night ? 1 : 0
        fragmentShader: "qrc:/App/src/ui/shaders/ink_washed.frag.qsb"
    }
}
