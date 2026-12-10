import QtQuick
import App

Item {
    id: stroke
    // line or mark
    property string shape: "line"
    property color ink: Theme.pal.chosen
    property real shown: 1
    property int pace: 160
    Behavior on shown { NumberAnimation { duration: Theme.dur(stroke.pace); easing.type: Easing.OutCubic } }
    Item {
        width: Math.ceil(parent.width * stroke.shown)
        height: parent.height
        clip: stroke.shown < 1
        ShaderEffect {
            readonly property color ink: stroke.ink
            property Image shape: Picture { source: "qrc:/App/resources/themes/scrapbook/" + stroke.shape + ".webp"; mipmap: true }
            width: stroke.width
            height: parent.height
            fragmentShader: "qrc:/App/src/ui/shaders/scrapmark.frag.qsb"
        }
    }
}
