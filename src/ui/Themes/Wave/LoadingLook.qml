pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Waiting control
    Mount {
        anchors.fill: parent
        picture: parent.height
        Stage {
            id: sea
            property real from: -1
            anchors.fill: parent
            folder: "wave"
            running: look.control.visible && look.control.loading && !Theme.reduceMotion
            still: 2
            onRunningChanged: from = -1
            readonly property bool failed: look.control.failed
            onFailedChanged: repaint()
            onPaint: t => {
                if (from < 0) from = t
                if (failed) Scenes.failure(sea, t)
                else Scenes.loading(sea, t - from, Theme.night || look.control.film)
            }
        }
    }
}
