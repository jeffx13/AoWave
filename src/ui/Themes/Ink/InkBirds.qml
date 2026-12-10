pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: birds
    property bool busy: true
    property real since: 0
    Timer {
        interval: 24000
        running: birds.busy && World.feast === "halloween" && Theme.alive && !Theme.reduceMotion
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!passing.running) passing.start()
    }
    Connections {
        target: Ui
        enabled: birds.busy
        function onVisit() { if (!passing.running) passing.start() }
    }
    NumberAnimation { id: passing; target: birds; property: "since"; from: 0; to: 6.2; duration: 6200 } // uilint: ok birds, only while Theme.alive
    Loader {
        anchors.fill: parent
        active: passing.running
        sourceComponent: Stage {
            id: sky
            folder: "ink"
            running: true
            onPaint: t => Scenes.sparrows(Scenes.canvas(sky, t, Theme.night, App.settings.uiScale, birds.since, null))
        }
    }
}
