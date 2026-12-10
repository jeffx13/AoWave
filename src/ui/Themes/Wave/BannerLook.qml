pragma ComponentBehavior: Bound
import QtQuick
import App
import "../scene.js" as Scene
import "scenes.js" as Scenes

Skin {
    id: look
    required property PageTop control
    readonly property string scene: control.scene
    foot: Ui.sp(46)

    property real flurry: 0
    Connections {
        target: Ui
        enabled: look.visible && !look.control.stuck
        function onVisit() {
            const luck = Math.random()
            if (World.season !== "summer" && luck < 0.25) shower.restart()
            else if (luck < 0.5) cranes.fly()
            else passing.pass(passing.fitting())
        }
    }
    Connections {
        target: Theme.look
        ignoreUnknownSignals: true
        enabled: look.visible && !look.control.stuck
        function onFished() { passing.pass("carp") }
    }
    SequentialAnimation {
        id: shower
        NumberAnimation { target: look; property: "flurry"; from: 0; to: 1; duration: 4000 } // uilint: ok weather, only while Theme.alive
        PauseAnimation { duration: 16000 }
        NumberAnimation { target: look; property: "flurry"; to: 0; duration: 5000 } // uilint: ok weather
    }

    readonly property var light: Scenes.light({ sun: World.sun, rising: World.rising, moon: World.moon, weather: World.weather, fall: World.fall, wind: World.wind, feast: World.feast },
                                              { swell: Ui.swell, trouble: Ui.trouble, joy: Ui.joy }, Theme.night)
    onLightChanged: painting.repaint()

    readonly property bool falls: ["rain", "storm", "snow", "fog"].includes(World.weather) || ["christmas", "solstice"].includes(World.feast)
    readonly property bool restless: scene === "browse"
    property real clock: 6.35
    property real last: -1
    property real life: 0
    NumberAnimation { id: calm; target: look; property: "life"; from: 1; to: 0; duration: 6000 } // uilint: ok water that comes to rest
    function stir() { if (!restless && !folding && Theme.alive && !Theme.reduceMotion) calm.restart() }
    Connections { target: Ui; enabled: look.visible; function onScrolledChanged() { look.stir() } }
    HoverHandler { onPointChanged: look.stir() }

    readonly property bool folding: scene === "details"
    Loader {
        anchors.fill: parent
        active: look.folding
        sourceComponent: FoldingScreen { picture: look.control.picture; scenes: look.control.staged ? look.control.scenes : []; show: App.show.link }
    }
    Item {
        visible: !look.folding
        anchors.fill: parent
        Stage {
            id: painting
            anchors.fill: parent
            folder: "wave"
            running: visible && look.visible && Theme.alive && !Theme.reduceMotion && (look.restless || calm.running || look.falls || look.flurry > 0 || Ui.trouble > 0)
            still: 6.35
            onPaint: t => {
                const scene = look.scene
                if (look.last >= 0 && t > look.last) look.clock += Math.min(0.1, t - look.last) * Math.max(Math.min(1, look.life * 2.5), look.flurry > 0 || Ui.trouble > 0 ? 1 : 0)
                look.last = t
                if (scene === "browse") Scenes.strip(painting, t, look.light)
                else if (scene === "library") Scenes.library(painting, look.clock, look.light, t)
                else if (scene === "history") Scenes.history(painting, look.clock, look.light, t)
                else if (scene === "statistics") Scenes.statistics(painting, look.clock, look.light, t)
                else Scenes.settings(painting, look.clock, look.light, t)
                if (look.flurry > 0) Scene.season(painting, t, World.season, look.flurry)
            }
            Connections {
                target: look
                function onSceneChanged() { painting.repaint() }
            }
        }
        Loader {
            active: look.scene === "library" && !look.control.stuck && painting.ready
            sourceComponent: MouseArea {
                id: boat
                readonly property rect place: { void painting.width; void painting.height; return Scenes.boatOn(painting) }
                x: painting.x + place.x
                y: painting.y + place.y
                width: place.width
                height: place.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Ui.pickTonight()
                Tip { visible: boat.containsMouse; text: qsTr("What shall I watch?") }
            }
        }
        MouseArea {
            id: moon
            readonly property var spot: Scenes.moonOn(look.scene, painting.width, painting.height, look.light)
            readonly property real r: spot?.[2] ?? 0
            visible: spot !== null && !look.control.stuck
            x: painting.x + (spot?.[0] ?? 0) - r
            y: painting.y + (spot?.[1] ?? 0) - r
            width: 2 * r
            height: width
            cursorShape: Qt.PointingHandCursor
            onClicked: { hop.restart(); Sounds.play("chime", 1.5, 0.35); Secrets.find("w-rabbit") }
            Tinted {
                id: rabbit
                property real up: 0
                source: "qrc:/App/resources/themes/wave/rabbit-1.webp"
                ink: "#a08c62"
                opacity: 0
                visible: opacity > 0
                anchors.horizontalCenter: parent.horizontalCenter
                width: moon.r * 1.15
                height: width * 0.72
                y: moon.r * 1.62 - height - up
            }
            SequentialAnimation {
                id: hop
                NumberAnimation { target: rabbit; property: "opacity"; to: 1; duration: Theme.dur(240) }
                SequentialAnimation {
                    loops: 3
                    NumberAnimation { target: rabbit; property: "up"; to: moon.r * 0.34; duration: 210; easing.type: Easing.OutQuad } // uilint: ok a hop
                    NumberAnimation { target: rabbit; property: "up"; to: 0; duration: 190; easing.type: Easing.InQuad } // uilint: ok a hop
                    PauseAnimation { duration: 260 }
                }
                PauseAnimation { duration: 1600 }
                NumberAnimation { target: rabbit; property: "opacity"; to: 0; duration: Theme.dur(500) }
            }
        }
        Repeater {
            model: World.feast === "midautumn" && !look.control.stuck && look.scene !== "browse" ? 2 : 0
            Picture {
                required property int index
                source: "qrc:/App/resources/themes/wave/rabbit-" + (index + 1) + ".webp"
                mipmap: true
                height: look.height * (index ? 0.46 : 0.34)
                width: height * sourceSize.width / Math.max(1, sourceSize.height)
                x: look.width * 0.60 + (index ? height * 0.72 : 0)
                y: look.height * 0.90 - height
            }
        }
        Rectangle {
            visible: look.control.stuck && look.scene === "browse"
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: look.foot
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#eb123056" }
                GradientStop { position: 0.05; color: "#eb123056" }
                GradientStop { position: 0.14; color: "#00123056" }
                GradientStop { position: 0.83; color: "#00123056" }
                GradientStop { position: 0.91; color: "#eb123056" }
            }
        }
    }
    Slosh { anchors.fill: parent; peak: look.folding ? 0.34 : 0.56; here: look.visible && !look.control.stuck }
    Rectangle {
        visible: look.scene !== "browse" && opacity > 0
        opacity: look.control.stuck ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(140) } }
        y: parent.height - height
        width: parent.width
        height: look.foot
        color: look.pal.paper
        WavePaper { anchors.fill: parent }
    }
    Cranes { id: cranes; anchors.fill: parent }
    Passing { id: passing; anchors.fill: parent; visible: !look.control.stuck }
    TextMetrics { id: name; text: look.control.title; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.titleSize) } }
    Mist {
        visible: look.scene !== "browse" && look.scene !== "details" && !look.control.stuck
        anchors.fill: parent
        scene: look.scene
        low: look.scene === "settings" || look.scene === "logs"
        named: name.advanceWidth + Ui.sp(low ? Theme.look.pageTop.lowLeft : Theme.look.pageTop.left)
        tooled: look.scene === "settings" && look.control.sub === "data"
    }
    Rectangle {
        visible: !look.control.stuck && look.scene === "browse"
        y: parent.height - height
        width: parent.width
        height: 2
        color: look.pal.key
    }
    Swell {
        visible: look.control.stuck
        y: parent.height - height + 1
        width: parent.width
        height: Ui.sp(11)
        kind: 4
        period: Ui.sp(46)
        water: Theme.night ? "#cdbf9d" : "#fbf4e2"
        foam: "#14233b"
    }
}
