pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property PickTonight control
    readonly property var shows: control.shows
    property int spread: 0
    property real t: 0
    property bool turning: false
    // turns left once it has been stopped, -1 while it whirls
    property int left_: -1
    property bool landed: false
    property int stopAt: -1
    property int wanted: 0
    readonly property var slowing: [95, 115, 150, 200, 280, 380]

    function at(m) {
        if (shows.length === 0) return ({ title: "", cover: "" })
        return shows[stopAt >= 0 && m >= stopAt ? wanted : m % shows.length]
    }
    function begin() {
        flip.stop()
        whirring.stop()
        landed = false
        left_ = -1
        stopAt = -1
        spread = Math.floor(Math.random() * Math.max(1, shows.length))
        if (shows.length === 0) return
        wanted = Math.floor(Math.random() * shows.length)
        if (Theme.reduceMotion) {
            stopAt = 0
            spread = 0
            land()
            return
        }
        Sounds.play("whirl")
        whirring.restart()
        limit.restart()
        turn(70)
    }
    function turn(long) {
        turning = true
        flip.duration = long
        flip.restart()
    }
    function stop() {
        if (landed || left_ >= 0) return
        limit.stop()
        whirring.stop()
        left_ = slowing.length
        stopAt = spread + 1 + slowing.length
    }
    function land() {
        flip.stop()
        whirring.stop()
        limit.stop()
        turning = false
        if (stopAt < 0) stopAt = spread
        spread = Math.max(spread, stopAt)
        landed = true
        left_ = 0
        control.choose(wanted)
        Sounds.play("smash", 1.2, 0.7)
        cry.shout()
        slam.restart()
        Secrets.find("m-splash")
    }
    NumberAnimation {
        id: flip
        target: look
        property: "t"
        from: 0
        to: 1
        onFinished: {
            look.spread++
            look.turning = false
            if (look.left_ < 0) return look.turn(70)
            if (look.left_ === 0) return look.land()
            Sounds.play("page", 1.3 - look.left_ * 0.06)
            look.turn(look.slowing[look.slowing.length - look.left_--])
        }
    }
    Timer { id: whirring; interval: 800; repeat: true; onTriggered: Sounds.play("whirl") }
    Timer { id: limit; interval: 7000; onTriggered: look.stop() }

    Component.onCompleted: begin()
    Connections {
        target: look.control
        function onBegan() { look.begin() }
        function onHurried() { if (look.left_ < 0 && !look.landed) look.stop(); else if (!look.landed) look.land() }
        function onOpenChanged() { if (!look.control.open) { flip.stop(); whirring.stop(); limit.stop() } }
    }
    // every cover at hand before the pages fly, as large as MangaPickPage asks for it
    Repeater {
        model: look.shows
        Item {
            id: kept
            required property var modelData
            Picture { source: kept.modelData.cover; sourceSize.width: 700; asynchronous: true; visible: false }
        }
    }

    Rectangle { anchors.fill: parent; color: "#e6121011" }
    MouseArea {
        anchors.fill: parent
        cursorShape: look.landed ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: look.stop()
        onWheel: {}
    }

    readonly property real k: Math.max(0.2, Math.min((width - 2 * Ui.sp(70)) / 1200, (height - Ui.barHeight - Ui.sp(50)) / 850))
    Item {
        id: book
        width: 1200
        height: 850
        scale: look.k
        x: (look.width - width) / 2
        y: Ui.barHeight + (look.height - Ui.barHeight - height) / 2

        Rectangle { x: 16; y: 22; width: 1200; height: 850; color: "#80000000" }
        Repeater {
            model: 9
            Rectangle {
                required property int index
                x: -3 * index - 3
                y: 3 * index + 3
                width: 1206 + 6 * index
                height: 846 - 6 * index
                z: -index - 1
                color: index % 2 ? "#1b1718" : "#e9e4da"
            }
        }
        MangaPickPage { verso: true; show: look.at(look.spread); number: 2 * look.spread % 400 + 2 }
        MangaPickPage { x: 600; show: look.at(look.turning ? look.spread + 1 : look.spread); number: 2 * (look.turning ? look.spread + 1 : look.spread) % 400 + 3; blank: look.landed }
        MangaPickPage { id: front; visible: false; show: look.at(look.spread); number: 2 * look.spread % 400 + 3 }
        MangaPickPage { id: back; visible: false; verso: true; show: look.at(look.spread + 1); number: 2 * (look.spread + 1) % 400 + 2 }
        // the pages stay with it between two turns, which follow each other fast
        MangaTurning { facing: look.landed ? null : front; behind: look.landed ? null : back; t: look.t; turns: look.turning }
        MangaFx {
            visible: !look.landed && look.left_ < 0
            anchors.fill: parent
            mode: 0
            from: Qt.point(width / 2, height / 2)
            to: Qt.point(width * 0.5, height * 0.52)
            ink: "#1b1718"
            seed: look.spread % 7
            opacity: 0.5
        }
        MangaFx {
            visible: look.landed
            x: 606
            y: 6
            width: 588
            height: 838
            mode: 0
            from: Qt.point(width / 2, height / 2)
            to: Qt.point(width * 0.56, height * 0.4)
            ink: "#1b1718"
            seed: 6
            opacity: 0.55
        }
        ParallelAnimation {
            id: slam
            NumberAnimation { target: book; property: "scale"; from: look.k * 1.08; to: look.k; duration: Theme.dur(200); easing { type: Easing.OutBack; overshoot: 2 } }
        }
    }
    Item {
        Place.slip: true
        visible: look.landed
        x: look.width / 2 + 300 * look.k - width / 2
        y: book.y + 425 - height / 2
        width: drawn.width + Ui.sp(34)
        height: drawn.height + Ui.sp(34)
        scale: Math.min(1, 560 * look.k / width)
        Rectangle { x: Ui.sp(8); y: Ui.sp(9); width: parent.width; height: parent.height; color: "#73000000" }
        Rectangle { anchors.fill: parent; color: "#fffdf8"; border { width: 3; color: "#1b1718" } }
        MouseArea { anchors.fill: parent }
        PickedShow {
            id: drawn
            anchors.centerIn: parent
            pick: look.control
            ink: "#1b1718"
            soft: "#463d3f"
        }
    }
    MangaCry { id: cry; x: look.width / 2 - 300 * look.k; y: book.y + 425 - 300 * look.k; text: "決定!"; size: 56 }
}
