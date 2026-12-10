.pragma library
.import "../scene.js" as Scene

// up raises the surf by that many points as the tide comes in
function side(stage, t, k, up = 0) {
    const h = stage.height, z = 128 * k
    for (const [y, sc, sp, ph, tint, turn] of [[-34, 1.05, 6, 0.1, 0.45, 1], [-8, 1.25, 5, 0.5, 0.22, 0], [16, 1.5, 4.4, 0.8, 0, 1]])
        for (let i = -1; i < 2; i++)
            stage.puppet({ id: "surf", x: i * z * sc * 0.78 - 26 * k * ph, y: h - up + y * k, s: z * sc, q: Scene.wrap(t / sp + i * 0.37 + ph), t: t, run: 0.012,
                           claw: 0.002, turn: turn, tint: up > 0 ? tint + 0.25 : tint, ink: [0.10, 0.24, 0.40] })
}
const lit = (a, b, k) => a.map((c, i) => Scene.mix(c, b[i], k))
// the light of hour, weather and the app's mood {swell, trouble, joy}, up on the sky, low on the rest
function light(world, mood, night) {
    const under = Scene.clamp(-world.sun / 9), low_ = Scene.clamp(1 - world.sun / 20) * (night ? 1 - Scene.clamp((-world.sun - 3) / 9) : 1)
    let up = lit([1, 1, 1], world.rising ? [0.98, 0.84, 0.90] : [0.98, 0.76, 0.74], low_), low = lit([1, 1, 1], world.rising ? [1.08, 0.94, 0.88] : [1.14, 0.88, 0.68], low_)
    if (!night) { up = lit(up, [0.60, 0.62, 0.86], under); low = lit(low, [0.80, 0.76, 0.92], under) }
    const grey = ({ clouds: 0.35, fog: 0.4, rain: 0.6, snow: 0.35, storm: 0.85 })[world.weather] ?? 0, dim = Math.max(grey, mood.trouble)
    up = lit(up, night ? [0.55, 0.60, 0.72] : [0.62, 0.68, 0.76], dim)
    low = lit(low, night ? [0.62, 0.66, 0.76] : [0.72, 0.78, 0.84], dim * 0.8)
    up = lit(up, [1.10, 1.02, 0.86], mood.joy * 0.8)
    low = lit(low, [1.12, 1.04, 0.88], mood.joy * 0.8)
    return { up: up, low: low, dark: night ? 0.95 - 0.2 * Scene.clamp((world.sun + 4) / 8) : 0, night: night, moon: world.moon, world: world, mood: mood }
}
function strip(stage, t, l) {
    const m = l.mood, w = stage.width, h = stage.height, flash = m.trouble > 0 || l.world.weather === "storm" ? Scene.bolt(t) * Math.max(m.trouble, 0.7) : 0
    Scene.sea(stage, t, { foot: 0.90 - 0.05 * m.swell, horizon: 0.42 - 0.05 * m.swell, size: h * (1.26 + 0.40 * Math.max(m.swell, m.trouble)), night: l.night ? 1 : 0, moon: moonShows(l) ? undefined : 0,
                          at: [{ x: 0.56 }, { x: 0.80, turn: 1, k: 0.95 }, { x: 0.50, k: 0.84 }, { x: 0.90, turn: 1, k: 0.9 }], light: l,
                          far: () => { if (m.trouble > 0.02) tempest(stage, t, m.trouble, l.night); feast(stage, t, l) } })
    outside(stage, t, l)
    if (flash > 0) stage.plate({ tint: 1, ink: [0.93, 0.95, 1], fade: flash * 0.22, run: 0 })
}
function tempest(stage, t, k, night) {
    const w = stage.width, h = stage.height, x = w * 0.50
    Scene.fx(stage, "rain", t, { q: k, spot: [0.18, 0.62], c1: night ? [0.60, 0.68, 0.78] : [0.10, 0.17, 0.28], c2: [0.045, 0.075, 0.13] }, { x: x, w: w - x, h: h * 0.46, fade: Math.min(1, k * 1.3) })
    const f = Scene.bolt(t)
    if (f > 0.05) Scene.fx(stage, "bolt", t, { q: Math.min(1, f * 1.5) * k, turn: Math.floor(t / 1.3) % 7 }, { x: w * (0.60 + 0.26 * Scene.rnd(Math.floor(t / 1.3))), w: h * 0.42, h: h * 0.42 })
}
function outside(stage, t, l) {
    const now = l.world, w = stage.width, h = stage.height
    if (now.weather === "rain" || now.weather === "storm")
        Scene.fx(stage, "rain", t, { q: 0.35 + 0.6 * now.fall, spot: [0.06 + 0.4 * now.wind, now.weather === "storm" ? 0.5 : 0.3], c1: l.night ? [0.66, 0.74, 0.84] : [0.10, 0.17, 0.28], c2: [0.06, 0.10, 0.17] })
    else if (now.weather === "snow" || now.feast === "christmas" || now.feast === "solstice") Scene.snow(stage, t, now.weather === "snow" ? 0.4 + 0.6 * now.fall : 0.45, now.wind)
    else if (now.weather === "fog")
        for (const [y, tall, k, way] of [[0.30, 0.42, 0.80, 1], [0.58, 0.36, 0.66, -1], [0.08, 0.30, 0.5, -1]])
            stage.plate({ x: -w * 0.1 + way * Math.sin(t * 0.05 + y * 9) * w * 0.06, y: h * y, w: w * 1.2, h: h * tall, tint: 1, ink: l.night ? [0.28, 0.36, 0.48] : [0.95, 0.92, 0.84], soft: [0.5, 0.5], fade: k, run: 0 })
}
function feast(stage, t, l) {
    const w = stage.width, h = stage.height, day = l.world.feast
    if (day === "newyear")
        for (let n = 0; n < 4; n++) {
            const life = 2.6, age = (t + n * 0.65) % life / life, i = Math.floor((t + n * 0.65) / life) * 4 + n, r = q => Scene.rnd(i * 13.7 + q), sparks = []
            const x = w * (0.30 + 0.64 * r(1)), y = h * (0.10 + 0.20 * r(2)), big = h * (0.30 + 0.20 * r(3)), rise = age < 0.22
            if (rise) sparks.push([x, Scene.mix(h * 0.46, y, age / 0.22), 4])
            else
                for (let s = 0; s < 72; s++) {
                    const k = (age - 0.22) / 0.78, ring = [1, 0.72, 0.44][s % 3], a = s / 72 * Scene.TAU * 3, out = big * ring * (1 - Math.pow(1 - k, 3))
                    sparks.push([x + Math.cos(a) * out, y + Math.sin(a) * out + k * k * h * 0.07, (1 - k) * 6 * (h / 200) + 1.4, 0, 0, 1 - k * k])
                }
            const colour = [[1, 0.80, 0.36], [0.92, 0.30, 0.18], [0.98, 0.95, 0.86], [0.42, 0.72, 0.82]][i % 4]
            stage.dots(sparks, { fill: colour, rim: l.night ? colour : [0.20, 0.10, 0.12] })
        }
    else if (day === "obon" || day === "halloween")
        for (let i = 0; i < 11; i++) {
            const r = q => Scene.rnd(i * 5.9 + q), near_ = i / 10, s = h * (0.13 + 0.17 * near_), x = ((r(1) + t * 0.004 * (0.5 + near_)) % 1.1 - 0.05) * w
            Scene.fx(stage, "lamp", t, { q: 1, turn: i, glow: l.night ? 1 : 0.4 }, { x: x, y: h * (0.40 + 0.24 * near_) - s * 0.6 + Math.sin(t * 1.1 + i) * 1.6, w: s, h: s })
        }
    else if (day === "lanterns" || day === "spring") {
        const s = h * 0.44, n = Math.ceil(w / (s * 1.9))
        for (let i = 0; i <= n; i++)
            Scene.fx(stage, "lamp", t, { q: 0, turn: i, glow: l.night ? 1 : 0.35 }, { x: (i + 0.2) * s * 1.9 + Math.sin(t * 0.8 + i * 1.7) * 3, y: -s * (0.10 + 0.22 * (i % 2)), w: s * 0.8, h: s })
        Scene.petals(stage, t, 12, { fill: [0.93, 0.42, 0.46], rim: [0.52, 0.10, 0.16] })
    }
}
// only what is touched moves, so t mostly stands still while now runs
function block(stage, id, t, l, o, now) {
    stage.plate({ pic: id, shader: "print", view: Scene.view(stage.pictureSize(id), stage.width, stage.height, o), t: t, run: o.run ?? 0.03, claw: 0.0016,
                  dark: l.dark, u: { c1: l.up, c2: l.low }, flash: l.mood.trouble > 0 ? Scene.bolt(t) * l.mood.trouble : 0 })
    const at = o.moon ? moonOn(o.of, stage.width, stage.height, l) : null
    if (at) moon(stage, l, ...at)
    outside(stage, now, l)
}
const LIBRARY = { of: "library", y: 0.46, moon: [0.36, 0.33] }, HISTORY = { of: "history", y: 0.60, moon: [0.24, 0.30] }, SETTINGS = { of: "settings", y: 0.24, moon: [0.62, 0.24] }
// clouds hide it, and near the new moon only a dark hole would be left
function moonShows(l) { return !["rain", "storm", "fog"].includes(l.world.weather) && (l.world.feast === "midautumn" || l.moon > 0.1 && l.moon < 0.9) }
function moonOn(scene, w, h, l) {
    if (!l.night || !moonShows(l)) return null
    if (scene === "browse") return [w * 0.60, (0.42 - 0.05 * l.mood.swell) * h * 0.62, h * 0.30 * 0.6]
    const at = ({ library: LIBRARY, history: HISTORY, settings: SETTINGS, downloads: SETTINGS, logs: SETTINGS })[scene]?.moon
    return at ? [at[0] * w, at[1] * h, h * (l.world.feast === "midautumn" ? 0.30 : 0.235)] : null
}
function boatOn(stage) {
    const p = stage.pictureSize("ushibori"), on = Scene.at(stage, "ushibori", LIBRARY)
    const from = on(0.137 * p.width, 0.42 * p.height), to = on(0.36 * p.width, 0.85 * p.height)
    return Qt.rect(from[0], from[1], to[0] - from[0], Math.min(to[1], stage.height) - from[1])
}
function moon(stage, l, x, y, r) { stage.plate({ shader: "moon", x: x - r * 1.5, y: y - r * 1.5, w: r * 3, h: r * 3, run: 0, u: { q: l.world.feast === "midautumn" ? 0.5 : l.moon } }) }
function library(stage, t, l, now) { block(stage, "ushibori", t, l, LIBRARY, now) }
function history(stage, t, l, now) { block(stage, "kanazawa", t, l, HISTORY, now) }
function statistics(stage, t, l, now) { block(stage, "naruto", t, l, { y: 0.74, run: 0.05 }, now) }
function settings(stage, t, l, now) { block(stage, "naruto", t, l, SETTINGS, now) }
function rail(stage, t, night) {
    const h = stage.height, z = 260
    for (const [y, k, sp, ph, tint, turn] of [[h + 6, 1.2, 6.2, 0.2, 0.58, 1], [h + 28, 1.35, 5, 0.7, 0.36, 0]])
        for (let i = -1; i < 3; i++)
            stage.puppet({ id: "surf", x: i * z * k * 0.78 - 40, y: y, s: z * k, q: Scene.wrap(t / sp + i * 0.37 + ph), t: t, run: 0.012, turn: turn,
                           tint: tint, ink: night ? [0.09, 0.16, 0.27] : [0.86, 0.85, 0.76] })
}
function pair(stage, t, night) {
    Scene.sea(stage, t, { foot: 0.92, horizon: 0.30, size: stage.height * 1.7, at: [{ x: 0.5 }, { x: 0.62, turn: 1 }], night: night ? 1 : 0 })
}
function waterfall(stage, t, night, done = 0.62) {
    const w = stage.width, h = stage.height, up = done + 0.015 * Math.sin(t * 0.8), z = w * 0.62, y = Scene.mix(h * 0.98, h * 0.40, up), drops = []
    Scene.plate(stage, "waterfall", t, { y: 0.5, dark: night ? 0.8 : 0, run: 0.06, zoom: h / w / 1.55 })
    for (let i = 0; i < 40; i++) {
        const r = k => Scene.rnd(i * 3.3 + k), c = (t * (0.7 + r(1) * 0.5) + r(2)) % 1
        drops.push([w * 0.47 + (r(3) - 0.5) * z * 1.2 * (0.5 + c), y + z * 0.42 - Math.sin(c * 3.1) * (24 + 46 * r(4)) + c * c * 60, 3 + r(5) * 6, 0, 0, 1 - c])
    }
    stage.puppet({ id: "koi", x: w * 0.47 - z / 2 + Math.sin(t * 0.7) * 9, y: y + z * 0.9, s: z, q: (t * 0.62) % 1, t: t, run: 0, claw: 0 })
    stage.dots(drops)
}
// all is {lane, k, goal, status, leapt, sunk} by key, dt the time since the last frame
function shoal(stage, t, dt, night, all) {
    const w = stage.width, h = stage.height, o = { y: 0.5, zoom: h / w / 1.55 }, keys = Object.keys(all), drops = [], spots = []
    Scene.plate(stage, "waterfall", t, Object.assign({ dark: night ? 0.8 : 0, run: 0.06 }, o))
    const on = Scene.at(stage, "waterfall", o), top = on(0, 330)[1], foot = on(0, 1180)[1], pool = on(0, 1560)[1], left = on(330, 0)[0], right = on(770, 0)[0]
    const z = w * Math.max(0.20, 0.60 / Math.sqrt(Math.max(1, keys.length)))
    // the lowest are the nearest, so they are painted last
    keys.sort((a, b) => all[b].k - all[a].k)
    for (const key of keys) {
        const c = all[key], r = n => Scene.rnd(c.lane * 7.7 + n), lane = keys.length === 1 ? 0.45 : (c.lane * 0.618 + 0.22) % 1, x = Scene.mix(left, right, 0.08 + 0.84 * lane)
        c.k += (c.goal - c.k) * Math.min(1, dt * 1.6)
        const swims = c.status === 1, d = c.leapt >= 0 ? (t - c.leapt) / 2.1 : 0, s = c.sunk >= 0 ? (t - c.sunk) / 2 : 0
        if (d >= 1 || s >= 1) { c.gone = true; continue }
        let y = Scene.mix(foot, top, c.k) + Math.sin(t * 0.8 + c.lane) * h * 0.008, X = x + Math.sin(t * 0.7 + c.lane * 2) * z * 0.05, size = z
        if (d > 0) {
            const u = Scene.clamp((d - 0.28) / 0.72, 0, 1), low = Scene.mix(foot, top, 1) + h * 0.03 + h * 0.17 * Math.sin(Math.min(1, d / 0.28) * 1.57)
            size = z * (1 + 0.55 * Math.sin(u * 3.14))
            X = Scene.mix(x, Scene.mix(left, right, 0.36), Scene.ease(u))
            y = Scene.mix(low, top, u) - Math.sin(u * 3.14) * Math.max(0, (low + top) / 2 - size * 0.95)
        }
        else if (!swims) {
            c.k = Math.min(c.k, c.goal)
            y = pool - (keys.length > 1 ? r(2) * h * 0.10 : 0) + Math.sin(t * 0.5 + c.lane) * h * 0.004
            X = Scene.mix(w * 0.18, w * 0.82, lane)
            size = z * 0.72
        }
        const failed = c.status === 3
        stage.puppet({ id: "koi", x: X - size / 2, y: y + size * 0.9, s: size, q: failed ? 0.1 : (t * (swims ? 0.62 : 0.24) + r(1)) % 1, t: t, run: 0, claw: 0, turn: c.lane % 2,
                       tint: failed ? 0.55 : c.status === 1 || d > 0 ? 0 : 0.28, ink: failed ? [0.30, 0.36, 0.42] : [0.16, 0.34, 0.44], fade: 1 - s, gone: d > 0.86 ? (d - 0.86) * 6 : 0 })
        spots.push([key, X, y, size])
        if (swims || d > 0)
            for (let i = 0; i < (d > 0 ? 64 : 26); i++) {
                const q = n => Scene.rnd(i * 3.3 + c.lane * 11 + n), e = (t * (0.7 + q(1) * 0.5) + q(2)) % 1
                drops.push([X + (q(3) - 0.5) * size * (d > 0 ? 2.2 : 1.2) * (0.5 + e), y + size * 0.42 - Math.sin(e * 3.1) * size * (0.12 + 0.24 * q(4)) + e * e * size * 0.3, (2 + q(5) * 5) * Math.sqrt(size / (w * 0.6)), 0, 0, 1 - e])
            }
    }
    stage.dots(drops)
    return spots
}
// since is the seconds since the wait began
function loading(stage, since, night) {
    Scene.sea(stage, since + 2.6, { foot: 0.86, horizon: 0.36, size: Math.min(stage.width * 0.82, stage.height * 1.7), at: [{ x: 0.46 }, { x: 0.56, turn: 1 }], life: 5.4, gap: 3.5,
                                    night: night ? 1 : 0 })
}
function failure(stage, t) {
    const rain = []
    Scene.plate(stage, "storm", t, { y: 0.38, bolt: 1, flash: Scene.bolt(t) })
    for (let i = 0; i < 70; i++) {
        const c = (t * 1.6 + Scene.rnd(i)) % 1
        rain.push([Scene.rnd(i + 9) * stage.width * 1.1 - c * 40, c * stage.height, 2.2, 0, 0, 0.55])
    }
    stage.dots(rain)
}
function finale(stage, t) {
    Scene.plate(stage, "dragon", t, { y: 0.42, zoom: 1.02 + 0.015 * Math.sin(t * 0.4), x: 0.5 + 0.01 * Math.sin(t * 0.3), run: 0.06 })
    Scene.petals(stage, t, 46, { fill: [0.86, 0.30, 0.24], rim: [0.35, 0.08, 0.08], k: 1.5 })
}
// the page turn's wave, its length for width w and where its tail is at k, 0 to 1
const long = w => 2300 * w / 1378
function tail(w, k) {
    const e = k < 0.5 ? 2 * k * k * 0.9 + 0.1 * k : 1 - (2 * (1 - k) * (1 - k) * 0.9 + 0.1 * (1 - k))
    return -long(w) * 0.82 + e * (w + long(w) * 0.82)
}
function passed(w, k) { return Scene.clamp(tail(w, k) + long(w) * 0.37, 0, w) }
function turn(stage, k, t) {
    const w = stage.width, h = stage.height, f = w / 1378, x = tail(w, k), drops = []
    stage.puppet({ id: "wave", pic: "wave-long", x: x, y: h + 150 * f, s: long(w), q: 0.46 + 0.30 * k, t: t * 2, run: 0.06, claw: 0.004 })
    for (let i = 0; i < 90; i++) {
        const r = q => Scene.rnd(i * 5.7 + q)
        drops.push([x + long(w) * 0.70 + (r(1) * 330 * (0.4 + k) - 60) * f, (40 + r(2) * 620 + 160 * k * r(3)) * h / 900, (5 + r(4) * 20) * f])
    }
    stage.dots(drops)
}
// since is in seconds
function hidden(stage, since) {
    const t = since, h = stage.height, f = stage.width / 1440, k = t / 5.2, d = t - 3.95, r = (i, n) => Scene.rnd(i * 7.3 + n * 3.1), drops = []
    const falls = a => 1100 * f * Math.pow(Math.max(0, a - 0.46) / 0.54, 2)
    stage.puppet({ id: "wave", pic: "wave-long", x: (-260 + 260 * k) * f, s: 1500 * f, q: Scene.way(Scene.clamp(0.12 + k * 0.86)), t: t, run: 0.04, claw: 0.004,
                   y: h + (5 + 1500 * Math.pow(Math.max(0, t - 3.62), 2) + 260 * Math.pow(1 - Scene.clamp(k / 0.16), 2)) * f })
    for (const [at, dur, x, s, turn] of [[0.16, 1.35, 1010, 760, 1], [0, 1.6, 560, 1240, 0]]) {
        const a = (d - at) / dur
        if (a > 0 && a < 1) stage.puppet({ id: "splash", x: x * f, y: h + 60 * f + falls(a), s: s * f, q: a, t: t, run: 0.03, claw: 0.003, turn: turn })
    }
    if (d > 0)
        for (let i = 0; i < 130; i++) {
            const e = d - r(i, 3) * 0.3, vx = (r(i, 1) - 0.46) * 1150, vy = -(480 + r(i, 2) * 1150), y = h + (vy * e + 1150 * e * e - 40) * f
            if (e > 0 && y < h + 30) drops.push([(1010 + (r(i, 4) - 0.5) * 380 + vx * e) * f, y, (6 + r(i, 5) * r(i, 5) * 26) * f])
        }
    stage.dots(drops)
}
// fade at a scene's top as a share of its height, px in a picture 1378 wide or past the words (low)
function rise(stage, px, low) { return [Math.max(px * stage.width / 1378, low * 1.5) / stage.height, 0] }
function emptyView(scene, low) {
    return { library: { y: 0.398 }, history: { y: 0.56, row: 0.3, low: low }, downloads: { y: 0.5, row: 0.12, low: low }, found: { y: 0.62 } }[scene]
}
function emptyPlate(stage, id, t, scene, low, px, o) { Scene.plate(stage, id, t, Object.assign({ soft: rise(stage, px, low) }, emptyView(scene, low), o)) }
function emptyLibrary(stage, t, night, low) {
    emptyPlate(stage, "lantern", t, "library", low, 190, { glow: 0.45 + 0.12 * Math.sin(t * 0.7), run: 0.05 })
    Scene.petals(stage, t * 0.7, 14, { fill: [0.98, 0.86, 0.66], rim: [0.55, 0.32, 0.22], k: 0.8 })
}
// a line of its clouds would strike the words out
function emptyHistory(stage, t, night, low) { emptyPlate(stage, "fuji", t, "history", low, 200, { dark: night ? 0.8 : 0, soft: rise(stage, 200, low * 1.45) }) }
function emptyDownloads(stage, t, night, low) { emptyPlate(stage, "golden-sea", t, "downloads", low, 190, { dark: night ? 0.8 : 0 }) }
function nothingFound(stage, t, night, low) { emptyPlate(stage, "whirlpools", t, "found", low, 190, { dark: night ? 0.8 : 0, run: 0.055 }) }

// heights is a 4x4 matrix of 16 samples across the width, x a share of it
function height(heights, x) {
    const at = Scene.clamp(x) * 15, i = Math.min(14, Math.floor(at)), of = n => heights["m" + (Math.floor(n / 4) + 1) + (n % 4 + 1)]
    return Scene.mix(of(i), of(i + 1), Scene.ease(at - i))
}
// water from the line top(x) gives, x a share of the width, down to the foot
function body(stage, t, top, ink, n = 48) {
    for (let i = 0; i < n; i++)
        stage.plate({ pic: "sea-far", x: stage.width * i / n - 0.5, y: top((i + 0.5) / n), w: stage.width / n + 1.5, h: stage.height, t: t, run: 0, tint: 1, ink: ink })
}
// deep water, by how far it has gone into the haze
const deep = (air, haze) => lit([0.075, 0.175, 0.300], air, haze)
// up is how high the flood stands, 0 to 1
function slosh(stage, t, up, heights, night) {
    const w = stage.width, h = stage.height, drops = [], air = Scene.air(night), z = h * 0.62
    const rank = (y, s, slow, ph, turn, swing, haze) => {
        const step = s * 0.62, n = Math.ceil(w / step) + 1, line = x => h * (1 - up) + y - height(heights, x) * swing
        body(stage, t, x => line(x) - s * 0.05, deep(air, haze))
        for (let i = 0; i <= n; i++) {
            const x = turn ? w - (i - 0.35) * step - s * 0.72 : (i - 0.35) * step - s * 0.28, mid = (x + s / 2) / w, lift = height(heights, mid) * swing
            stage.puppet({ id: "surf", x: x, y: line(mid) + s * 0.03, s: s * 1.04, sy: 1 + Math.min(0.6, Math.abs(lift) / s), q: Scene.wrap(t / slow + i * 0.37 + ph),
                           t: t, run: 0.02, claw: 0.002, turn: turn, tint: haze, ink: air })
            if (lift > h * 0.08)
                for (let d = 0; d < 7; d++) {
                    const r = k => Scene.rnd(i * 31 + d * 7.3 + k + Math.floor(t * 1.6)), a = (t * 1.6) % 1
                    drops.push([x + s * (0.2 + 0.6 * r(1)) + (r(2) - 0.5) * s * a, line(mid) - s * (0.25 + 1.1 * r(3) * a) + s * 1.1 * a * a, (3 + r(4) * 9) * s / 330, 0, 0, 1 - a])
                }
        }
    }
    rank(0, z * 0.62, 5.2, 0.1, 1, h * 0.36, 0.42)
    rank(z * 0.15, z * 0.80, 4.4, 0.5, 0, h * 0.39, 0.17)
    stage.dots(drops)
    rank(z * 0.36, z * 1.05, 3.9, 0.8, 1, h * 0.38, 0)
}
// since is in seconds
function splash(stage, since, x, s) {
    const k = since / 0.95, drops = []
    if (k <= 0 || k >= 1) return
    stage.puppet({ id: "splash", x: x - s / 2, y: stage.height + s * 0.10 + s * 0.35 * k * k, s: s, q: k, t: since, run: 0.03, claw: 0.003, gone: Math.max(0, (k - 0.55) * 1.6) })
    for (let i = 0; i < 26; i++) {
        const r = n => Scene.rnd(i * 7.3 + n), vx = (r(1) - 0.5) * s * 1.5, vy = -(0.6 + r(2) * 1.1) * s
        const y = stage.height + vy * since + s * 1.5 * since * since
        if (y < stage.height) drops.push([x + (r(3) - 0.5) * s * 0.3 + vx * since, y, (2 + r(4) * r(4) * 9) * s / 260])
    }
    stage.dots(drops)
}
// front 0 paints the water behind the bottle, 1 in front of it
function bay(stage, t, up, front, night) {
    const w = stage.width, h = stage.height, air = Scene.air(night)
    const row = (y, s, sp, ph, turn, haze) => {
        const line = h + y + (1 - up) * h * 0.6
        body(stage, t, () => line - s * 0.05, deep(air, haze), 1)
        for (let i = -1; i < w / (s * 0.6) + 1; i++) {
            const x = turn ? w - i * s * 0.6 - s * 0.7 : i * s * 0.6 - s * 0.28
            stage.puppet({ id: "surf", x: x, y: line + s * 0.03, s: s, q: Scene.wrap(t / sp + i * 0.37 + ph), t: t, run: 0.012, claw: 0.0016, turn: turn, tint: haze, ink: air })
        }
    }
    if (!front) row(-h * 0.24, h * 0.80, 5.6, 0.1, 1, 0.34)
    else row(-h * 0.06, h * 1.05, 4.8, 0.6, 0, 0)
}
