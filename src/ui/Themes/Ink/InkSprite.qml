import QtQuick
import App

ShaderEffect {
    id: sprite
    property string name
    property real appear: 1
    property real solid: 0
    property real wave: 0
    property real phase: 0
    property real waves: 1
    property real head: 1
    property point origin: Qt.point(0.5, 0.5)
    property rect from: Qt.rect(0, 0, 1, 1)
    readonly property vector4d box: Qt.vector4d(from.x, from.y, from.width, from.height)
    property color ink: Theme.night ? "#e8e3d7" : "#101014"
    property color paper: Theme.pal.paper
    readonly property real aspect: pic.implicitWidth > 0 ? pic.implicitHeight / pic.implicitWidth * from.height / from.width : 1
    property Image pic: Picture {
        source: "qrc:/App/resources/themes/ink/" + sprite.name + ".webp"
        asynchronous: true
        mipmap: true
    }
    visible: pic.status === Image.Ready
    height: width * aspect
    fragmentShader: "qrc:/App/src/ui/shaders/ink_sprite.frag.qsb"
}
