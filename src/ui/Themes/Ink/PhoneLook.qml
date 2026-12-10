pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool talking: control.busy === true
    inset: pond.visible ? pond.width : 0
    tall: Ui.sp(190)
    InkStroke {
        anchors { fill: parent; leftMargin: -Ui.sp(11); rightMargin: -Ui.sp(11); topMargin: -Ui.sp(9); bottomMargin: -Ui.sp(9) }
        name: "box-1"
        rim: Ui.sp(30)
        ink: look.pal.text
        opacity: 0.9
    }
    Stage {
        id: pond
        property real turned: 0
        property real last: -1
        visible: look.width > Ui.sp(880)
        anchors { right: parent.right; rightMargin: Ui.sp(14); verticalCenter: parent.verticalCenter }
        width: Ui.sp(420)
        height: Ui.sp(174)
        folder: "ink"
        fps: 40
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion
        still: 3
        onPaint: t => {
            if (last >= 0) turned += Math.min(0.1, Math.max(0, t - last)) * (look.talking ? 1.9 : 0.55)
            last = t
            Scenes.pair(Scenes.canvas(pond, t, Theme.night, App.settings.uiScale, 9, null), turned)
        }
        Connections {
            target: Theme
            function onNightChanged() { pond.repaint() }
        }
    }
}
