import QtQuick
import App

Item {
    id: poster
    property url source
    // with both, a larger copy of the poster is looked for and taken once it is there
    property string link: ""
    property string title: ""
    property real boxWide: 10000
    property real boxHigh: 10000
    property real rim: 2
    property int decode: 600

    property int found: 0
    readonly property string large: { void found; return link !== "" ? App.keepsakes.poster(link, title) : "" }
    property bool retrying: false
    readonly property bool ready: art.status === Image.Ready
    readonly property real shape: ready && art.implicitWidth > 0 ? art.implicitHeight / art.implicitWidth : 1.42
    implicitWidth: Math.max(0, Math.round(Math.min(boxWide, boxHigh / shape, ready && art.implicitWidth > 0 ? art.implicitWidth : boxWide)))
    implicitHeight: Math.round(implicitWidth * shape)
    width: implicitWidth
    height: implicitHeight

    Rectangle { anchors { fill: parent; margins: -poster.rim } color: "#1b1718"; antialiasing: true }
    Rectangle {
        anchors.fill: parent
        visible: !poster.ready
        color: "#ebe3d5"
        MangaSketch { anchors { fill: parent; margins: Ui.sp(4) } kind: 1 }
    }
    Picture {
        id: art
        anchors.fill: parent
        source: poster.retrying ? "" : poster.large !== "" ? poster.large : poster.source
        sourceSize.width: poster.decode
        asynchronous: true
        mipmap: true
    }
    Connections {
        target: App.keepsakes
        enabled: poster.link !== ""
        function onPosterFound(link) { if (link === poster.link) ++poster.found }
    }
    // one refused before a clearance is asked for again
    Connections {
        target: Clearances
        function onCountChanged() { if (art.status === Image.Error || art.status === Image.Loading) poster.retrying = true }
    }
    Timer { interval: 1; running: poster.retrying; onTriggered: poster.retrying = false }
}
