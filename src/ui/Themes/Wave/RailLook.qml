import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    Stage {
        id: surf
        // sinks as far as the list needs its room
        readonly property real sunk: Math.max(0, Ui.sp(60) - look.control.spare)
        visible: sunk < Ui.sp(60)
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: -sunk }
        height: Math.min(parent.height, Ui.sp(220))
        folder: "wave"
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion
        fps: 20
        still: 2
        onPaint: t => Scenes.rail(surf, t, Theme.night)
        Connections {
            target: Theme
            function onNightChanged() { surf.repaint() }
        }
    }
    Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 1.5; color: look.pal.key }
}
