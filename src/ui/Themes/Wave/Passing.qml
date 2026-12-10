pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import App
import "scenes.js" as Scenes

Item {
    id: sky
    property string kind: ""
    property real k: 0
    property real side: 0.5
    readonly property bool busy: way.running
    readonly property real fit: Math.min(1, height / Ui.sp(210))
    readonly property var times: ({ gull: 9500, geese: 11000, swallow: 3400, bats: 8500, carp: 2300, fireflies: 14000 })
    function pass(what) {
        if (busy) return
        kind = what
        side = 0.2 + 0.6 * Math.random()
        way.duration = times[what]
        way.restart()
    }
    function fitting() {
        const night = Theme.night || World.sun < -4, season = World.season
        const all = ["carp"]
        if (World.feast === "halloween") all.push("bats", "bats", "bats")
        if (night) { if (season === "summer") all.push("fireflies"); if (season === "autumn") all.push("bats") }
        else all.push("gull")
        if (season === "autumn" || season === "winter") all.push("geese")
        else if (!night) all.push("swallow")
        const fresh = all.filter(each => each !== kind)
        return fresh[Math.floor(Math.random() * fresh.length)] ?? all[0]
    }
    NumberAnimation { id: way; target: sky; property: "k"; from: 0; to: 1; duration: 9000 } // uilint: ok a flight, only while Theme.alive

    component Flyer: Creature {
        property real late: 0
        property real high: 0.3
        property real climb: 0
        readonly property real u: Math.max(0, Math.min(1, sky.k * (1 + late) - late))
        flies: true
        x: sky.width - u * (sky.width + width)
        y: sky.height * (high - climb * u) + Math.sin(u * 9 + late * 20) * Ui.sp(22) - height / 2
        rotation: Math.cos(u * 9 + late * 20) * 4
        tone: Theme.night ? "#520e1c31" : "transparent"
    }
    Loader {
        active: sky.busy && sky.kind === "gull"
        sourceComponent: Flyer { picture: "gull"; width: Ui.sp(210) * sky.fit; body: Qt.point(0.42, 0.7); reach: 0.42; pace: 0.55; high: 0.30 + sky.side * 0.3; climb: 0.1 }
    }
    Loader {
        active: sky.busy && sky.kind === "geese"
        sourceComponent: Item {
            Flyer { picture: "geese"; width: Ui.sp(270) * sky.fit; body: Qt.point(0.30, 0.5); reach: 0.16; pace: 1.15; high: 0.52; climb: 0.32 }
            Flyer { picture: "geese"; width: Ui.sp(190) * sky.fit; body: Qt.point(0.30, 0.5); reach: 0.16; pace: 1.25; high: 0.74; climb: 0.34; late: 0.16 }
        }
    }
    Loader {
        active: sky.busy && sky.kind === "swallow"
        sourceComponent: Item {
            Flyer { picture: "swallow"; width: Ui.sp(120) * sky.fit; body: Qt.point(0.2, 0.6); reach: 0.20; pace: 3; high: 0.62; climb: 0.35 }
            Flyer { picture: "swallow"; width: Ui.sp(92) * sky.fit; body: Qt.point(0.2, 0.6); reach: 0.20; pace: 3.3; high: 0.44; climb: -0.18; late: 0.3 }
        }
    }
    Loader {
        active: sky.busy && sky.kind === "bats"
        sourceComponent: Item {
            Repeater {
                model: 5
                Flyer {
                    required property int index
                    picture: index % 2 ? "bat-far" : "bat-near"
                    width: Ui.sp(150 - index * 18) * sky.fit
                    body: Qt.point(0.5, 0.5)
                    reach: 0.55
                    pace: 2.6 + index * 0.3
                    high: 0.2 + (index * 0.37 % 0.6)
                    climb: 0.3 - index * 0.14
                    late: index * 0.13
                }
            }
        }
    }
    Loader {
        active: sky.busy && sky.kind === "carp"
        anchors.fill: parent
        sourceComponent: Item {
            id: pond
            readonly property real since: sky.k * 2.3
            readonly property real u: (since - 0.12) / 1.45
            readonly property real from: sky.width * sky.side
            readonly property real reach: Ui.sp(300) * sky.fit
            clip: true
            Component.onCompleted: Sounds.play("splash", 1.15, 0.45)
            onUChanged: if (u > 0.96 && !fell) { fell = true; Sounds.play("plunge", 1.1, 0.5) }
            property bool fell: false
            Creature {
                id: carp
                visible: pond.u > 0 && pond.u < 1
                picture: "carp"
                width: Ui.sp(150) * sky.fit
                body: Qt.point(0.6, 0.1)
                reach: 0.05
                pace: 2.4
                x: pond.from + pond.u * pond.reach - width / 2
                y: sky.height - Math.sin(pond.u * Math.PI) * Math.min(Ui.sp(330), sky.height * 0.72) - height * 0.35
                rotation: -26 + pond.u * 150
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onPressed: {
                        Sounds.play("chime", 1.5, 0.6)
                        Secrets.find("w-carp")
                    }
                }
            }
            Stage {
                id: foam
                folder: "wave"
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Math.min(Ui.sp(260), parent.height)
                running: true
                fps: 60
                onPaint: () => {
                    Scenes.splash(foam, pond.since, pond.from, Ui.sp(210) * sky.fit)
                    Scenes.splash(foam, pond.since - 1.42, pond.from + pond.reach, Ui.sp(260) * sky.fit)
                }
            }
        }
    }
    Loader {
        active: sky.busy && sky.kind === "fireflies"
        anchors.fill: parent
        opacity: Math.min(1, sky.k * 8, (1 - sky.k) * 8)
        sourceComponent: Item {
            Repeater {
                model: 22
                Shape {
                    id: fly
                    required property int index
                    readonly property real s: index * 1.7
                    readonly property real t: sky.k * 14
                    x: sky.width * ((index * 0.618) % 1) + Math.sin(t * 0.7 + s) * Ui.sp(60)
                    y: sky.height * (0.35 + 0.6 * ((index * 0.383) % 1)) + Math.cos(t * 0.9 + s * 1.3) * Ui.sp(44)
                    width: Ui.sp(54 + (index * 17) % 40)
                    height: width
                    opacity: 0.12 + 0.88 * Math.pow(Math.max(0, Math.sin(t * 1.1 + s)), 1.4)
                    ShapePath {
                        strokeWidth: -1
                        fillGradient: RadialGradient {
                            centerX: fly.width / 2; centerY: centerX; centerRadius: fly.width / 2; focalX: centerX; focalY: centerY
                            GradientStop { position: 0; color: "#c8e4ff7a" }
                            GradientStop { position: 0.25; color: "#6ad6f56a" }
                            GradientStop { position: 0.6; color: "#1ebfe85a" }
                            GradientStop { position: 1; color: "#00b0dc50" }
                        }
                        PathAngleArc { centerX: fly.width / 2; centerY: centerX; radiusX: fly.width / 2; radiusY: radiusX; sweepAngle: 360 }
                    }
                    Rectangle { anchors.centerIn: parent; width: Ui.sp(6); height: width; radius: width / 2; color: "#fbffd2" }
                }
            }
        }
    }
}
