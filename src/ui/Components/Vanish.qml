pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: vanish
    // {shot, link, x, y, width, height} of each
    property var gone: []
    property bool back: false
    // 0 is there, 1 gone
    property real k: 0

    property var act: null
    property var shots: []
    property int missing: 0

    // pictures of the cards first, then what takes them off the page
    function take(cards, run) {
        const here = Theme.reduceMotion ? [] : cards.filter(card => card && card.visible && card.width > 0).slice(0, 12)
        if (act) settle()
        act = run
        shots = []
        missing = here.length
        for (const card of here) {
            const at = card.mapToItem(vanish, 0, 0)
            const place = { x: at.x, y: at.y, width: card.width, height: card.height, link: card.link ?? card.parent.link ?? "" }
            if (!card.grabToImage(shot => {
                vanish.shots.push(Object.assign(place, { shot: shot }))
                if (--vanish.missing === 0) vanish.settle()
            })) --missing
        }
        if (missing === 0) settle()
        else late.restart()
    }
    function settle() {
        late.stop()
        const run = act
        act = null
        if (!run) return
        Ui.returning = []
        if (shots.length > 0) {
            gone = shots
            back = false
            way.restart()
        }
        run()
    }
    function bring() {
        if (gone.length === 0) return
        back = true
        Ui.returning = gone.map(card => card.link)
        way.restart()
    }
    // a window that does not draw gives no picture
    Timer { id: late; interval: 150; onTriggered: vanish.settle() }
    NumberAnimation { id: way; target: vanish; property: "k"; from: vanish.back ? 1 : 0; to: vanish.back ? 0 : 1; duration: Theme.dur(Theme.look.vanish); onFinished: if (vanish.back) Ui.returning = [] }

    Repeater {
        model: way.running ? vanish.gone : []
        delegate: Item {
            id: card
            required property var modelData
            required property int index
            readonly property Image picture: Picture { source: card.modelData.shot.url }
            readonly property real k: vanish.k
            readonly property bool back: vanish.back
            x: modelData.x
            y: modelData.y
            width: modelData.width
            height: modelData.height
            Skinned { anchors.fill: parent; part: "Gone"; control: card }
        }
    }
}
