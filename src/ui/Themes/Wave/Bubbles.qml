pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: bath
    // the one being blown, and since when, in seconds
    property Bubble mine: null
    property real blown: 0
    readonly property int count: all.length
    property var all: []
    // bursts in a row, which play a song
    property int run: 0
    property real lastBurst: 0
    signal opened(var what)

    // "Sakura Sakura", in half tones over its string
    readonly property var song: [7, 7, 9, 7, 7, 9, 7, 9, 10, 9, 7, 9, 7, 3, 2, -2, 2, 3, 2, 2, -2, -3, 7, 9, 10, 9, 7, 9, 7, 3, 2, -2, 2, 3, 2, 2, -2, -3, 7, 7, 9, 7, 7, 9, 2, 3, 9, 7, 3, 2]

    Component { id: maker; Bubble {} }
    Component.onDestruction: clear()

    function add(x, y, size, what) {
        const one = maker.createObject(bath, { px: x, py: y, size: size, what: what ?? "" })
        one.burst.connect(() => drop(one))
        all = all.concat(one)
        return one
    }
    function drop(one) {
        if (mine === one) mine = null
        if (held === one) held = null
        all = all.filter(each => each !== one)
        one.destroy()
    }
    function clear() {
        breath.stop()
        for (const one of all.slice()) drop(one)
    }
    function burst(one, byHand) {
        if (one.popped) return
        one.pop()
        const now = Date.now()
        if (byHand) {
            run = now - lastBurst < 7000 ? run + 1 : 1
            lastBurst = now
            Sounds.play("pop", Math.max(0.7, Math.min(1.7, 1.75 - one.size / Ui.sp(110))), 0.55)
            Sounds.play("pluck", Math.pow(2, song[(run - 1) % song.length] / 12), 0.8)
            if (run === 14) Secrets.find("w-sakura")
        }
        if (one.what) opened(one.what)
    }

    property Bubble held: null
    property point from
    property bool dragged: false
    function press(x, y) {
        from = Qt.point(x, y)
        dragged = false
        held = all.filter(one => !one.popped && Math.hypot(one.px - x, one.py - y) < one.size / 2 + Ui.sp(4)).pop() ?? null
        if (held === null) breath.restart()
    }
    function carry(x, y) {
        if (Math.hypot(x - from.x, y - from.y) > Ui.sp(8)) {
            dragged = true
            breath.stop()
        }
        const one = mine ?? (dragged ? held : null)
        if (one) { one.px = x; one.py = y }
    }
    function release() {
        breath.stop()
        if (mine) mine.vy = -Ui.sp(20)
        else if (held && !dragged) burst(held, true)
        else if (held) { held.vx = draught.x * 0.3; held.vy = draught.y * 0.3 }
        mine = null
        held = null
    }
    // waits, so that a plain click blows none
    Timer {
        id: breath
        interval: 280
        onTriggered: {
            const luck = Math.random()
            bath.blown = 0
            bath.mine = bath.add(bath.from.x, bath.from.y, Ui.sp(16), luck < 0.1 ? "pearl" : luck < 0.2 ? "fish" : "")
        }
    }

    property point hand
    property bool near: false
    property point last
    property point draught
    FrameAnimation {
        running: bath.count > 0 && bath.visible && Theme.alive
        onTriggered: {
            const dt = Math.min(frameTime, 0.05), u = Ui.sp(100) / 100, at = bath.hand
            if (dt <= 0) return
            bath.draught = Qt.point(Math.max(-2000, Math.min(2000, (at.x - bath.last.x) / dt)), Math.max(-2000, Math.min(2000, (at.y - bath.last.y) / dt)))
            bath.last = at
            if (bath.mine) {
                bath.blown += dt
                const one = bath.mine
                one.size = u * (16 + 150 * (1 - Math.exp(-bath.blown / 1.5)))
                one.wobble = 0.25 + bath.blown * 0.42
                if (bath.blown > 3.1) {
                    Sounds.play("splash", 1.3, 0.5)
                    Secrets.find("w-big")
                    bath.burst(one, false)
                    // the hand still holds, and the bubble lives on until it has burst
                    bath.mine = null
                }
            }
            for (const one of bath.all) {
                one.age += dt
                if (one.popped || one === bath.mine || one === bath.held) continue
                const dx = at.x - one.px, dy = at.y - one.py, far = Math.hypot(dx, dy), reach = one.size / 2 + 130 * u
                let lift = -(30 + 600 / (18 + one.size / u)) * u, sway = Math.sin(one.age * 1.15 + one.seed * 20) * 15 * u, aside = sway
                if (bath.near && far < reach) {
                    aside = dx * 2.4
                    lift = dy * 2.4
                    one.wobble = Math.min(0.9, one.wobble + dt * 0.8 * (far / reach))
                }
                one.vx += (aside - one.vx) * dt * 2
                one.vy += (lift - one.vy) * dt * 2
                for (const other of bath.all) {
                    if (other === one || other.popped) continue
                    const ex = one.px - other.px, ey = one.py - other.py, gap = Math.hypot(ex, ey) || 1, over = (one.size + other.size) / 2 - gap
                    if (over > 0) { one.vx += ex / gap * over * dt * 9; one.vy += ey / gap * over * dt * 9 }
                }
                one.wobble += (0.32 - one.wobble) * dt * 1.4
                one.px += one.vx * dt
                one.py += one.vy * dt
                if (one.py < -one.size || one.px < -one.size || one.px > bath.width + one.size) Qt.callLater(() => bath.drop(one))
            }
        }
    }
}
