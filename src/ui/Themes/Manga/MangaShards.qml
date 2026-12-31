pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: shards
    // source is a texture of the panel with m to spare on every side
    property var source
    property real m: 0
    property point poke: Qt.point(width / 2, height / 2)
    property real reach: 0
    // seconds into the fall
    property real t: 0
    property int seed: 1
    property var pieces: []

    function dice(n) {
        const s = Math.sin(seed * 91.7 + n * 47.3) * 43758.5453
        return s - Math.floor(s)
    }
    function build() {
        const w = width, h = height, diag = Math.hypot(w, h), rays = 9, rings = [0, 0.17 * diag, 0.42 * diag, 2.2 * diag]
        if (w <= 0 || h <= 0) return
        const at = []
        const turn = dice(1) * 6.28
        for (let k = 0; k < rings.length; ++k) {
            at.push([])
            for (let i = 0; i < rays; ++i) {
                const a = turn + i * 6.2831853 / rays + (dice(i + 3) - 0.5) * 0.45 + (k > 1 ? (dice(i * 7 + k) - 0.5) * 0.3 : 0)
                const r = rings[k] * (k === 3 ? 1 : 0.75 + 0.5 * dice(i * 13 + k * 5))
                at[k].push(Qt.point(poke.x + Math.cos(a) * r, poke.y + Math.sin(a) * r))
            }
        }
        const list = []
        for (let k = 0; k < rings.length - 1; ++k)
            for (let i = 0; i < rays; ++i) {
                const n = (i + 1) % rays, corner = [at[k][i], at[k + 1][i], at[k + 1][n], at[k][n]]
                const x0 = Math.max(-m, Math.min(...corner.map(p => p.x)) - 6), x1 = Math.min(w + m, Math.max(...corner.map(p => p.x)) + 6)
                const y0 = Math.max(-m, Math.min(...corner.map(p => p.y)) - 6), y1 = Math.min(h + m, Math.max(...corner.map(p => p.y)) + 6)
                if (x1 - x0 < 6 || y1 - y0 < 6) continue
                const dx = (x0 + x1) / 2 - poke.x, dy = (y0 + y1) / 2 - poke.y, away = Math.max(1, Math.hypot(dx, dy)), salt = list.length * 11
                list.push({ x: x0, y: y0, w: x1 - x0, h: y1 - y0, a: corner[0], b: corner[1], c: corner[2], d: corner[3],
                            vx: dx / away * (50 + 210 * dice(salt + 1)), vy: dy / away * 140 - 60 - 240 * dice(salt + 2),
                            spin: (dice(salt + 3) - 0.5) * 340, wait: away / diag * 0.16 })
            }
        pieces = list
    }

    Repeater {
        model: shards.pieces
        delegate: Item {
            id: piece
            required property var modelData
            readonly property real since: Math.max(0, shards.t - modelData.wait)
            x: modelData.x + modelData.vx * since
            y: modelData.y + modelData.vy * since + 1400 * since * since
            width: modelData.w
            height: modelData.h
            rotation: modelData.spin * since
            ShaderEffect {
                anchors.fill: parent
                readonly property var source: shards.source
                readonly property real reach: shards.reach
                readonly property point at: Qt.point(piece.modelData.x, piece.modelData.y)
                readonly property size area: Qt.size(width, height)
                readonly property point a: piece.modelData.a
                readonly property point b: piece.modelData.b
                readonly property point c: piece.modelData.c
                readonly property point d: piece.modelData.d
                readonly property point poke: shards.poke
                readonly property vector4d src: Qt.vector4d(-shards.m, -shards.m, shards.width + 2 * shards.m, shards.height + 2 * shards.m)
                fragmentShader: "qrc:/App/src/ui/shaders/manga_shard.frag.qsb"
            }
        }
    }
}
