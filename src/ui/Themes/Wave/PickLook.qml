pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import App
import "../scene.js" as Scene
import "scenes.js" as Scenes

Skin {
    id: look
    required property PickTonight control
    // cast, wait, dip, land and hold, one after the other
    property string step: "cast"
    property real k: 0
    property real dipped: 0
    property int missed: 0
    property int thrown: 0
    property bool boot: false
    property string words: ""

    function cast() {
        ++thrown
        boot = false
        missed = 0
        words = qsTr("Click when the float goes under")
        step = "cast"
        if (Theme.reduceMotion) return strike()
        go.restart()
        Sounds.play("whoosh", 1.2, 0.35)
    }
    function lurk() {
        step = "wait"
        dipped = 0
        bite.interval = 900 + Math.random() * 3200
        bite.restart()
    }
    function strike() {
        bite.stop()
        slack.stop()
        boot = thrown > 1 && Math.random() < 0.14
        step = "land"
        control.choose(Math.floor(Math.random() * control.shows.length))
        land.restart()
        Sounds.play("splash", boot ? 0.8 : 1.1, 0.7)
    }
    function hit() {
        if (caught) return
        if (step === "dip" || missed > 2) return strike()
        if (step !== "wait") return
        ++missed
        words = missed > 1 ? qsTr("Patience") : qsTr("Too soon")
        twitch.restart()
        lurk()
    }
    Component.onCompleted: cast()
    Connections {
        target: look.control
        function onBegan() { look.cast() }
        function onHurried() { if (look.step !== "land" && look.step !== "hold") look.strike() }
    }
    NumberAnimation { id: go; target: look; property: "k"; from: 0; to: 1; duration: 760; easing.type: Easing.OutQuad; onFinished: { Sounds.play("drop", 1, 0.6); look.lurk() } } // uilint: ok a line that is thrown
    Timer { id: bite; onTriggered: { look.step = "dip"; dip.restart(); slack.restart(); Sounds.play("drop", 0.7, 0.7) } }
    NumberAnimation { id: dip; target: look; property: "dipped"; to: 1; duration: 130 } // uilint: ok a float that is pulled under
    Timer { id: slack; interval: 1050 + look.missed * 350; onTriggered: { ++look.missed; look.words = qsTr("It got away"); up.restart(); look.lurk() } }
    NumberAnimation { id: up; target: look; property: "dipped"; to: 0; duration: 420; easing.type: Easing.OutBack } // uilint: ok a float that comes up again
    SequentialAnimation {
        id: twitch
        NumberAnimation { target: look; property: "dipped"; to: -0.7; duration: 90 } // uilint: ok a float
        NumberAnimation { target: look; property: "dipped"; to: 0; duration: 380; easing.type: Easing.OutBounce } // uilint: ok a float
    }
    property real landed: 0
    NumberAnimation { id: land; target: look; property: "landed"; from: 0; to: 1; duration: Theme.reduceMotion ? 0 : 900; onFinished: { look.step = "hold"; if (look.boot) Secrets.find("w-boot") } } // uilint: ok a catch that is hauled in

    // where a point of the print, in its own 1500 by 986, lies
    readonly property var view: ({ x: 0.60, y: 0.60 })
    readonly property var on: { void width; void height; void scenery.ready; return Scene.at(scenery, "fisher", view) }
    function spot(x, y) { const p = scenery.pictureSize("fisher"); return p.width ? on(x / 1500 * p.width, y / 986 * p.height) : [0, 0] }
    readonly property var hand: { void on; return spot(914, 391) }
    readonly property var out: { void on; return spot(1296, 742) }
    readonly property real fx: hand[0] + (out[0] - hand[0]) * k
    readonly property real fy: hand[1] + (out[1] - hand[1]) * k - Math.sin(k * Math.PI) * height * 0.30

    Stage {
        id: scenery
        anchors.fill: parent
        folder: "wave"
        running: visible && Theme.alive && !Theme.reduceMotion
        still: 1
        onPaint: t => Scene.plate(scenery, "fisher", t, Object.assign({ run: 0.045, dark: Theme.night ? 0.75 : 0, glow: 0 }, look.view))
    }
    component Ring: Rectangle {
        id: circle
        x: look.out[0] - width / 2
        y: look.out[1] - height / 2 + Ui.sp(5)
        height: width
        radius: width / 2
        color: "transparent"
        transform: Scale { origin.y: circle.height / 2; yScale: 0.28 }
    }
    component Slip: Rectangle {
        color: "#f5fbf4e2"
        border { width: 1.5; color: "#14233b" }
        Rectangle { anchors { fill: parent; margins: 3.5 } color: "transparent"; border { width: 1; color: "#3d14233b" } }
    }
    MouseArea { anchors.fill: parent; cursorShape: look.step === "hold" ? Qt.ArrowCursor : Qt.PointingHandCursor; onPressed: look.hit() }

    readonly property real goal: Math.min(width - prize.width / 2 - Ui.sp(24), width * 0.77)
    readonly property real e: Scene.ease(landed)
    readonly property real cx: out[0] + (goal - out[0]) * e
    readonly property real cy: out[1] + (height * 0.60 - out[1]) * e - Math.sin(landed * Math.PI) * height * 0.24
    readonly property bool caught: step === "land" || step === "hold"

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.night ? "#d8c9a4" : "#14233b"
            strokeWidth: 1.8
            fillColor: "transparent"
            startX: look.hand[0]; startY: look.hand[1]
            PathQuad {
                readonly property real sag: look.step === "land" ? 0 : look.step === "dip" ? 6 : 34
                x: look.caught ? look.cx : look.fx
                y: look.caught ? look.cy - prize.height * prize.scale / 2 : look.fy
                controlX: (look.hand[0] + x) / 2
                controlY: (look.hand[1] + y) / 2 + Ui.sp(sag)
                Behavior on controlY { enabled: look.step !== "land"; NumberAnimation { duration: Theme.dur(120) } }
            }
        }
    }
    Repeater {
        model: look.caught || look.k < 1 ? 0 : 2
        Ring {
            required property int index
            property real r: 0
            NumberAnimation on r { from: 0; to: 1; duration: 2600; loops: Animation.Infinite; running: Theme.alive && !Theme.reduceMotion } // uilint: ok rings on water, for as long as one fishes
            readonly property real q: (r + index * 0.5) % 1
            width: Ui.sp(24 + (look.step === "dip" ? 190 : 90) * q)
            border { width: look.step === "dip" ? 4 : 2.4; color: "#fbf4e2" }
            opacity: (1 - q) * 0.9
        }
    }
    Item {
        visible: !look.caught
        x: look.fx - width / 2
        y: look.fy - height * 0.7 + look.dipped * height * 0.72 + (look.step === "wait" ? Math.sin(swell * 6.28) * Ui.sp(2) : 0)
        width: Ui.sp(26)
        height: Ui.sp(52)
        property real swell: 0
        NumberAnimation on swell { from: 0; to: 1; duration: 2100; loops: Animation.Infinite; running: Theme.alive && !Theme.reduceMotion } // uilint: ok a float on water, for as long as one fishes
        rotation: 9 + Math.sin(swell * 6.28 + 1) * 5
        Item {
            width: parent.width
            height: Math.max(0, parent.height * (1 - Math.max(0, look.dipped) * 0.72))
            clip: true
            Rectangle { x: parent.width / 2 - 1; width: 2; height: Ui.sp(18); color: "#14233b" }
            Rectangle {
                y: Ui.sp(14)
                width: Ui.sp(26)
                height: Ui.sp(38)
                radius: width / 2
                color: "#fbf4e2"
                border { width: 1.4; color: "#14233b" }
                Rectangle { x: 1.4; y: 1.4; width: parent.width - 2.8; height: parent.height * 0.52; topLeftRadius: width / 2; topRightRadius: width / 2; color: "#c4391f" }
            }
        }
    }
    Repeater {
        model: look.step === "land" ? 3 : 0
        Ring {
            required property int index
            readonly property real q: Math.max(0, look.landed * 1.25 - index * 0.2)
            width: Ui.sp(30 + 330 * q)
            border { width: Ui.sp(5 - index); color: "#fbf4e2" }
            opacity: q > 0 ? Math.min(1, (1 - Math.min(1, q)) * 2) : 0
        }
    }
    Stage {
        id: spray
        visible: look.step === "land"
        x: look.out[0] - width / 2
        y: look.out[1] - height + Ui.sp(10)
        width: Ui.sp(420)
        height: Ui.sp(300)
        folder: "wave"
        running: visible && Theme.alive
        fps: 60
        onPaint: Scenes.splash(spray, look.landed * 0.9, width / 2, Ui.sp(190))
    }

    Slip {
        id: prize
        visible: look.caught
        width: (look.boot ? old.width : drawn.width) + Ui.sp(44)
        height: (look.boot ? old.height : drawn.height) + Ui.sp(44)
        x: look.cx - width / 2
        y: look.cy - height / 2
        scale: 0.24 + 0.76 * look.e
        transformOrigin: Item.Center
        rotation: -38 * (1 - look.e) + sway
        property real sway: 0
        SequentialAnimation on sway {
            running: look.step === "hold" && Theme.alive && !Theme.reduceMotion
            NumberAnimation { to: 2.4; duration: 340; easing.type: Easing.OutSine } // uilint: ok a catch that swings out
            NumberAnimation { to: -1.8; duration: 520; easing.type: Easing.InOutSine } // uilint: ok a catch that swings out
            NumberAnimation { to: 1; duration: 520; easing.type: Easing.InOutSine } // uilint: ok a catch that swings out
            NumberAnimation { to: 0; duration: 520; easing.type: Easing.InOutSine } // uilint: ok a catch that swings out
        }
        PickedShow { id: drawn; visible: !look.boot; anchors.centerIn: parent; pick: look.control; ink: "#14233b"; soft: "#55606f" }
        Row {
            id: old
            visible: look.boot
            anchors.centerIn: parent
            spacing: Ui.sp(20)
            Picture { source: "qrc:/App/resources/themes/wave/boot.webp"; width: Ui.sp(210); fillMode: Image.PreserveAspectFit; mipmap: true }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Ui.sp(12)
                Text { text: qsTr("An old boot"); color: "#14233b"; font.pixelSize: Ui.tp(24) }
                AppButton { text: qsTr("Cast again"); onClicked: look.cast() }
            }
        }
    }
    Slip {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Ui.sp(30) }
        opacity: look.caught ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.dur(160) } }
        width: line.implicitWidth + Ui.sp(36)
        height: line.implicitHeight + Ui.sp(20)
        Text { id: line; anchors.centerIn: parent; text: look.words; color: "#14233b"; font.pixelSize: Ui.tp(17) }
    }
}
