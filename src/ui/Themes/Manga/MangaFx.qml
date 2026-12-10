import QtQuick

// focus lines (0), screentone (1) or a jagged burst (2), by the shader manga_fx
ShaderEffect {
    property real mode: 0
    property real seed: 1
    property size area: Qt.size(width, height)
    // middle and radii of lines and burst, or the empty and full points of the tone
    property point from: Qt.point(width / 2, height / 2)
    property point to: mode === 1 ? Qt.point(width / 2, 0) : Qt.point(width / 2, height / 2)
    property real pitch: 9
    property color ink: "#1b1718"
    property color paper: "#fffdf8"
    fragmentShader: "qrc:/App/src/ui/shaders/manga_fx.frag.qsb"
}
