import QtQuick
import App

ShaderEffect {
    id: creature
    property string picture
    // body is the head, for a bird its breast, in shares of the picture
    property point body: Qt.point(0, 0.5)
    property bool flies: false
    property real reach: 0.5
    // beats a second
    property real pace: 1
    property real beat: 0
    property color tone: "transparent"
    property real bird: flies ? 1 : 0
    property size area: Qt.size(width, height)
    property Image source: Picture { source: "qrc:/App/resources/themes/wave/" + creature.picture + ".webp"; mipmap: true }
    height: source.sourceSize.width > 0 ? width * source.sourceSize.height / source.sourceSize.width : width
    mesh: GridMesh { resolution: Qt.size(20, 10) }
    vertexShader: "qrc:/App/src/ui/shaders/wave_creature.vert.qsb"
    fragmentShader: "qrc:/App/src/ui/shaders/wave_creature.frag.qsb"
    NumberAnimation on beat { running: creature.visible && Theme.alive && !Theme.reduceMotion; from: 0; to: Math.PI * 2; duration: 1000 / creature.pace; loops: Animation.Infinite } // uilint: ok it lives some seconds
}
