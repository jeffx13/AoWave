pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property real picture: Math.min(control.wide ? 178 : 252, control.space * 0.3)
    frame: SlipFrame { width: look.control.wide ? 640 : 520; left: 18; top: look.picture + 16; right: 18; bottom: 14; slip: true }
    Mount {
        anchors.fill: parent
        picture: Ui.sp(look.picture)
        Stage {
            id: storm
            anchors.fill: parent
            folder: "wave"
            running: look.control.visible && Theme.alive && !Theme.reduceMotion
            still: 1.2
            onPaint: t => Scenes.failure(storm, t)
        }
    }
}
