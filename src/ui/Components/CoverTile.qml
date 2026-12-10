import QtQuick
import App

Rectangle {
    id: tile

    property url source
    property bool retrying: false

    radius: 6
    clip: true
    color: Theme.surfaceDeep

    Image {
        id: art
        anchors.fill: parent
        source: tile.retrying ? "" : tile.source
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize: Qt.size(width * 2, height * 2)
    }

    AppIcon {
        anchors.centerIn: parent
        visible: !tile.retrying && (art.status === Image.Error || art.status === Image.Null)
        name: "tv"
        size: Math.round(Math.min(tile.width, tile.height) * 0.4)
        color: Theme.textMuted
    }

    Connections {
        target: Clearances
        function onCountChanged() { if (art.status === Image.Error || art.status === Image.Loading) tile.retrying = true }
    }

    Timer {
        interval: 1
        running: tile.retrying
        onTriggered: tile.retrying = false
    }
}
