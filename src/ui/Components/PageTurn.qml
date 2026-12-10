pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: turn
    property bool back: false
    property Item pages
    // progress, 0 to 1
    property real k: 1
    readonly property bool going: wait.running || run.running
    readonly property alias still: old
    // the old page stays visible until its still is taken, or visible-bound parts go missing
    property Loader leaving: null
    visible: going

    // false where nothing is to be seen of the page that goes
    function go(page, backwards) {
        run.stop()
        wait.stop()
        if (!page?.item || Theme.reduceMotion || Theme.look.turn <= 0) { over(); return false }
        leaving = page
        drop.stop()
        shot.live = old.live = false
        shot.sourceItem = page.item
        old.sourceItem = sheet
        shot.scheduleUpdate()
        old.scheduleUpdate()
        back = backwards
        k = 0
        look.active = true
        wait.restart()
        return true
    }
    function over() {
        leaving = null
        k = 1
        if (!shot.sourceItem) return
        shot.live = old.live = true
        drop.restart()
    }
    // Qt frees a still's texture only where it was live in a frame before its source goes
    Timer { id: drop; interval: 100; onTriggered: shot.sourceItem = old.sourceItem = null }

    Skinned { id: look; active: false; anchors.fill: parent; part: "Turn"; control: turn }
    Item {
        id: sheet
        width: turn.width
        height: turn.height
        visible: false
        Skinned { id: paper; inSight: true; x: -turn.x; y: -turn.y; width: turn.parent?.width ?? 0; height: turn.parent?.height ?? 0; active: turn.going; part: "Paper"; control: paper }
        ShaderEffectSource { id: shot; anchors.fill: parent; live: false; smooth: false }
    }
    ShaderEffectSource {
        id: old
        parent: look.skin?.room ?? turn
        width: turn.width
        height: turn.height
        live: false
        smooth: false
        onScheduledUpdateCompleted: turn.leaving = null
    }
    // its pictures come from the disk the first time; the old page stands still until they are there
    Timer {
        id: wait
        property int turns: 0
        interval: 8
        repeat: true
        onRunningChanged: if (running) turns = 0
        onTriggered: if (++turns > 25 || (turns > 1 && (look.skin?.ready ?? false))) { stop(); run.start() }
    }
    NumberAnimation { id: run; target: turn; property: "k"; from: 0; to: 1; duration: Theme.dur(Theme.look.turn); onFinished: turn.over() }
}
