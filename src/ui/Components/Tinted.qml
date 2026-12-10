import QtQuick
import App

ShaderEffect {
    property alias source: picture.source
    property color ink: Theme.textPrimary
    property Image shape: Picture {
        id: picture
        asynchronous: true
        mipmap: true
    }
    implicitWidth: picture.implicitWidth
    implicitHeight: picture.implicitHeight
    fragmentShader: "qrc:/App/src/ui/shaders/tint.frag.qsb"
}
