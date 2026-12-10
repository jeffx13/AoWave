pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: sheet
    property color ink: Theme.night ? "#e8e3d7" : "#121216"
    property var strokes: []
    property bool drawing: false
    // 1 once it has all run off into what it became
    property real melt: 0
    // 0 once it has dried away
    property real wet: 1
    property point heart: Qt.point(0.5, 0.5)
    signal dried()

    readonly property real unit: App.settings.uiScale
    property var queue: []
    property var last: null
    property var mid: null
    property real radius: 0
    property real along: 0
    property real speed: 0
    property real dry: 0
    property double born: Date.now()
    property double movedAt: 0
    property bool busy: false
    property real wetFor: 0
    function clock() { return (Date.now() - born) / 1000 }

    function begin(x, y) {
        drawing = true
        fading.stop()
        wet = 1
        step.now = clock()
        strokes = strokes.concat([[[x, y]]])
        last = [x, y]
        mid = [x, y]
        along = 0
        speed = 0.25
        dry = 0
        radius = 5 * unit
        movedAt = Date.now()
        queue.push([x, y, x, y, radius, radius, 0, 0])
        rest.restart()
    }
    function move(x, y) {
        if (!drawing) return
        const far = Math.hypot(x - last[0], y - last[1])
        if (far < 2) return
        const now = Date.now(), v = far / Math.max(8, now - movedAt) / unit
        movedAt = now
        speed += (v - speed) * 0.45
        strokes[strokes.length - 1].push([x, y])
        const fast = Math.max(0, Math.min(1, (speed - 0.12) / 1.5))
        // the tip is cut aslant, so a stroke is broader one way than the other
        const slant = 0.80 + 0.34 * Math.abs(Math.sin(Math.atan2(y - last[1], x - last[0]) - 0.8))
        const want = (15 - 8 * Math.sqrt(fast)) * slant * unit * Math.min(1, 0.45 + (along + far) / (46 * unit)) * (1 + 0.10 * Math.sin(along / (37 * unit)))
        const to = radius + (want - radius) * Math.min(1, far / (34 * unit) + 0.12)
        dry = Math.max(0, Math.min(0.78, (speed - 0.45) / 1.5))
        // a curve from the middle of the last step to the middle of this one, so no corners show
        const next = [(last[0] + x) / 2, (last[1] + y) / 2]
        curve(mid, last, next, radius, to)
        radius = to
        mid = next
        last = [x, y]
    }
    function curve(from, by, to, r0, r1) {
        const length = Math.hypot(by[0] - from[0], by[1] - from[1]) + Math.hypot(to[0] - by[0], to[1] - by[1])
        const parts = Math.max(1, Math.min(6, Math.ceil(length / (14 * unit))))
        let px = from[0], py = from[1], pr = r0
        for (let i = 1; i <= parts; i++) {
            const t = i / parts, u = 1 - t
            const x = u * u * from[0] + 2 * u * t * by[0] + t * t * to[0], y = u * u * from[1] + 2 * u * t * by[1] + t * t * to[1]
            const r = r0 + (r1 - r0) * t
            queue.push([px, py, x, y, pr, r, dry, along])
            along += Math.hypot(x - px, y - py)
            px = x; py = y; pr = r
        }
    }
    // false for a click that wrote nothing, which leaves no blot behind
    function lift(): bool {
        if (!drawing) return false
        drawing = false
        rest.stop()
        const stroke = strokes[strokes.length - 1]
        if (stroke.every(p => Math.hypot(p[0] - stroke[0][0], p[1] - stroke[0][1]) < 6 * unit) && strokes.length === 1) {
            wipe()
            return false
        }
        if (stroke.length > 2) {
            const back = stroke[Math.max(0, stroke.length - 4)], end = last
            const dx = end[0] - back[0], dy = end[1] - back[1], d = Math.hypot(dx, dy) || 1
            const tail = Math.min(34, 8 + speed * 22) * unit
            curve(mid, end, [end[0] + dx / d * tail * 0.5, end[1] + dy / d * tail * 0.5], radius, radius * 0.55)
            curve([end[0] + dx / d * tail * 0.5, end[1] + dy / d * tail * 0.5], [end[0] + dx / d * tail * 0.75, end[1] + dy / d * tail * 0.75],
                  [end[0] + dx / d * tail, end[1] + dy / d * tail], radius * 0.55, 0.3)
        }
        wetFor = 1.1
        fading.restart()
        return true
    }
    function run() {
        fading.stop()
        running.start()
    }
    function wipe() {
        drawing = false
        rest.stop()
        fading.stop()
        running.stop()
        wet = 0
        dried()
    }
    NumberAnimation {
        id: fading
        target: sheet
        property: "wet"
        to: 0
        duration: 1800 // uilint: ok ink drying away
        easing.type: Easing.InQuad
        onFinished: sheet.dried()
    }
    NumberAnimation {
        id: running
        target: sheet
        property: "melt"
        to: 1
        duration: 1100 // uilint: ok the ink running off
        easing.type: Easing.InQuad
        onFinished: sheet.wipe()
    }

    Timer {
        id: rest
        interval: 40
        repeat: true
        onTriggered: {
            if (Date.now() - sheet.movedAt < 70) return
            sheet.speed *= 0.8
            sheet.radius = Math.min(sheet.radius + 0.45 * sheet.unit, 19 * sheet.unit)
            sheet.queue.push([sheet.last[0], sheet.last[1], sheet.last[0], sheet.last[1], sheet.radius, sheet.radius, 0.035, -1])
        }
    }
    FrameAnimation {
        running: sheet.drawing || sheet.wetFor > 0
        onTriggered: {
            if (!sheet.drawing) sheet.wetFor = Math.max(0, sheet.wetFor - frameTime)
            step.now = sheet.clock()
            if (sheet.busy) return
            const some = sheet.queue.splice(0, 12)
            const keys = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b"]
            for (let i = 0; i < some.length; i++) {
                const s = some[i]
                step["a" + keys[i]] = Qt.vector4d(s[0], s[1], s[2], s[3])
                step["b" + keys[i]] = Qt.vector4d(s[4], s[5], s[6], s[7])
            }
            step.count = some.length
            sheet.busy = true
            store.scheduleUpdate()
        }
    }
    ShaderEffect {
        id: step
        anchors.fill: parent
        blending: false
        property var prev: store
        property size px: Qt.size(width, height)
        property real now: 0
        property real count: 0
        property real unit: sheet.unit
        property vector4d a0; property vector4d a1; property vector4d a2; property vector4d a3; property vector4d a4; property vector4d a5
        property vector4d a6; property vector4d a7; property vector4d a8; property vector4d a9; property vector4d aa; property vector4d ab
        property vector4d b0; property vector4d b1; property vector4d b2; property vector4d b3; property vector4d b4; property vector4d b5
        property vector4d b6; property vector4d b7; property vector4d b8; property vector4d b9; property vector4d ba; property vector4d bb
        fragmentShader: "qrc:/App/src/ui/shaders/ink_wet.frag.qsb"
    }
    ShaderEffectSource {
        id: store
        anchors.fill: parent
        sourceItem: step
        live: false
        recursive: true
        hideSource: true
        format: ShaderEffectSource.RGBA16F
        visible: false
        onScheduledUpdateCompleted: sheet.busy = false
    }
    ShaderEffect {
        anchors.fill: parent
        property var wet: store
        opacity: sheet.wet
        property size px: Qt.size(width, height)
        property real melt: sheet.melt
        property point heart: sheet.heart
        property color ink: sheet.ink
        fragmentShader: "qrc:/App/src/ui/shaders/ink_paint.frag.qsb"
    }
}
