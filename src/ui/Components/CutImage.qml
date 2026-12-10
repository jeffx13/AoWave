import QtQuick
import App

ShaderEffect {
    id: effect
    property Image source
    property var way: ({})
    property bool whole: false
    property real grey: 0
    // at and under drive a seeping cut, where colour soaks into grey from the pointer
    property bool under: false
    property point at
    property real seep: way.seep && under && grey > 0 ? 1 : 0
    Behavior on seep { NumberAnimation { duration: Theme.dur(effect.under ? 520 : 900); easing.type: effect.under ? Easing.OutCubic : Easing.InOutQuad } }
    property point spot
    // keeps the last spot, so colour dries back to where it came from
    Binding on spot { when: effect.under && effect.width > 0 && effect.height > 0; value: Qt.point(effect.at.x / effect.width, effect.at.y / effect.height); restoreMode: Binding.RestoreNone }
    readonly property real shaped: height > 0 ? width / height : 1
    property real run: 1
    // the address as of when the way came, since an old way is still here while the theme changes
    property string shape: ""
    onWayChanged: shape = way?.shape ? Theme.art(way.shape + ".webp") : ""
    property Image mask: Picture {
        source: effect.shape
        asynchronous: true
        mipmap: true
    }
    readonly property real wide: source && source.implicitWidth > 0 && height > 0 ? source.implicitHeight / source.implicitWidth * width / height : 1
    readonly property size crop: whole ? Qt.size(Math.max(1, wide), Math.max(1, 1 / wide)) : Qt.size(Math.min(1, wide), Math.min(1, 1 / wide))
    readonly property point from: Qt.point((1 - crop.width) / 2, (1 - crop.height) * (whole ? 0.5 : way.top ?? 0.5))
    readonly property point cut: Qt.point(way.cut ?? 0, way.cut ?? 0)
    readonly property point rim: way.cut > 0 && width > 0 && height > 0 ? Qt.point(Math.min(0.3, Ui.sp(way.rim) / width), Math.min(0.3, Ui.sp(way.rim) / height)) : Qt.point(0, 0)
    visible: !!source && source.status === Image.Ready && mask.status === Image.Ready
    fragmentShader: "qrc:/App/src/ui/shaders/cut.frag.qsb"
}
