import QtQuick
import App

// rim is the size its ends keep, run from 0 to 1 lets it come in from the left
ShaderEffect {
    id: stroke
    property string name: "full"
    property color ink: Theme.textPrimary
    property real rim: 0
    // the size the right end keeps, where it differs from rim
    property real tip: rim
    property real run: 1
    // how much of the picture shows, from its left
    property real part: 1
    // each picture's ends as shares of it, left, top, right, bottom
    readonly property var ends: ({ full: [0.219, 0, 0.219, 0], stroke: [0.185, 0, 0.185, 0], frame: [0.1, 0.333, 0.1, 0.333], box: [0.0917, 0.157, 0.0917, 0.157],
                                   square: [0.167, 0.167, 0.167, 0.167], panel: [0.144, 0, 0.144, 0], cover: [0.2, 0.2, 0.2, 0.2], bar: [0.04, 0, 0.22, 0],
                                   "stroke-4": [0.069, 0, 0.492, 0] })
    readonly property var own: rim > 0 ? ends[name] ?? ends[name.split("-")[0]] : [0, 0, 0, 0]
    readonly property real across: Math.min(1, width / (rim + tip))
    readonly property real along: Math.min(1, height / (2 * rim))
    readonly property vector4d cut: Qt.vector4d(own[0], own[1], own[2], own[3])
    readonly property vector4d rims: rim > 0 && width > 0 && height > 0
                                     ? Qt.vector4d(rim * across / width, own[1] > 0 ? rim * along / height : 0, tip * across / width, own[3] > 0 ? rim * along / height : 0)
                                     : Qt.vector4d(0, 0, 0, 0)
    readonly property size size: Qt.size(shape.implicitWidth, shape.implicitHeight)
    property Image shape: Picture {
        source: "qrc:/App/resources/themes/ink/" + stroke.name + ".webp"
        asynchronous: true
        mipmap: true
    }
    fragmentShader: "qrc:/App/src/ui/shaders/ink_stroke.frag.qsb"
}
