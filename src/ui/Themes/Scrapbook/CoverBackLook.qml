import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ShowItem control
    readonly property real up: control.hovered && !control.selecting ? 1 : 0
    property real lift: up
    Behavior on lift { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    // the one at the head of the show's own page
    readonly property bool lead: !control.named && width > Ui.sp(150)
    readonly property real low: Theme.night ? control.foot.height : 0
    readonly property int seed: Scenes.pick(control.showTitle, 11)
    tilt: lead ? 0 : [-0.4, 0.3, 0, 0.45, -0.2, 0.15, -0.5, 0.25, 0.1, -0.3, 0.4][seed] + (seed % 2 ? 1.6 : -1.4) * high
    sink: -Ui.sp(12) * high
    property real high: 0
    property real asked: Date.now()
    readonly property bool waiting: control.waiting
    property bool hung: false
    readonly property bool there: lead || !waiting && !hung
    onWaitingChanged: {
        if (waiting) return asked = Date.now()
        if (Theme.reduceMotion || lead || !control.image.ready || Date.now() - asked < 300) return
        const now = Date.now(), at = Math.max(now, Math.min(now + 600, Scenes.kept.drop + 40))
        Scenes.kept.drop = at
        high = 1
        hung = true
        pause.duration = at - now
        fall.restart()
    }
    SequentialAnimation {
        id: fall
        PauseAnimation { id: pause }
        PropertyAction { target: look; property: "hung"; value: false }
        NumberAnimation { target: look; property: "high"; to: -0.08; duration: 115; easing.type: Easing.InQuad } // uilint: ok not under Reduce motion
        NumberAnimation { target: look; property: "high"; to: 0; duration: 45 } // uilint: ok not under Reduce motion
    }
    readonly property int unseen: control.unseen
    onUnseenChanged: if (App.library.busy && !Theme.reduceMotion && there) hop.restart()
    SequentialAnimation {
        id: hop
        NumberAnimation { target: look; property: "high"; to: 0.58; duration: 110; easing.type: Easing.OutQuad } // uilint: ok not under Reduce motion
        NumberAnimation { target: look; property: "high"; to: 0; duration: 140; easing.type: Easing.InQuad } // uilint: ok not under Reduce motion
    }
    rise: lead ? 0 : 7
    grow: lead ? 0 : 0.035
    Binding { target: look.control.image; property: "opacity"; value: 0; when: look.hung }
    Loader {
        anchors { fill: parent; margins: 1; bottomMargin: look.low + 1 }
        active: !look.there
        sourceComponent: ScrapCorners { size: Ui.sp(26) }
    }
    ScrapCut {
        visible: look.control.selected
        anchors { fill: parent; margins: -Ui.sp(5); bottomMargin: look.low - Ui.sp(5) }
        color: look.pal.primary
        rest: [0, 1, 5, 12]
    }
    ScrapCut {
        visible: look.there
        anchors { fill: parent; margins: look.low > 0 ? Ui.sp(1.5) : 0; bottomMargin: look.low > 0 ? look.low + Ui.sp(1.5) : 0 }
        color: Scenes.inks(Theme.night).print
        rest: [1, 2, 4, 9]
        raised: [2, 3, 16, 20]
        lift: look.lift
        casts: !look.control.selected
    }
}
