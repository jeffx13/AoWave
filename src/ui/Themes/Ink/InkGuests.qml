pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: guests
    property bool lively: false
    property real moonAt: 0.62
    readonly property string feast: World.feast
    clip: true

    property var visits: []
    function visitor() {
        if (visits.length === 0) {
            visits = ["frog", "donkey", "hare", "insects"].sort(() => Math.random() - 0.5)
            const fits = World.weather === "rain" || World.weather === "storm" ? "frog" : World.weather === "snow" || World.season === "winter" ? "donkey" : ""
            if (fits !== "") visits = [fits].concat(visits.filter(v => v !== fits))
        }
        const next = visits[0]
        visits = visits.slice(1)
        passer.start(next)
    }
    onLivelyChanged: if (!lively) passer.stop()
    Connections {
        target: Ui
        enabled: guests.lively
        function onVisit() { guests.visitor() }
    }

    Loader {
        active: ["midautumn", "lanterns", "halloween"].includes(guests.feast)
        x: parent.width * guests.moonAt
        y: Ui.sp(34)
        sourceComponent: Item {
            width: Math.min(Ui.sp(72), guests.height * 0.42)
            height: width
            Rectangle { anchors.fill: parent; anchors.margins: parent.width * 0.08; radius: width / 2; color: Theme.night ? "#ece7d6" : "#fbf7ec" }
            Tinted { anchors.fill: parent; source: "qrc:/App/resources/themes/ink/ring.webp"; ink: "#4a4a52"; opacity: 0.8 }
        }
    }
    SlowClock { id: drift; on: guests.lively && guests.feast === "spring" }
    Repeater {
        model: guests.feast === "spring" ? 14 : 0
        InkSprite {
            required property int index
            function rnd(n: int): real { const s = Math.sin((index + 1) * 127.1 + n * 311.7) * 43758.5453; return s - Math.floor(s) }
            readonly property real way: (rnd(1) + drift.time * (0.035 + rnd(2) * 0.03)) % 1
            width: Ui.sp(20 + rnd(3) * 16)
            x: rnd(4) * guests.width + Math.sin(drift.time * 0.7 + index) * Ui.sp(14) + way * Ui.sp(60)
            y: way * (guests.height + height) - height
            name: "magic-blossoms"
            // the two whole flowers of the sheet
            from: Qt.rect((index % 2) * 0.25, 0, 0.25, 1)
            solid: 0.35
            ink: "#a8202e"
            paper: "#f4a9ae"
            rotation: index * 47 + drift.time * 20
        }
    }
    Loader {
        anchors.fill: parent
        active: guests.lively && guests.feast === "newyear"
        sourceComponent: InkFireworks {
            id: fireworks
            Timer {
                interval: 9000
                running: true
                repeat: true
                triggeredOnStart: true
                onTriggered: fireworks.start()
            }
        }
    }
    InkVisitor { id: passer; anchors.fill: parent }
}
