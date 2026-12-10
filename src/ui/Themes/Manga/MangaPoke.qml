pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Item {
    id: tap
    objectName: "mangaPoke"
    required property ShowItem card
    // the card's paper, which is hidden while its likeness lies here
    required property Item sheet
    signal done()

    property int stage: 0
    property point spot
    readonly property real m: Ui.sp(18)
    parent: Overlay.overlay
    z: 1

    function at(x, y) {
        if (stage >= 4) return
        const from = card.mapToItem(parent, 0, 0)
        tap.x = from.x
        tap.y = from.y - (card.hovered ? Ui.sp(3) : 0)
        width = sheet.width
        height = sheet.height
        if (stage === 0) {
            spot = Qt.point(x, y)
            pieces.seed = 1 + Math.floor(Math.random() * 1000)
            pieces.build()
        }
        ++stage
        calm.stop()
        jolt.hard = Ui.sp(3 + 2 * stage)
        if (stage === 1) {
            first.visit(x, y, "!")
            Sounds.play("knock")
        } else if (stage === 2) {
            first.visit(x, y, "!?")
            Sounds.play("knock", 1.18)
        } else if (stage === 3) {
            first.gone()
            word.x = x
            word.y = y - Ui.sp(34)
            word.text = "ピキッ"
            word.shout()
            spread.restart()
            Sounds.play("knock", 0.82)
        } else {
            first.gone()
            word.x = width / 2
            word.y = height * 0.42
            word.text = "ガシャーン"
            word.shout()
            pieces.reach = 4 * width
            fall.restart()
            Sounds.play("smash")
            Secrets.find("m-crack")
        }
        jolt.restart()
        if (stage < 4) calm.restart()
    }
    function end() {
        fall.stop()
        spread.stop()
        stage = 0
        done()
    }

    Timer { id: calm; interval: 4000; onTriggered: tap.end() }
    Connections {
        target: Ui
        function onScrolledChanged() { tap.end() }
        function onPageChanged() { tap.end() }
    }

    ShaderEffectSource {
        id: likeness
        visible: false
        width: tap.width + 2 * tap.m
        height: tap.height + 2 * tap.m
        sourceItem: tap.stage > 0 ? tap.sheet : null
        sourceRect: Qt.rect(-tap.m, -tap.m, width, height)
        hideSource: tap.stage > 0
        mipmap: true
    }

    Item {
        visible: tap.stage === 4
        anchors.fill: parent
        opacity: Math.min(1, pieces.t * 3)
        Rectangle { anchors.fill: parent; color: Theme.pal.paper; border { width: 3; color: Theme.pal.key } }
        MangaFx { anchors { fill: parent; margins: 3 } mode: 0; from: Qt.point(width / 2, height / 2); to: Qt.point(width * 0.3, height * 0.24); ink: Theme.pal.key; opacity: 0.55; seed: 4 }
    }

    Item {
        id: shaken
        anchors.fill: parent
        MangaShards {
            id: pieces
            anchors.fill: parent
            source: likeness
            m: tap.m
            poke: tap.spot
        }
        NumberAnimation { id: spread; target: pieces; property: "reach"; from: 0; to: Math.hypot(tap.width, tap.height) * 0.72; duration: Theme.dur(220); easing.type: Easing.OutQuad }
    }
    SequentialAnimation {
        id: jolt
        property real hard: 6
        NumberAnimation { target: shaken; property: "x"; to: -jolt.hard; duration: Theme.dur(35) }
        NumberAnimation { target: shaken; property: "x"; to: jolt.hard; duration: Theme.dur(55) }
        NumberAnimation { target: shaken; property: "x"; to: -jolt.hard / 2; duration: Theme.dur(50) }
        NumberAnimation { target: shaken; property: "x"; to: 0; duration: Theme.dur(60) }
    }
    SequentialAnimation {
        id: fall
        NumberAnimation { target: pieces; property: "t"; from: 0; to: 1.1; duration: Theme.dur(1100) }
        PauseAnimation { duration: 2000 }
        NumberAnimation { target: pieces; property: "t"; to: 0; duration: Theme.dur(520); easing.type: Easing.OutCubic }
        NumberAnimation { target: pieces; property: "reach"; to: 0; duration: Theme.dur(200) }
        onFinished: tap.end()
    }

    Item {
        id: first
        property bool there: false
        property string text: ""
        visible: there
        width: Ui.sp(text.length > 1 ? 74 : 56)
        height: Ui.sp(text.length > 1 ? 68 : 52)
        function visit(px, py, words) {
            text = words
            there = true
            x = Math.max(-Ui.sp(8), Math.min(tap.width - width + Ui.sp(8), px - width / 2))
            y = py - height - Ui.sp(6)
            pop.restart()
        }
        function gone() { there = false }
        MangaBurst { anchors.fill: parent; width: parent.width; height: parent.height; text: first.text; size: 30; fill: "#ffe200"; ink: "#1b1718"; rays: 11 }
        NumberAnimation { id: pop; target: first; property: "scale"; from: 0.2; to: 1; duration: Theme.dur(170); easing { type: Easing.OutBack; overshoot: 2.4 } }
    }
    MangaCry { id: word; size: 34 }
}
