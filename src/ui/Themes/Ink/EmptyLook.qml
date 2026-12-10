pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EmptyState control
    readonly property string scene: ["library", "history", "downloads", "player"].includes(control.scene) ? control.scene : "found"
    readonly property bool moves: visible && Theme.alive && !Theme.reduceMotion
    readonly property real high: ({ library: 400, history: 366, downloads: 450, found: 330 })[scene] ?? 0
    readonly property real fit: high > 0 ? Math.max(0.35, Math.min(1, (height - Ui.sp(150)) / Ui.sp(high))) : 1
    headline: Theme.nameSize
    frame: SlipFrame { apart: 22 }
    foot: scene === "player" ? height * 0.4 : Ui.sp(high + 14) * fit
    property real since: 99
    NumberAnimation { id: opening; target: look; property: "since"; from: 0; to: 1.4; duration: Theme.dur(1400); onFinished: look.since = 99 }
    onVisibleChanged: if (visible) opening.restart()
    onSceneChanged: if (visible) opening.restart()
    onSinceChanged: if (painted.item && !(painted.item as Stage).running) (painted.item as Stage).repaint()

    Loader {
        id: painted
        active: look.scene === "library" || look.scene === "found" || look.scene === "player"
        anchors.horizontalCenter: parent.horizontalCenter
        width: look.scene === "player" ? look.width : Ui.sp(640) * look.fit
        height: look.scene === "player" ? look.height : Ui.sp(look.high) * look.fit
        sourceComponent: Stage {
            id: land
            folder: "ink"
            fps: 24
            running: look.moves
            still: 3
            onPaint: t => {
                const c = Scenes.canvas(land, t, Theme.night || look.scene === "player", App.settings.uiScale * (look.scene === "player" ? 1 : look.fit), look.since, null)
                if (look.scene === "library") Scenes.puppies(c)
                else if (look.scene === "player") Scenes.quiet(c)
                else Scenes.branch(c)
            }
            Connections {
                target: Theme
                function onNightChanged() { land.repaint() }
            }
        }
    }
    Loader {
        active: look.scene === "downloads"
        anchors.horizontalCenter: parent.horizontalCenter
        sourceComponent: InkStill {
            id: hare
            readonly property SlowClock clock: SlowClock { on: look.moves }
            readonly property real breath: (1 - Math.cos(clock.time * 1.496)) / 2
            width: Ui.sp(450) * look.fit
            height: width
            name: Theme.night ? "hare-night" : "hare"
            own: Theme.night ? 1 : 0
            ink: look.pal.text
            transform: Scale { origin.x: hare.width / 2; origin.y: hare.height * 0.95; xScale: 1 + 0.008 * hare.breath; yScale: 1 + 0.022 * hare.breath }
            Component.onCompleted: come()
        }
    }
    Loader {
        active: look.scene === "history"
        anchors.fill: parent
        sourceComponent: Item {
            id: perch
            readonly property real tall: Ui.sp(340) * look.fit
            readonly property real wide: tall * 700 / 601
            readonly property point foot: Qt.point((width - wide) / 2 + wide * 0.504, Ui.sp(6) + tall * 0.802)
            readonly property real reach: (width - foot.x) * 1100 / 910 + Ui.sp(6)
            InkStill { x: perch.foot.x - perch.reach * 190 / 1100; y: perch.foot.y - perch.reach * 120 / 1100; width: perch.reach; height: perch.reach * 240 / 1100; name: "branch"; side: 2; ink: look.pal.text; Component.onCompleted: come() }
            InkStill {
                id: crow
                readonly property SlowClock clock: SlowClock { on: look.moves }
                readonly property real nod: {
                    const t = clock.time % 6, turns = [[3.1, 0], [3.6, -4], [4.1, 1], [4.6, -3], [5.2, 0]]
                    const next = turns.findIndex(turn => t < turn[0])
                    if (next < 1) return 0
                    const [from, was] = turns[next - 1], [to, is] = turns[next]
                    return was + (is - was) * (1 - Math.cos((t - from) / (to - from) * Math.PI)) / 2
                }
                x: (parent.width - width) / 2
                y: Ui.sp(6)
                width: perch.wide
                height: perch.tall
                name: "crow"
                side: 1
                after: 240
                ink: look.pal.text
                Component.onCompleted: come()
                transform: Rotation { origin.x: crow.width * 0.504; origin.y: crow.height * 0.802; angle: crow.nod }
            }
        }
    }
}
