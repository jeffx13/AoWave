pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    Component.onCompleted: Secrets.find(control.secret)
    Loader {
        anchors.fill: parent
        active: look.control.secret === "w-wave"
        sourceComponent: Stage {
            id: sea
            property real from: -1
            folder: "wave"
            running: true
            onPaint: t => {
                if (from < 0) from = t
                Scenes.hidden(sea, t - from)
                if (t - from > 6) Qt.callLater(look.control.end)
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: look.control.secret === "w-bottle"
        sourceComponent: Bottle { onGone: look.control.end() }
    }
}
