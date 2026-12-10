pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: screen
    property url picture
    property var scenes: []
    property string show
    property real open: 0
    readonly property bool pictured: wide.status === Image.Ready
    readonly property bool staged: scenes.length === 6 && first.status === Image.Ready
    // which of four old painted screens stands in, always the same for a show
    readonly property int old: Array.from(show).reduce((sum, letter) => (sum * 31 + letter.charCodeAt(0)) % 9973, 7) % 4

    onShowChanged: unfold.restart()
    NumberAnimation { id: unfold; target: screen; property: "open"; from: Theme.reduceMotion ? 1 : 0; to: 1; duration: 850; easing.type: Easing.OutCubic } // uilint: ok it opens beside a page that is there at once
    Component.onCompleted: unfold.restart()

    Item {
        id: sheet
        anchors.fill: parent
        visible: false
        layer.enabled: true
        // stays beneath the show's own pictures, which come over it one by one
        Picture {
            anchors.fill: parent
            source: "qrc:/App/resources/themes/wave/screen-" + (screen.old + 1) + ".webp"
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        Row {
            // visible switched on inside a hidden item never reaches that item's layer
            opacity: screen.staged ? 1 : 0
            Repeater {
                model: screen.scenes
                delegate: Picture {
                    required property string modelData
                    width: sheet.width / 6
                    height: sheet.height
                    source: modelData
                    sourceSize.width: 640
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.dur(260) } }
                }
            }
        }
        Picture {
            id: wide
            anchors.fill: parent
            source: screen.picture
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 2880
            opacity: screen.pictured ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(260) } }
        }
    }
    Picture { id: first; visible: false; source: screen.scenes[0] ?? ""; sourceSize.width: 640; asynchronous: true }

    HoverHandler { id: hand }
    ShaderEffect {
        anchors.fill: parent
        property Item source: sheet
        property real open: screen.open
        property real dim: Theme.night ? 1 : 0
        property real bend: hand.hovered ? hand.point.position.x / width : bend
        property real force: hand.hovered && !Theme.reduceMotion ? 1 : 0
        property real unit: Ui.sp(100) / 100
        property size area: Qt.size(width, height)
        Behavior on force { NumberAnimation { duration: Theme.dur(420); easing.type: Easing.OutQuad } } // uilint: ok the leaves lean after the pointer
        fragmentShader: "qrc:/App/src/ui/shaders/wave_screen.frag.qsb"
    }
}
