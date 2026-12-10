import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    inset: meeting.visible ? meeting.width : 0
    Rectangle { anchors.fill: parent; color: look.pal.card; border { width: 1.5; color: look.pal.key } }
    Item {
        id: meeting
        visible: look.width > Ui.sp(880)
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 1.5 }
        width: Ui.sp(400)
        clip: true
        Stage {
            id: sea
            anchors.fill: parent
            folder: "wave"
            running: visible && look.visible && Theme.alive && !Theme.reduceMotion
            still: 3
            property real run: 0
            property real last: -1
            onPaint: t => {
                if (last >= 0) run += Math.min(0.1, Math.max(0, t - last)) * (look.control.busy === true ? 2.5 : 1)
                last = t
                Scenes.pair(sea, running ? run : t, Theme.night)
            }
            Connections {
                target: Theme
                function onNightChanged() { sea.repaint() }
            }
        }
        Rectangle { width: 1.5; height: parent.height; color: look.pal.key }
    }
}
