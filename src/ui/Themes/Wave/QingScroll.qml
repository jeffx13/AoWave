pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: scroll
    // the whole scroll's width and a tile's, in the painting's own pixels
    readonly property int wide: 44097
    readonly property int tile: 1600
    readonly property real k: height / 1350
    readonly property real end: Math.max(0, wide * k - width)
    // how far it has come, as a share of the way, so a window resized keeps the place
    property real share: 0.08 + 0.82 * Math.random()
    property int way: Math.random() < 0.5 ? -1 : 1
    readonly property real offset: share * end
    readonly property bool moving: visible && width > 0 && Theme.alive && !Theme.reduceMotion && !hand.pressed
    clip: true

    function travel(by) {
        if (end <= 0) return
        share = Math.max(0, Math.min(1, share + by / end))
    }
    readonly property SlowClock clock: SlowClock {
        property real last: 0
        on: scroll.moving
        onTimeChanged: {
            const dt = Math.min(0.1, time - last)
            last = time
            const room = scroll.way > 0 ? (1 - scroll.share) * scroll.end : scroll.share * scroll.end
            scroll.travel(scroll.way * 16 * Math.max(0.2, Math.min(1, room / 120)) * dt)
            if (room <= 0.5) scroll.way = -scroll.way
        }
    }

    Repeater {
        model: Math.ceil(scroll.wide / scroll.tile)
        Loader {
            id: place
            required property int index
            readonly property real from: index * scroll.tile * scroll.k - scroll.offset
            readonly property real span: Math.min(scroll.tile + 2, scroll.wide - index * scroll.tile) * scroll.k
            active: scroll.height > 0 && from < scroll.width + scroll.tile * scroll.k && from + span > -scroll.tile * scroll.k
            x: from
            width: span
            height: scroll.height
            sourceComponent: ShaderEffect {
                id: part
                readonly property string name: "qrc:/App/resources/themes/wave/scroll-" + String(place.index).padStart(2, "0")
                property Image art: Picture { source: part.name + ".webp"; asynchronous: true; mipmap: true }
                property Image lamps: Picture { source: part.night > 0 ? part.name + "-night.webp" : ""; asynchronous: true }
                property real night: Theme.night ? 1 : 0
                property real t: scroll.clock.time
                visible: art.status === Image.Ready && (night === 0 || lamps.status === Image.Ready)
                fragmentShader: "qrc:/App/src/ui/shaders/wave_scroll.frag.qsb"
            }
        }
    }

    MouseArea {
        id: hand
        property real from: 0
        anchors.fill: parent
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: mouse => from = mouse.x
        onPositionChanged: mouse => {
            if (mouse.x !== from) scroll.way = mouse.x < from ? 1 : -1
            scroll.travel(from - mouse.x)
            from = mouse.x
        }
    }
}
