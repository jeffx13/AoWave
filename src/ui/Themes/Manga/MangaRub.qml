pragma ComponentBehavior: Bound
import QtQuick
import App
import "rubbed.js" as Rubbed

Item {
    id: rub
    objectName: "mangaRub"
    required property MangaPane pane
    property string link: ""
    readonly property real brush: Ui.sp(38)
    property var record: Rubbed.of(link)
    property int drawn: 0
    property real whole: 0
    readonly property int across: 24
    readonly property int down: 6
    property var cells: ({})
    property point last: Qt.point(-1, -1)
    anchors.fill: parent

    function load() {
        record = Rubbed.of(link)
        drawn = 0
        cells = ({})
        whole = record.whole ? 1 : 0
        last = Qt.point(-1, -1)
        for (const at of record.at) count(at[0] * width, at[1] * height)
        mask.clear = true
        mask.requestPaint()
    }
    function again() {
        mask.clear = true
        mask.requestPaint()
    }
    function count(px, py) {
        for (let i = 0; i < across; ++i)
            for (let j = 0; j < down; ++j)
                // the panel's foot slants away, so only what shows counts
                if (Math.hypot((i + 0.5) * width / across - px, (j + 0.5) * height * 0.78 / down - py) < brush * 1.05) cells[i + j * across] = true
    }
    function stamp(px, py) {
        if (record.whole || width <= 0) return
        const from = last.x < 0 ? Qt.point(px, py) : last
        const far = Math.hypot(px - from.x, py - from.y)
        if (last.x >= 0 && far < brush / 4) return
        const steps = Math.max(1, Math.ceil(far / (brush / 3)))
        for (let s = 1; s <= steps; ++s) {
            const x = from.x + (px - from.x) * s / steps, y = from.y + (py - from.y) * s / steps
            // a place rubbed before is kept once, however often the pointer crosses it
            const spot = Math.round(x / width * 120) + "," + Math.round(y / height * 24)
            if (record.seen[spot]) continue
            record.seen[spot] = true
            record.at.push([x / width, y / height])
            count(x, y)
        }
        last = Qt.point(px, py)
        mask.requestPaint()
        if (Object.keys(cells).length >= across * down * 0.93) {
            record.whole = true
            reward.restart()
        }
    }
    Component.onCompleted: load()
    onLinkChanged: load()
    onWidthChanged: load()
    onVisibleChanged: load()

    Canvas {
        id: mask
        property bool clear: true
        width: Math.max(1, Math.round(rub.width / 3))
        height: Math.max(1, Math.round(rub.height / 3))
        visible: false
        // a canvas paints only once it is ready and keeps nothing through a new size
        onAvailableChanged: rub.again()
        onCanvasSizeChanged: rub.again()
        onPaint: {
            const ctx = getContext("2d"), all = rub.record.at
            if (clear) {
                ctx.clearRect(0, 0, width, height)
                rub.drawn = 0
                clear = false
            }
            const r = rub.brush / 3
            for (let i = rub.drawn; i < all.length; ++i) {
                const x = all[i][0] * width, y = all[i][1] * height, g = ctx.createRadialGradient(x, y, 0, x, y, r)
                g.addColorStop(0, "rgba(255,255,255,0.8)")
                g.addColorStop(0.55, "rgba(255,255,255,0.45)")
                g.addColorStop(1, "rgba(255,255,255,0)")
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.arc(x, y, r, 0, Math.PI * 2)
                ctx.fill()
            }
            rub.drawn = all.length
        }
    }
    ShaderEffectSource { id: worn; sourceItem: mask; visible: false; hideSource: true }
    Picture {
        id: full
        visible: false
        source: rub.pane.drawing
        asynchronous: true
    }

    ShaderEffect {
        visible: full.status === Image.Ready
        anchors.fill: parent
        readonly property Image ink: full
        readonly property var rubbed: worn
        readonly property real light: rub.pane.light
        readonly property real whole: rub.whole
        readonly property real pitch: rub.pane.pitch * Ui.uiScale
        readonly property size area: Qt.size(width, height)
        readonly property point a: rub.pane.a
        readonly property point b: rub.pane.b
        readonly property point c: rub.pane.c
        readonly property point d: rub.pane.d
        // cropped as the ink under it is
        readonly property real wide: full.status === Image.Ready && height > 0 ? full.implicitHeight / full.implicitWidth * width / height : 1
        readonly property vector4d part: Qt.vector4d(Math.max(0, 1 - wide) / 2, Math.max(0, 1 - 1 / wide) * rub.pane.crop, Math.min(1, wide), Math.min(1, 1 / wide))
        fragmentShader: "qrc:/App/src/ui/shaders/manga_rub.frag.qsb"
    }
    HoverHandler {
        onPointChanged: rub.stamp(point.position.x, point.position.y)
        onHoveredChanged: if (!hovered) rub.last = Qt.point(-1, -1)
    }

    MangaFx {
        id: lines
        visible: reward.running
        anchors.fill: parent
        mode: 0
        from: Qt.point(width / 2, height / 2)
        to: Qt.point(width * 0.36, height * 0.4)
        ink: "#fffdf8"
        seed: 7
    }
    MangaCry { id: cry; x: parent.width / 2; y: parent.height * 0.4; text: "原画!"; size: 54; tilt: -7 }
    SequentialAnimation {
        id: reward
        ScriptAction { script: { cry.shout(); Sounds.play("chime"); Secrets.find("m-colour") } }
        ParallelAnimation {
            NumberAnimation { target: rub; property: "whole"; to: 1; duration: Theme.dur(240) }
            NumberAnimation { target: lines; property: "opacity"; from: 1; to: 0; duration: Theme.dur(900) }
        }
    }
}
