import QtQuick
import App

Item {
    id: poster
    property url source
    property real rim: 0
    property int decodeWidth: 360
    readonly property real shape: picture.shape || 1.42

    ScrapCut { visible: poster.rim > 0; anchors { fill: picture; margins: -poster.rim } color: "#fffdf6"; rest: [1, 2, 4, 10] }
    CoverImage {
        id: picture
        anchors.centerIn: parent
        width: Math.round(Math.min(poster.width - 2 * poster.rim, (poster.height - 2 * poster.rim) / poster.shape))
        height: Math.round(width * poster.shape)
        radius: 0
        decodeWidth: poster.decodeWidth
        source: poster.source
    }
}
