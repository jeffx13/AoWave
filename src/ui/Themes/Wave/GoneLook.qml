import QtQuick

Skin {
    id: look
    // control has the card's picture and k, 0 there and 1 gone
    required property var control
    // one for all that go together
    Component.onCompleted: if (control.index === 0) Sounds.play(control.back ? "plunge" : "whirl", control.back ? 1.2 : 0.8, 0.45)
    ShaderEffect {
        anchors.centerIn: parent
        width: Math.hypot(look.width, look.height) + Ui.sp(14)
        height: width
        property Image source: look.control.picture
        property real k: look.control.k
        property size area: Qt.size(width, height)
        property size card: Qt.size(look.width, look.height)
        fragmentShader: "qrc:/App/src/ui/shaders/wave_gone.frag.qsb"
    }
}
