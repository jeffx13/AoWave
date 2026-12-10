import QtQuick
import App

Skin {
    id: look
    required property PageTurn control
    ready: grain.status === Image.Ready
    room: held
    Item { id: held; visible: false }
    ShaderEffect {
        readonly property var old: look.control.still
        property Image paper: Picture { id: grain; source: "qrc:/App/resources/themes/scrapbook/" + (Theme.night ? "black" : "paper") + ".webp"; mipmap: true }
        readonly property real back: look.control.back ? 1 : 0
        readonly property size size: Qt.size(width, height)
        readonly property real unit: Ui.sp(100) / 100
        // fold is its direction in x, y and its distance off the corner
        readonly property vector3d fold: {
            const u = Math.min(1, look.control.k), v = look.control.back ? 1 - u : u
            const e = v < 0.5 ? 2 * v * v : 1 - 2 * (1 - v) * (1 - v)
            const f = 0.92 * Math.pow(1 - e, 1.25), c = Math.cos(f), s = Math.sin(f)
            const far = width * c + height * s
            return Qt.vector3d(c, s, far + (-30 * unit - far) * e)
        }
        anchors.fill: parent
        fragmentShader: "qrc:/App/src/ui/shaders/scrapturn.frag.qsb"
    }
}
