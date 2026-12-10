import QtQuick
import App

// the episode on its way, under the waiting mark
Rectangle {
    id: coming

    property alias text: line.text
    property real room: 0
    width: Math.min(room, Math.ceil(line.implicitWidth) + Ui.sp(20))
    height: line.implicitHeight + Ui.sp(8)
    radius: height / 2
    color: Theme.overlayScrimMid
    Text {
        id: line
        anchors.centerIn: parent
        width: Math.min(implicitWidth, coming.width - Ui.sp(20))
        color: Theme.onOverlay
        font.pixelSize: Ui.tp(Theme.captionSize)
        elide: Text.ElideRight
    }
}
