import QtQuick
import App

Item {
    id: ribbon
    property color color: Theme.pal.primary
    width: Math.round(height * 0.57)
    ShaderEffect {
        readonly property size size: Qt.size(width, height)
        readonly property color ink: ribbon.color
        anchors { fill: parent; margins: -3 }
        fragmentShader: "qrc:/App/src/ui/shaders/scrapribbon.frag.qsb"
    }
}
