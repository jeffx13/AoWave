pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property PageTop control
    readonly property string scene: control.scene
    readonly property real lead: Ui.sp(Theme.look.lead)
    readonly property real unit: App.settings.uiScale
    readonly property bool pictured: scene === "details" && control.picture.toString() !== "" && !shot.missing
    readonly property bool staged: scene === "details" && control.staged
    // how far the show's picture, or its six scenes, covers the hills
    readonly property real over: Math.max(pictured ? shot.drawn : 0, staged ? six.shown : 0)
    // the hills have been seen, so what comes later is painted over them
    property bool hilly: false
    onOverChanged: if (over === 1) hilly = false
    readonly property string page: scene === "settings" ? control.sub : ""
    tall: page === "data" ? Ui.sp(236) : 0
    steady: true
    // seconds since the page opened
    property real since: 99
    NumberAnimation { id: opening; target: look; property: "since"; from: 0; to: 1.4; duration: Theme.dur(1400); onFinished: look.since = 99 }
    onVisibleChanged: {
        hilly = false
        if (visible) return opening.restart()
        if (scene !== "library") return
        trembling.stop()
        shake = 0
        Scenes.dragon.woken = false
        blind = true
    }
    onSinceChanged: if (!painting.running) painting.repaint()

    InkEyes { id: eyes; owner: look }

    property bool blind: !Scenes.dragon.woken
    property real shake: 0
    function wake() {
        Secrets.find("i-dragon")
        if (Theme.reduceMotion) return
        trembling.start()
    }
    SequentialAnimation {
        id: trembling
        ScriptAction { script: Sounds.play("rattle", 0.6) }
        NumberAnimation { target: look; property: "shake"; from: 0; to: 6; duration: 900 } // uilint: ok the painting coming loose
        ScriptAction {
            script: {
                Scenes.dragon.woken = true
                look.blind = false
                look.shake = 0
                painting.repaint()
                Secrets.call("i-dragon")
            }
        }
    }

    Stage {
        id: painting
        readonly property real below: look.scene === "browse" && !look.control.slim ? Ui.sp(66) : look.scene === "library" ? Ui.sp(52) : look.page === "data" ? Ui.sp(34) : 0
        visible: (!look.pictured && !look.staged || look.hilly) && look.scene !== "statistics"
        opacity: Math.min(1, 2.2 * (1 - look.over))
        x: -look.lead
        width: parent.width + look.lead
        height: parent.height + below
        folder: "ink"
        fps: look.scene === "browse" || look.scene === "settings" ? 30 : 40
        running: visible && look.visible && Theme.alive && !Theme.reduceMotion && look.control.gone < look.control.height
        still: 6.35
        onPaint: t => {
            const c = Scenes.canvas(painting, t, Theme.night, look.unit, look.since, eyes)
            if (look.scene === "browse") Scenes.browse(c, look.control.slim)
            else if (look.scene === "details") { look.hilly = true; Scenes.hills(c) }
            else if (look.scene === "library") Scenes.library(c, App.library.displayedCount === 0, look.shake)
            else if (look.scene === "history") Scenes.whirlpool(c)
            else Scenes.settings(c, look.control.sub, title.right, perch)
        }
        Connections {
            target: Theme
            function onNightChanged() { painting.repaint() }
        }
        Connections {
            target: look
            function onShakeChanged() { painting.repaint() }
        }
        Connections {
            target: look.control
            function onSlimChanged() { painting.repaint() }
        }
        // the dragon leaves an empty list
        Connections {
            target: App.library
            function onDisplayedCountChanged() { if (look.scene === "library") painting.repaint() }
        }
        Connections {
            target: look.control
            function onSubChanged() { if (look.visible) opening.restart() }
            function onSceneChanged() { if (look.visible) opening.restart() }
        }
    }
    Loader {
        x: painting.x
        width: painting.width
        height: parent.height
        active: look.scene === "library" && look.blind && look.visible && App.library.displayedCount > 0
        sourceComponent: InkDragonEyes {
            place: Scenes.dragonEyes(width / look.unit)
            unit: look.unit
            onWoke: look.wake()
        }
    }
    Loader {
        active: look.scene === "statistics"
        anchors { right: parent.right; top: parent.top; topMargin: Ui.sp(16); rightMargin: -Ui.sp(34) }
        width: Math.min(Ui.sp(468), parent.width * 0.47)
        sourceComponent: InkPlum {}
    }
    Loader {
        id: six
        readonly property real shown: (item as InkShot)?.drawn ?? 0
        active: look.staged
        anchors.fill: shot
        opacity: look.pictured ? Math.min(1, 2.2 * (1 - shot.drawn)) : 1
        sourceComponent: InkShot {
            visible: !(look.pictured && shot.drawn === 1)
            scenes: visible ? look.control.scenes : []
            since: look.since
        }
    }
    InkShot {
        id: shot
        visible: look.pictured
        x: -look.lead - Ui.sp(42)
        y: -Ui.sp(16)
        width: parent.width + look.lead + Ui.sp(118)
        height: parent.height + Ui.sp(20)
        address: look.scene === "details" ? look.control.picture : ""
        since: look.since
    }
    Loader {
        active: look.scene === "details" && !!look.control.view
        sourceComponent: InkBehind { page: look.control }
    }
    Loader {
        active: look.scene === "details" && !!look.control.view
        sourceComponent: InkGrowth { page: look.control }
    }
    Loader {
        active: look.scene === "details"
        x: parent.width - width
        y: parent.height - Ui.sp(180)
        width: Ui.sp(244)
        height: Ui.sp(160)
        sourceComponent: InkSpray { moves: look.visible && Theme.alive && !Theme.reduceMotion && look.control.gone < look.control.height }
    }
    readonly property bool sighted: visible && control.gone < control.height
    readonly property bool wintry: ["christmas", "solstice"].includes(World.feast)
    Loader {
        active: (World.weather !== "" && World.weather !== "clear" || look.wintry)
        // to the right of the words, so that no flake lies in their letters
        x: Math.min(look.clear, parent.width - Ui.sp(220))
        width: parent.width - x
        height: parent.height
        sourceComponent: InkWeather { shows: look.sighted }
    }
    Loader {
        active: look.page === "appearance" || look.page === "data"
        readonly property bool ox: look.page === "appearance"
        x: ox ? Math.max(look.width - Ui.sp(670), Ui.sp(title.right - 26)) : -look.lead + Ui.sp(title.right - 14)
        y: Ui.sp(ox ? 172 : 216)
        width: Ui.sp(ox ? 520 : 250)
        height: Ui.sp(ox ? 54 : 30)
        sourceComponent: InkStill { name: "ground"; ink: look.pal.text; opacity: Theme.night ? 0.34 : 1; Component.onCompleted: come() }
    }
    Loader {
        active: look.scene === "library"
        x: Ui.sp(46)
        y: Ui.sp(72)
        sourceComponent: InkTally {}
    }
    QtObject {
        id: perch
        property real gone: 0
        readonly property bool near: {
            const p = painting.mapFromItem(null, eyes.point.scenePosition)
            return eyes.hovered && Math.hypot(p.x / look.unit - title.right - 61, p.y / look.unit - 128) < 150
        }
    }
    QtObject {
        id: title
        readonly property real right: 62 + words.advanceWidth / look.unit
    }
    TextMetrics { id: words; font { family: Ui.fontFamily; pixelSize: Ui.tp(40) } text: look.control.title }

    InkBirds {
        x: look.clear
        width: parent.width - x
        height: Math.min(Ui.sp(270), parent.height)
        clip: true
        busy: look.visible && look.control.gone < Ui.sp(60)
    }
    // where a page's words end, past which the feasts and the passers-by keep to the painting
    readonly property real clear: Ui.sp(scene === "browse" ? (control.slim ? 40 : 850) : scene === "history" || scene === "statistics" ? 430
                                        : scene === "library" ? 300 : scene === "settings" ? 620 : 380)
    Loader {
        active: !look.pictured && !look.staged && look.scene !== "statistics" && look.width - look.clear > Ui.sp(240)
        x: look.clear
        width: look.width - x
        // Library's tabs lie along its foot
        height: parent.height - (look.scene === "library" ? Ui.sp(50) : 0)
        sourceComponent: InkGuests { lively: look.sighted && App.settings.visitors && Theme.alive && !Theme.reduceMotion; moonAt: look.scene === "settings" ? 0.25 : look.scene === "library" ? 0.15 : look.scene !== "browse" ? 0.62 : look.control.slim ? 0.2 : 0.04 }
    }
}
