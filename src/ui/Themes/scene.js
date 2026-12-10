.pragma library

// what the themes paint on a Stage, in its own points; t is its moment

const TAU = Math.PI * 2
const mix = (a, b, k) => a + (b - a) * k
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))
const ease = k => k * k * (3 - 2 * k)
const wrap = q => ((q % 1) + 1) % 1
function rnd(seed) {
    const s = Math.sin(seed * 127.1 + 311.7) * 43758.5453
    return s - Math.floor(s)
}

// the part of a picture, 0 to 1, that fills w by h; x and y are its middle, zoom 1 its whole width
// what is painted from row on (0 to 1) stays low points down where there is picture enough above it
function view(picture, w, h, o = {}) {
    const wide = Math.min(1, 1 / (o.zoom ?? 1)), tall = wide * picture.width / picture.height * h / w
    const k = tall > 1 ? 1 / tall : 1, top = Math.min((o.y ?? 0.5) - tall * k / 2, (o.row ?? 1) - (o.low ?? 0) / h * tall * k)
    return [clamp((o.x ?? 0.5) - wide * k / 2, 0, 1 - wide * k), clamp(top, 0, 1 - tall * k), wide * k, tall * k]
}

// where a point of a picture (in its own pixels) lands on a stage that shows it with these options
function at(stage, id, o = {}) {
    const p = stage.pictureSize(id), v = view(p, stage.width, stage.height, o)
    return (x, y) => [(x / p.width - v[0]) / v[2] * stage.width, (y / p.height - v[1]) / v[3] * stage.height]
}

// dark is the night and glow the lamps, 0 to 1; bolt paints the lightning, dim until flash
function plate(stage, id, t, o) {
    const w = stage.width, h = stage.height
    stage.plate({ pic: id, w: w, h: h, view: view(stage.pictureSize(id), w, h, o), t: t, run: o.run ?? 0.035, soft: o.soft,
                  shader: o.bolt ? "storm" : "scene", dark: o.dark ?? 0, glow: o.glow ?? 0.35, flash: o.flash ?? 0 })
}

function bolt(t) {
    const c = t % 5.2, f = a => Math.max(0, 1 - Math.abs(c - a) * 9)
    return Math.min(1, f(1.1) + f(1.34) * 0.7 + f(3.9))
}

function fx(stage, shader, t, u, o = {}) {
    stage.plate({ shader: shader, x: o.x, y: o.y, w: o.w, h: o.h, t: t, fade: o.fade, u: Object.assign({ px: [o.w ?? stage.width, o.h ?? stage.height] }, u) })
}

function petals(stage, t, n, o = {}) {
    const all = []
    for (let i = 0; i < n; i++) {
        const r = k => rnd(i * 9.7 + k), v = 0.5 + r(1) * 0.8
        const y = ((r(2) + t * 0.055 * v) % 1.15) * stage.height - 12
        const x = ((r(3) * 1.3 + t * 0.03 * v + 0.02 * Math.sin(t * 1.1 + i)) % 1.25) * stage.width - 30
        all.push([x + Math.sin(t * 0.9 + i * 2) * 16, y, (7 + r(4) * 8) * (o.k ?? 1), t * (0.6 + r(5)) + i, 1, 0.95])
    }
    stage.dots(all, { fill: o.fill ?? [0.96, 0.74, 0.76], rim: o.rim ?? [0.55, 0.22, 0.30] })
}

function snow(stage, t, k, wind = 0) {
    const flakes = []
    for (let i = 0; i < 150 * k; i++) {
        const r = q => rnd(i * 7.3 + q), v = 0.5 + r(1) * 0.7, y = (r(2) + t * 0.075 * v) % 1.1
        flakes.push([(((r(3) + 0.012 * Math.sin(t * 0.8 + i) + wind * 0.12 * t * v * 0.3) % 1.1 + 1.1) % 1.1 - 0.05) * stage.width + Math.sin(t * 0.5 + i * 2) * 9, y * stage.height - 8, 2.5 + r(4) * r(4) * 7, 0, 0, 0.95])
    }
    stage.dots(flakes, { fill: [1, 1, 1], rim: [0.62, 0.70, 0.80] })
}
// what the time of year sends through the air, by World.season; nothing in summer
function season(stage, t, name, k) {
    if (name === "spring") petals(stage, t, Math.round(34 * k))
    else if (name === "autumn") petals(stage, t, Math.round(26 * k), { fill: [0.80, 0.36, 0.14], rim: [0.40, 0.14, 0.06], k: 1.2 })
    else if (name === "winter") snow(stage, t, 0.47 * k)
}

// the haze that far water fades into
const air = night => night ? [0.17, 0.30, 0.44] : [0.62, 0.75, 0.76]
const LIFE = 7.6
// a wave's share of its life to its share of its poses, slow, then held, then fast
const WAY = [[0, 0], [0.18, 0.17], [0.36, 0.36], [0.52, 0.52], [0.64, 0.655], [0.72, 0.76], [0.785, 0.86], [0.835, 0.93], [0.90, 1], [1, 1]]
function way(p) {
    for (let i = 1; i < WAY.length; i++)
        if (p <= WAY[i][0]) return mix(WAY[i - 1][1], WAY[i][1], (p - WAY[i - 1][0]) / (WAY[i][0] - WAY[i - 1][0]))
    return 1
}

function heroes(t, o) {
    const all = [], life = o.life ?? LIFE, gap = o.gap ?? life * 0.60, n = o.at.length
    for (let i = Math.floor(t / gap) + 1; i > t / gap - 3; i--) {
        const p = (t - i * gap) / life
        if (p >= 0 && p < 1.18) all.push(Object.assign({ i: i, p: p }, o.at[((i % n) + n) % n]))
    }
    return all.sort((a, b) => a.i - b.i)
}

// foot, horizon in stage heights, night 0 to 1, life, gap in s; at x in widths, turn from right
function sea(stage, t, o) {
    const w = stage.width, h = stage.height, foot = o.foot * h, line = o.horizon * h, night = o.night ?? 0, z = o.size, up = o.light?.up, low = o.light?.low ?? [1, 1, 1]
    if (night < 1) {
        const tall = line / w / 0.10625
        stage.plate({ pic: "sky", w: w, h: line + 1, view: [0, Math.max(0, 1 - tall), 1, Math.min(1, tall)], run: 0, mul: up })
    }
    if (night > 0) {
        const m = o.moon ?? h * 0.30, b = w * 0.46
        stage.plate({ pic: "sky-night", w: w, h: line + 1, run: 0, fade: night, mul: up })
        if (o.light) stage.plate({ shader: "moon", x: w * 0.60 - m * 0.9, y: line * 0.62 - m * 0.9, w: m * 1.8, h: m * 1.8, run: 0, fade: night, u: { q: o.light.moon } })
        else stage.plate({ pic: "moon", x: w * 0.735 - m / 2, y: line * 0.46 - m / 2, w: m, h: m, run: 0, fade: night })
        stage.plate({ pic: "hills", x: w - b, y: line - b * 0.1446 + 1, w: b, h: b * 0.1446, run: 0, fade: night })
    }
    stage.plate({ pic: "sea-far", shader: "far", y: line, w: w, h: h - line, view: [t * 0.0035, 0, w / h * 0.10, 1], t: t, run: 0,
                  mul: (night ? [0.72, 0.84, 1] : [1.02, 1.03, 1.02]).map((c, i) => c * low[i]) })
    o.far?.()

    // each board covers the last one's cut end with its own round side, so turned rows start right
    const rank = (y, s, slow, ph, turn, look) => {
        const step = s * 0.80, n = Math.ceil(w / step) + 1
        for (let i = 0; i <= n; i++) {
            const j = i - 0.35 + Math.sin(t * 0.33 + ph * 9) * 0.02
            stage.puppet(Object.assign({ id: "surf", x: turn ? w - j * step - s * 0.72 : j * step - s * 0.28,
                                         y: y + (rnd(i * 5.1 + ph) - 0.5) * s * 0.03, s: s * (1 + (rnd(i * 3.7 + ph) - 0.5) * 0.10),
                                         q: wrap(t / slow + i * 0.37 + ph), t: t, run: 0.010, claw: 0.0016, turn: turn, mul: low }, look))
        }
    }
    const haze = air(night).map((c, i) => c * low[i])
    rank(line + (foot - line) * 0.58, z * 1.15, 6.4, 0.1, 0, { tint: 0.52, ink: haze })
    rank(foot + z * 0.02, z * 1.7, 5.6, 0.5, 1, { tint: 0.24, ink: haze })

    const big = heroes(t, o), drops = []
    for (const e of big) {
        const id = e.turn ? "wave-left" : "wave", s = z * (e.k ?? 1) * (e.turn ? 0.96 : 1), dir = e.turn ? -1 : 1
        const sink = ease(clamp((e.p - 0.84) / 0.22)) * s * 0.17 + (1 - ease(Math.min(1, e.p / 0.12))) * s * 0.05
        const x = e.x * w - s / 2 + dir * (e.p - 0.5) * s * 0.30
        stage.puppet({ id: id, x: x, y: foot + sink, s: s, mul: low, q: way(Math.min(1, e.p)), t: t, run: 0.026,
                       claw: 0.0024 + 0.002 * ease(clamp((e.p - 0.5) * 2)), gone: Math.max(0, (e.p - 0.88) * 2.6) })
        e.hit = { x: x + (e.turn ? 0.10 : 0.84) * s, y: foot - s * 0.02, s: s, dir: dir }
    }
    for (const e of big) {
        const x = e.hit.x, y = e.hit.y, s = e.hit.s, dir = e.hit.dir, a = (e.p - 0.795) / 0.30, b = (e.p - 0.845) / 0.27
        if (a > 0 && a < 1)
            stage.puppet({ id: "splash", x: x - s * 0.40, y: y + s * 0.07, s: s * 0.80, q: a, t: t, run: 0.03, claw: 0.003,
                           turn: dir < 0, gone: Math.max(0, (a - 0.55) * 1.5) })
        if (b > 0 && b < 1)
            stage.puppet({ id: "splash", x: x - s * 0.26 + dir * s * 0.24, y: y + s * 0.07, s: s * 0.52, q: b, t: t, run: 0.03, claw: 0.003,
                           turn: dir > 0, gone: Math.max(0, (b - 0.55) * 1.5) })
        const since = (e.p - 0.80) * (o.life ?? LIFE)
        if (since > 0 && since < 2.4)
            for (let i = 0; i < 46; i++) {
                const r = k => rnd(e.i * 31 + i * 7.3 + k), d = since - r(3) * 0.25
                if (d <= 0) continue
                const vx = (r(1) - 0.42) * s * dir, vy = -(0.35 + r(2) * 0.95) * s
                const X = x + (r(4) - 0.5) * s * 0.2 + vx * d * 0.8, Y = y + vy * d + s * 0.95 * d * d
                if (Y < y + s * 0.1) drops.push([X, Y, (2.2 + r(5) * r(5) * 7.5) * s / 330])
            }
        if (e.p > 0.5 && e.p < 0.86)
            for (let i = 0; i < 12; i++) {
                const r = k => rnd(e.i * 17 + i * 3.1 + k), c = (t * 0.7 + r(1)) % 1
                drops.push([x - dir * s * (0.30 - 0.34 * c * (0.6 + r(2))), foot - s * (0.46 - 0.5 * c * c) * (1.12 - 0.35 * r(3)),
                            (1.8 + r(4) * 3.2) * s / 330, 0, 0, Math.min(1, (e.p - 0.5) * 12) * (1 - c)])
            }
    }
    stage.dots(drops)
    // the row in front hides every wave's foot
    rank(h + z * 0.035, z * 2.05, 4.9, 0.8, 0, { run: 0.014 })
}
