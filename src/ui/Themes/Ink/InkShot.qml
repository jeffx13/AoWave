pragma ComponentBehavior: Bound
import QtQuick
import App

ShaderEffect {
    id: shot
    property url address
    property var scenes: []
    // seconds since the page opened
    property real since: 99
    property real drawn: 0
    readonly property real run: Math.min(drawn, since / 0.34)
    NumberAnimation { id: stroke; target: shot; property: "drawn"; from: 0; to: 1; duration: Theme.dur(340) }
    onLoadedChanged: {
        stroke.stop()
        drawn = 0
        if (loaded) stroke.start()
    }
    readonly property bool missing: address.toString() === "" || one.status === Image.Error
    readonly property bool loaded: (scenes.length > 0 ? first.status : one.status) === Image.Ready && mask.status === Image.Ready
    property Item picture: scenes.length > 0 ? leaves : one
    // a size that followed the window's would load it anew with each step of a resize
    Picture { id: one; visible: false; source: shot.address; asynchronous: true; sourceSize.width: 2880 }
    Picture { id: first; visible: false; source: shot.scenes[0] ?? ""; asynchronous: true; sourceSize.width: 640 }
    Row {
        id: leaves
        visible: false
        layer.enabled: shot.scenes.length > 0
        width: shot.width
        height: shot.height
        spacing: Ui.sp(5)
        Repeater {
            model: shot.scenes
            delegate: Picture {
                required property string modelData
                width: (leaves.width - 5 * leaves.spacing) / 6
                height: leaves.height
                source: modelData
                sourceSize.width: 640
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
            }
        }
    }
    property Image mask: Picture { source: "qrc:/App/resources/themes/ink/stroke-banner.webp"; asynchronous: true; mipmap: true }
    readonly property real wide: scenes.length === 0 && one.implicitWidth > 0 && height > 0 ? one.implicitHeight / one.implicitWidth * width / height : 1
    readonly property size crop: Qt.size(Math.min(1, wide), Math.min(1, 1 / wide))
    readonly property point from: Qt.point((1 - crop.width) / 2, (1 - crop.height) * 0.24)
    // middle x, y and reach x, y of the bare spot, in shares of the stroke
    readonly property vector4d spot: Qt.vector4d(1 - Ui.sp(90) / width, 1, Ui.sp(350) / width, Ui.sp(200) / height)
    fragmentShader: "qrc:/App/src/ui/shaders/ink_shot.frag.qsb"
}
