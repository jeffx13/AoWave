import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    property real since: 9
    readonly property int place: control.place ?? 0
    readonly property real fit: Math.min(1, (control.spare + Ui.sp(8)) / Ui.sp(290))
    onPlaceChanged: if (visible) growing.restart()
    onVisibleChanged: if (visible) growing.restart()
    onSinceChanged: if (!plant.running) plant.repaint()
    NumberAnimation { id: growing; target: look; property: "since"; from: 0; to: 1.2; duration: Theme.dur(1200); onFinished: look.since = 9 }
    Stage {
        id: plant
        visible: look.fit > 0.3
        anchors.bottom: parent.bottom
        transformOrigin: Item.BottomLeft
        scale: look.fit
        x: -Ui.sp(Theme.look.lead)
        width: Ui.sp(262)
        height: Math.min(parent.height, Ui.sp(290))
        folder: "ink"
        fps: 20
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion
        still: 2
        onPaint: t => {
            const c = Scenes.canvas(plant, t, Theme.night, App.settings.uiScale, look.since, null)
            Scenes.plant(c, look.place)
        }
        Connections {
            target: Theme
            function onNightChanged() { plant.repaint() }
        }
    }
    Rectangle {
        anchors { left: plant.left; top: plant.top; bottom: plant.bottom }
        width: Ui.sp(18)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: look.pal.paper }
            GradientStop { position: 1; color: Qt.alpha(look.pal.paper, 0) }
        }
    }
}
