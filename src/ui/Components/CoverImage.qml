pragma ComponentBehavior: Bound
import QtQuick
import App

// a show's cover, whole, with round corners, which clip cannot cut
Item {
    id: cover

    property url source
    property real radius: 6
    property int decodeWidth: 360
    property bool retrying: false
    // the source last on screen, which stays there while it is decoded anew at another size
    property string had: ""
    readonly property bool redoing: had !== "" && had === String(source) && picture.status === Image.Loading
    readonly property bool ready: picture.status === Image.Ready || redoing
    readonly property bool loading: picture.status === Image.Loading && !redoing
    // one that was kept is ready at once, without a change of status
    readonly property url shown: picture.status === Image.Ready ? picture.source : ""
    onShownChanged: {
        if (String(shown) === "") return
        had = String(shown)
        CoverShelf.keep(shown, decodeWidth)
        // later, as its size follows its source
        Qt.callLater(noteShape)
    }
    function noteShape() {
        if (String(shown) !== "" && picture.implicitWidth > 0) Ui.coverShapes[String(shown)] = picture.implicitHeight / picture.implicitWidth
    }
    readonly property real shape: ready && picture.implicitWidth > 0 ? picture.implicitHeight / picture.implicitWidth : 0
    readonly property bool fills: shape <= 0 || width <= 0 || height <= 0 || Math.abs(shape / (height / width) - 1) < 0.08

    Skinned { anchors.fill: parent; active: !cover.ready || art.opacity < 1; part: "CoverEmpty"; control: cover }

    Item {
        id: art
        anchors.fill: parent
        opacity: cover.ready ? 1 : 0
        // a reused card never shows the picture it had before
        visible: cover.ready
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

        // round corners, and the blur a picture of another shape lies on
        Loader {
            id: ground
            anchors.fill: parent
            active: cover.ready && (!cover.fills || cover.radius > 0)
            sourceComponent: Item {
                Picture {
                    id: blur
                    visible: false
                    source: cover.fills ? "" : picture.source
                    sourceSize.width: 24
                    asynchronous: true
                }
                ShaderEffect {
                    property Image source: cover.fills ? picture : blur
                    property real radius: cover.radius
                    property size frame: Qt.size(width, height)
                    // how much of the blur's width and height covers the frame
                    property size crop: cover.fills ? Qt.size(1, 1) : Qt.size(Math.min(1, cover.shape * width / height), Math.min(1, height / width / cover.shape))
                    anchors.fill: parent
                    visible: cover.fills || blur.status === Image.Ready
                    opacity: cover.fills ? 1 : 0.45
                    fragmentShader: "qrc:/App/src/ui/shaders/cover.frag.qsb"
                }
            }
        }
        // stretched by its own size, as another fill mode would have it read anew
        Picture {
            id: picture
            anchors.centerIn: parent
            width: cover.fills ? parent.width : Math.min(parent.width, parent.height / cover.shape)
            height: cover.fills ? parent.height : Math.min(parent.height, parent.width * cover.shape)
            visible: !cover.fills || cover.radius <= 0
            source: cover.retrying ? "" : cover.source
            sourceSize.width: cover.decodeWidth
            asynchronous: true
            retainWhileLoading: true
        }
    }

    readonly property int cleared: Clearances.count
    onClearedChanged: {
        if (picture.status !== Image.Error && picture.status !== Image.Loading) return
        retrying = true
        Qt.callLater(again)
    }
    function again() { retrying = false }
}
