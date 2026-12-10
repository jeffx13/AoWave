pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    draws: true
    readonly property Item cell: control.parent
    readonly property int columns: cell && cell.parent && cell.width > 0 ? Math.max(1, Math.floor((cell.parent.width + 1) / cell.width)) : 1
    readonly property int column: cell && cell.width > 0 ? Math.round(cell.x / cell.width) : 0
    readonly property int line: cell && cell.height > 0 ? Math.round(cell.y / cell.height) : 0
    function lean(gutter) { return gutter <= 0 || gutter >= columns ? 0 : Ui.sp([9, -8, 10, -7][(gutter - 1) % 4]) * (line % 2 ? -1 : 1) }
    readonly property real l: lean(column)
    readonly property real r: lean(column + 1)
    inset: control.now ? 4 : 2.5
    scale: (control.hovered ? 1.025 : 1) * (1 + 0.05 * lifted)
    Behavior on scale { enabled: !look.inking; NumberAnimation { duration: Theme.dur(100) } }
    // ms since the mark came
    readonly property real ms: control.stamp * Theme.look.stamp
    readonly property bool inking: control.stamp < 1
    readonly property real lifted: !inking || ms > 480 ? 0 : ms < 77 ? ms / 77 : ms < 336 ? 1 : 1 - (ms - 336) / 144
    readonly property bool struck: inking && ms >= 440
    onStruckChanged: if (struck) nudge()
    property real jolted: 0
    Component.onCompleted: if (Theme.alive && !Theme.reduceMotion && Ui.scrolled < Ui.sp(300)) { jolted = -Ui.sp(26); Qt.callLater(slide) }
    function slide() { wait.duration = Math.max(0, Theme.dur(60 + (line * columns + column) * 18)); sliding.start() }
    SequentialAnimation {
        id: sliding
        PauseAnimation { id: wait }
        NumberAnimation { target: look; property: "jolted"; to: 0; duration: Theme.dur(130); easing.type: Easing.OutCubic }
    }
    transform: Translate { x: look.jolted }
    function jolt(by) { jolting.by = by; jolting.restart() }
    SequentialAnimation {
        id: jolting
        property real by: 0
        NumberAnimation { target: look; property: "jolted"; to: jolting.by; duration: Theme.dur(48) }
        NumberAnimation { target: look; property: "jolted"; to: 0; duration: Theme.dur(112) }
    }
    function backOf(item) {
        if (item.part === "ShotBack") return item.item
        for (const one of item.children) { const found = backOf(one); if (found) return found }
        return null
    }
    function nudge() {
        for (const one of cell?.parent?.children ?? [])
            if (one !== cell && one.visible && one.y === cell.y && Math.abs(one.x - cell.x) < cell.width * 1.5) backOf(one)?.jolt(one.x > cell.x ? 4 : -4)
    }

    MangaPane {
        anchors.fill: parent
        source: look.control.still
        decodeWidth: Math.ceil(Ui.sp(260) * 1.5)
        pencil: look.control.early
        blank: gone
        hovered: look.control.hovered
        rim: look.inset
        edge: look.control.now ? "#e60012" : look.pal.key
        a: Qt.point(Math.max(0, look.l), 0)
        b: Qt.point(width - Math.max(0, -look.r), 0)
        c: Qt.point(width - Math.max(0, look.r), height)
        d: Qt.point(Math.max(0, -look.l), height)
    }
}
