pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool wide: control.wide
    readonly property real k: App.settings.uiScale
    readonly property bool moves: control.visible && !Theme.reduceMotion
    readonly property real across: control.across
    readonly property real high: control.space - 42
    readonly property real column: wide ? 680 : 620
    readonly property real above: Math.min(wide ? 71 : 151, high * (wide ? 0.09 : 0.18))
    readonly property real size: Math.max(0.2, Math.min(wide ? 0.50 : 0.66, (across - 120) / 1378, (high - above - control.taken / k - 12) / 711))
    onSizeChanged: ground.repaint()
    onPlaceChanged: ground.repaint()
    readonly property real splash: k * size / 0.66
    readonly property real place: Math.max(20, Math.min(across - 1378 * size - 20, wide ? 678 : 448))
    frame: SlipFrame { place: "page"; apart: 22; mends: 260; left: 98; right: Math.max(40, look.across - 98 - look.column); top: look.above; bottom: 30 }
    readonly property bool shown: control.visible
    onShownChanged: if (shown) pounce.restart()
    onMovesChanged: ground.from = ground.sent = -1
    Component.onCompleted: if (shown) pounce.restart()
    transform: Translate { y: look.sink }
    component Shake: NumberAnimation { target: look; property: "sink"; duration: Theme.dur(52) }
    ParallelAnimation {
        id: pounce
        SequentialAnimation {
            PropertyAction { target: look; property: "told"; value: 0 }
            PauseAnimation { duration: Theme.dur(190) }
            NumberAnimation { target: look; property: "told"; to: 1; duration: Theme.dur(230) }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.dur(240) }
            Shake { to: Ui.sp(11) }
            Shake { to: -Ui.sp(8) }
            Shake { to: Ui.sp(4) }
            Shake { to: 0 }
        }
    }
    // over a video there is no paper yet
    Skinned { visible: Ui.page === MainWindow.Player; y: -Ui.barHeight; width: parent.width; height: parent.height + Ui.barHeight; part: "Paper"; control: look }
    InkEyes { id: eyes; owner: look }
    component Splash: Tinted {
        id: splash
        property bool come: look.control.visible && !look.wide
        visible: !look.wide && opacity > 0
        opacity: 0
        ink: look.pal.text
        transform: Translate { id: way }
        onComeChanged: if (come) arrive.restart(); else opacity = 0
        Component.onCompleted: if (come) arrive.restart()
        SequentialAnimation {
            id: arrive
            PropertyAction { target: splash; property: "opacity"; value: 0 }
            PauseAnimation { duration: Theme.dur(1130) }
            ParallelAnimation {
                NumberAnimation { target: splash; property: "opacity"; to: 1; duration: Theme.dur(60) }
                NumberAnimation { target: splash; property: "scale"; from: 0.2; to: 1; duration: Theme.dur(120); easing.type: Easing.OutCubic }
                NumberAnimation { target: way; property: "x"; from: Ui.sp(130); to: 0; duration: Theme.dur(120); easing.type: Easing.OutCubic }
            }
        }
    }
    Splash { x: Ui.sp(look.place) - 34 * look.splash; y: parent.height - 260 * look.splash; width: 230 * look.splash; height: 250 * look.splash; rotation: -38; source: "qrc:/App/resources/themes/ink/splash-2.webp" }
    Splash { x: Ui.sp(look.place) - 200 * look.splash; y: parent.height - 260 * look.splash; width: 400 * look.splash; height: 250 * look.splash; source: "qrc:/App/resources/themes/ink/splash-1.webp"; rotation: 180 }
    Stage {
        id: ground
        property real from: -1
        // when it was sent off for another try, -1 while it stays
        property real sent: -1
        anchors.fill: parent
        folder: "ink"
        // the leap runs to its end even with nobody looking, the stirring after it waits
        running: look.moves && (Theme.alive || from < 0 || time - from < 2)
        still: 3
        onPaint: t => {
            if (from < 0) from = look.moves ? t : 0
            if (sent < 0 && look.control.mending) sent = t
            Scenes.trouble(Scenes.canvas(ground, t, Theme.night, look.k, t - from, eyes), look.size, look.place, sent < 0 ? -1 : t - sent)
        }
        Connections {
            target: Theme
            function onNightChanged() { ground.repaint() }
        }
    }
}
