.pragma library
.import "../scene.js" as Scene

const TAU = Math.PI * 2
const WHOLE = [0, 0, 1, 1]
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))
const mix = (a, b, k) => a + (b - a) * k
const out = x => 1 - Math.pow(1 - clamp(x), 3)
const soft = x => { x = clamp(x); return x * x * (3 - 2 * x) }
const back = x => { x = clamp(x) - 1; return 1 + 2.4 * x * x * x + 1.4 * x * x }
const step = (x, e) => x >= e ? 1 : 0

// w, h in units of k points; since is seconds since the page opened, eyes an InkEyes
function canvas(stage, t, night, k, since, eyes) {
    return { stage: stage, t: t, night: night, k: k, since: since, w: stage.width / k, h: stage.height / k,
             // 0 to 1, how far a picture has spread, from delay on over long seconds
             wet: (delay, long) => out((since - delay) / long),
             gaze: (x, y) => eyes ? eyes.at(stage, x, y, t, k) : [0, 0] }
}

const INK = { ink: [0.07, 0.075, 0.092], moon: [1, 1, 1], deep: [0, 0, 0] }
const INK_NIGHT = { ink: [0.86, 0.84, 0.79], moon: [0.85, 0.83, 0.785], deep: [0.055, 0.055, 0.062] }
const inks = c => c.night ? INK_NIGHT : INK
// mode 2 hides what lies behind, its bare parts paper by day and moonlit by night
const solid = c => c.night ? { mode: 2, c2: [0.84, 0.82, 0.775], c3: [0.062, 0.062, 0.07] } : { mode: 2, c2: [0.958, 0.932, 0.882], c3: [0.07, 0.075, 0.092] }

// each way of moving as its shader and the shader's mode number
const HOW = { still: ["ink", 0], breathes: ["ink", 1], rain: ["ink", 2], tail: ["ink", 3], pines: ["ink", 4], stream: ["ink", 5], clouds: ["ink", 6],
              hills: ["ink", 7], circles: ["ink", 8], sways: ["ink", 9], puppies: ["ink", 10], dragon: ["ink_dragon", 0],
              tiger: ["ink_tiger", 0], blind: ["ink_blind", 0], shape: ["ink_wash", 0], waterfall: ["ink_wash", 1], storm: ["ink_wash", 2],
              written: ["ink_wash", 3], brush: ["ink_wash", 4], rings: ["ink_wash", 5], falling: ["ink_wash", 6], carp: ["ink_wash", 7] }

function paint(c, picture, how, o = {}) {
    const k = c.k, w = o.w ?? c.w, h = o.h ?? c.h, view = o.v ?? WHOLE, [shader, turn] = HOW[how], all = inks(c), night = c.night ? o.night ?? 1 : 0
    c.stage.plate({ pic: picture, shader: shader, x: (o.x ?? 0) * k, y: (o.y ?? 0) * k, w: w * k, h: h * k, view: view, t: c.t, run: o.run ?? 0, fade: o.fade,
                    turn: turn, px: [w, h], box: view, spot: o.from ?? [0, 0.5], glow: o.g ?? 1, flash: o.reach ?? w / h + 0.6,
                    air: [o.k ?? 1, o.lit ?? 1, o.shut ?? 0], edge: o.edge, dark: o.mode ?? night, c1: o.c1 ?? all.ink,
                    c2: o.c2 ?? (night === 1 ? all.ink : all.moon), c3: o.c3 ?? all.deep, jig: o.jig, lw: o.lw, jam: o.jam })
}
// the part of a picture from x, y, as wide as w of it, that fills W by H
function part(c, picture, x, y, w, W, H) {
    const p = c.stage.pictureSize(picture)
    return [x, y, w, w * p.width / p.height * H / W]
}
function dots(c, list, colour) {
    const ink = colour ?? inks(c).ink, k = c.k
    if (list.length > 0) c.stage.dots(list.map(d => [d[0] * k, d[1] * k, d[2] * k, d[3], d[4], d[5]]), { fill: ink, rim: ink })
}
const blink = t => { const c = t % 6.7; return clamp(Math.max(1 - Math.abs(c - 3.1) / 0.11, 1 - Math.abs(c - 3.42) / 0.10)) }

let opened = Date.now()
function open() { opened = Date.now() }
const fresh = () => Date.now() - opened < 800

// [scale, opacity] of a seal coming down, k 0 to 1
function stamped(k) {
    const q = clamp(k)
    return q < 0.6 ? [1.9 - 1.6 * q, q / 0.6] : [0.94 + 0.15 * (q - 0.6), 1]
}

function burst(x, y, age, seed, o = {}) {
    const all = []
    if (age < 0 || age > 0.9) return all
    for (let i = 0; i < (o.n ?? 30); i++) {
        const r = k => Scene.rnd(seed * 31 + i * 5.1 + k), a = (o.dir ?? -Math.PI / 2) + (r(1) - 0.5) * (o.wide ?? 2.6), v = (o.v ?? 460) * (0.25 + r(2))
        const k = out(age * 1.6) * 0.42, w = 1.6 * 0.42 * 3 * Math.pow(1 - clamp(age * 1.6), 2)
        all.push([x + Math.cos(a) * v * k, y + Math.sin(a) * v * k + 330 * age * age, (2 + r(3) * r(3) * (o.z ?? 17)) * 1.35,
                  Math.atan2(Math.sin(a) * v * w + 660 * age, Math.cos(a) * v * w), 0.25, clamp(2.4 - age * 2.8)])
    }
    return all
}
function snow(c, n, left = 0) {
    const all = [], t = c.t, gust = Math.sin(t * 0.23) * 0.5 + Math.sin(t * 0.61) * 0.5
    for (let i = 0; i < n; i++) {
        const r = k => Scene.rnd(i * 7.3 + k), v = 0.6 + r(1), y = (r(2) + t * 0.055 * v) % 1.1 * c.h - 8
        const x = Scene.wrap(r(3) + t * 0.016 * v + 0.02 * gust * v + 0.010 * Math.sin(t * 0.9 + i)) * (c.w - left) + left
        if (y < 172 && !(y < 46 && (x < 130 || x > c.w - 130))) all.push([x, y, 2 + r(4) * r(5) * 8, 0, 0, clamp((172 - y) / 50) * (0.45 + r(6) * 0.5)])
    }
    dots(c, all, c.night ? [0.90, 0.88, 0.83] : [0.985, 0.97, 0.94])
}
// flaps between the two poses of the sheet that have whole wings
function sparrow(c, x, y, z, i) {
    paint(c, "sparrows", "still", { x: x - z / 2, y: y - z / 2, w: z, h: z, v: [[2, 3][(i >> 1) % 2] / 5 + 0.002, 0, 0.196, 1] })
}

// once its pupils are dotted the dragon is gone until the next start
const dragon = { woken: false }
// x, y, z, wide, near (cut off at left), eyes for width w, head clear of buttons and tabs
function dragonEyes(w) {
    const z = clamp(w / 2024, 0.44, 0.68), wide = clamp(w - 420, 810 * z + 240, 1660 * z), y = 50 - 150 * z
    return { x: w - wide, y: y, z: z, wide: wide, near: 1660 * z - wide, eyes: [[w - 549 * z, y + 265 * z], [w - 446 * z, y + 243 * z]] }
}
function blindDragon(c, shake) {
    const { x, y, z, wide, near } = dragonEyes(c.w)
    // the mist ends short of the dragon's head
    const mist = clamp(((wide - 700 * z) / wide - 0.24) / 1.5, 0, 0.23)
    const at = { x: x + Math.sin(c.t * 71) * shake, y: y + Math.sin(c.t * 93) * shake * 0.6, w: wide, h: 525 * z, v: [near / 3400 / z, 0, wide / 3400 / z, 1],
                 g: c.wet(0, 0.75), from: [0.8, 0.5], reach: 3.4, jig: [0, 0, mist, 0], jam: [60, 60] }
    if (dragon.woken) paint(c, "magic-dragon-line", "dragon", Object.assign(at, { night: 1, k: 0.42, jig: [0, 0, mist, 1] }))
    else paint(c, "dragon", "dragon", Object.assign(at, { night: 2 }))
}
function hills(c) {
    paint(c, "hills", "hills", { v: part(c, "hills", 0.10, 0.10, 0.90, c.w, c.h * 0.98), h: c.h * 0.98, g: c.wet(0, 0.8), from: [0.6, 0.5], edge: [0.10, 0.06, 0.10, 0.16] })
}
// pines from left on, showing the picture from x, y and w of its width
function pines(c, tall, y, left = 0, x = 0, w = 1) {
    const wide = c.w - left
    paint(c, "pines", "pines", { x: left, w: wide, h: tall, v: part(c, "pines", x, y, w, wide, tall), g: c.wet(0, 0.7), from: [0.4, 0.5], reach: 4, k: c.night ? 0.75 : 1,
                                 edge: [left > 0 ? 0.24 : 0.04, 0.02, 0, 0.30] })
}
function browse(c, slim) {
    // the last of the small covers and its name end 820 from the left
    const t = c.t, k = back((c.since - 0.12) / 0.5), room = c.w - 856, w = slim ? 168 : Math.min(330, room)
    // crop to window width or the last dark clump stands alone; beside words, pale pines only
    if (slim) pines(c, c.h, 0.2, 0, 0, Math.min(1, c.w / 1378))
    else if (w >= 150) pines(c, 244, 0.1, 820, 0.06, 0.28)
    if (w >= 150) {
        // a low top leaves the corner to the window's buttons
        const x = slim ? c.w - 400 : c.w - w - Math.max(16, (room - w) * 0.25), y = slim ? 3 : 56
        paint(c, "tiger", "tiger", Object.assign({ x: x + (1 - k) * 120, y: y - Math.sin(clamp(k) * Math.PI) * w / 28, w: w, h: w * 711 / 1378, g: clamp(c.since / 0.12), reach: 9,
                                                   jig: [Math.sin(t * 7) * 0.09 * Math.max(0, Math.sin(t * 1.1)), 0, 0, 0], jam: c.gaze(x + w * 0.146, y + w * 0.26),
                                                   lw: Math.max(0, 1 - (t % 5.2) / 0.35), shut: blink(t + 2) }, solid(c)))
    }
    if (slim) snow(c, c.night ? 110 : 70)
    else if (w >= 150) snow(c, c.night ? 50 : 32, 820)
}
function library(c, empty, shake) {
    if (!empty) return blindDragon(c, shake)
    pines(c, 244, 0.05)
    snow(c, c.night ? 110 : 70)
}
function whirlpool(c) {
    paint(c, "whirlpool", "stream", { run: 0.045, v: [1, 0.47, -1, c.h / (c.w * 564 / 1392)], g: c.wet(0, 0.8), from: [0.85, 0.7], reach: 6, night: 4,
                                      k: c.night ? 0.72 : 1, edge: [0.36, 0.10, 0.02, 0.20] })
}

// each Settings page's picture, width, part shown [x, y, width] and gap at the right
const ZOO = { general: ["rat", 390, [0, 0.08, 1]], appearance: ["ox", 440, [0, 0, 1], 188], shortcuts: ["tiger", 430, [0, 0.01, 1]], player: ["hares", 380, [0, 0.10, 1]],
              audio: ["dragon-coiled", 450, [0, 0.06, 1]], downloads: ["horse", 300, [0, 0.02, 0.92]], providers: ["sheep", 210, [0, 0, 1]],
              trackers: ["monkeys", 400, [0, 0.02, 1]], network: ["rooster", 218, [0, 0, 1]], data: ["puppy", 218, [0, 0, 1]], about: ["boar", 230, [0, 0.12, 1]] }
// title is how far right the page's name reaches; perch keeps whether the sparrow was scared
function settings(c, sub, title, perch) {
    const one = ZOO[sub]
    if (!one) return flock(c, title, perch)
    const [picture, most, [x, y, wide], off = 26] = one, tiger = picture === "tiger", puppy = picture === "puppy", cut = tiger || picture === "ox" || puppy && c.night
    const z = puppy ? 1 : clamp((c.w - title - 36) / most, 0.3), w = most * z, left = puppy ? title : Math.max(title + 24, c.w - w - off), full = part(c, picture, x, y, wide, most, 206)
    paint(c, picture, tiger ? "tiger" : "breathes",
          Object.assign({ x: left, y: puppy ? 2 : 0, w: w, h: puppy ? w * 875 / 809 : 206, v: puppy ? WHOLE : [x, y + full[3] * (1 - 1 / z), wide, full[3] / z],
                          g: c.wet(0, 0.55), from: [0.5, 0.5], jam: tiger ? c.gaze(left + 66 * z, 206 - 76 * z) : undefined, edge: cut || puppy ? undefined : [0.05, 0.04, 0, 0.12],
                          shut: tiger ? blink(c.t) : 0 }, cut ? solid(c) : {}))
}
function flock(c, title, perch) {
    for (let i = 0; i < 9; i++) {
        const r = q => Scene.rnd(i * 6.1 + q), v = 86 + r(1) * 70, x = c.w + 90 - (c.t * v + r(4) * 1500) % 1500, y = 34 + r(2) * 118
        sparrow(c, x, y - Math.max(0, y - 60) * soft(clamp((title + 150 - x) / 130)) + Math.sin(c.t * 2.1 + i) * 12, 52 + r(3) * 46, Math.floor(c.t * 11 + i * 3))
    }
    perch.gone = perch.near ? Math.min(1, perch.gone + 0.05) : Math.max(0, perch.gone - 0.02)
    const f = perch.gone
    if (f < 1) sparrow(c, title + 67 + f * 420, 132 - soft(f) * 190 + (f ? 0 : Math.max(0, Math.sin(c.t * 5)) * (c.t % 4 < 1.2 ? 5 : 0)), 64, f ? Math.floor(c.t * 13) : 0)
}

// each page's plant as picture, way of moving, [x, y, w, h] and the part shown
const PLANT = [["bamboo-spray", "shape", [-64, 96, 320, 210], [1, 0, -1, 1]], ["bamboo-leaves", "sways", [-52, -2, 320, 320], WHOLE],
               ["bamboo-rain", "rain", [-84, 30, 360, 290], [0.22, 0.34, 0.40, 0.66]], ["bamboo", "written", [-20, -14, 220, 346], [1, 0, -1, 1]],
               ["bamboo-spray", "shape", [-110, 160, 390, 170], [1, 0, -1, 1]], ["bamboo-rain", "rain", [-30, 4, 260, 320], [0.66, 0.10, 0.30, 0.90]],
               ["bamboo-leaves", "sways", [-40, -20, 236, 352], WHOLE], ["bamboo", "written", [-92, 40, 270, 300], WHOLE],
               ["bamboo-leaves", "sways", [-66, 20, 330, 270], [0, 1, 1, -1]], ["bamboo-spray", "shape", [-40, 30, 250, 320], [1, 0, -1, 1]],
               ["bamboo-rain", "rain", [-120, 70, 420, 250], [0.30, 0.40, 0.46, 0.60]], ["bamboo-leaves", "sways", [-110, 80, 400, 250], WHOLE]]
function plant(c, place) {
    const [picture, how, [x, y, w, h], view] = PLANT[Math.max(0, place) % PLANT.length]
    paint(c, picture, how, { x: x + (how === "shape" ? Math.sin(c.t * 0.9) * 3 : 0), y: y, w: w, h: h, v: view, g: c.wet(0.1, 0.6) * (how === "written" ? 1.03 : 1), from: [0, 1],
                             k: 0.92, edge: how === "rain" ? [0.10, 0.14, 0.06, 0] : undefined })
}
function pair(c, turned) {
    paint(c, "koi", "rings", { w: c.w, h: c.h, spot: [0, 0], from: [14, 0], g: c.wet(0, 0.6) })
    for (const i of [0, 1]) {
        const q = turned + i * Math.PI, z = 146, x = c.w / 2 + 14 + Math.cos(q) * 58, y = c.h / 2 + Math.sin(q) * 9
        paint(c, "koi", "circles", { x: x - z / 2, y: y - z / 2, w: z, h: z, jig: [Math.atan2(Math.sin(q) * 0.55, Math.cos(q)) - Math.PI, 1.52, 1, i * 2],
                                     g: c.wet(0, 0.6), k: i ? 0.62 : 1 })
    }
}
const climb = (c, done) => mix(c.h - 210, 196, done) + Math.sin(c.t * 1.7) * 4
// done is below 0 where there are none; leapt and left are the seconds since it leapt and went away
function waterfall(c, done, leapt, left) {
    const t = c.t, none = done < 0, level = climb(c, Math.max(0, done)), z = 0.40, x = 182, shift = c.h - 900, night = c.night
    const up = left >= 0 ? soft(left / 0.55) * 900 : leapt < 0.9 ? Math.sin(clamp(leapt / 0.9) * Math.PI) * 46 : 0
    const foamed = night ? { mode: 1, c2: [0.80, 0.78, 0.74] } : { mode: 2, c2: [0.958, 0.932, 0.882], c3: [0.07, 0.075, 0.092] }
    paint(c, "waterfall", "waterfall", { w: 268, h: 900 + Math.max(0, shift), g: c.wet(0, 0.4), k: night ? 0.62 : 0.94, jig: [812 + shift, none ? 0 : 0.72, 0, 0] })
    for (const i of [0, 1])
        paint(c, "ripples", "shape", { x: (i ? -34 : 16) + (none ? 0 : Math.sin(t * 1.4 + i * 2) * 6), y: 792 + shift + i * 40, w: 268, h: 90, k: (night ? 0.45 : 0.8) - i * 0.2 })
    if (!none) {
        paint(c, "foam", "still", Object.assign({ x: 14 + Math.sin(t * 3.1) * 2, y: 784 + shift + Math.sin(t * 4.3) * 3, w: 280, h: 89, edge: [0.22, 0.10, 0.06, 0.18] }, foamed))
        paint(c, "carp", "carp", { x: x - 243 * z + Math.sin(t * 2.3) * 3, y: level - 95 * z - up, w: 450 * z, h: 900 * z, g: c.wet(0.05, 0.4), jam: c.gaze(x, level + 40 - up),
                                   lw: blink(t), c2: night ? [0.56, 0.56, 0.54] : [0.965, 0.942, 0.895], c3: night ? [0.05, 0.05, 0.057] : [0.07, 0.075, 0.092] })
        if (left < 0) paint(c, "foam", "still", Object.assign({ x: x - 112 + Math.sin(t * 3.7) * 3, y: level + 104 + Math.sin(t * 5.1) * 3, w: 224, h: 71, edge: [0.20, 0.12, 0.04, 0.20] }, foamed))
    }
    dots(c, burst(x, level + 40, leapt, 3, { n: 40, v: 430, z: 12 }))
    const k = left - 0.5
    if (k > 0 && k < 3.4) paint(c, "clouds", "clouds", { x: -30, y: 34, w: c.w + 30, h: (c.w + 30) * 420 / 560, g: out(k / 0.6) * (1 - soft((k - 2.7) / 0.7)), from: [0.5, 0.5], reach: 1.6,
                                                         night: 2, edge: [0.16, 0.12, 0.10, 0.22] })
}

function puppies(c) {
    paint(c, "puppies", "puppies", { x: 40, w: 560, v: part(c, "puppies", 0.18, 0.25, 0.82, 560, c.h), g: c.wet(0, 0.7), from: [0.7, 0.7], night: 4, k: c.night ? 0.78 : 1,
                                     edge: c.night ? [0.24, 0.16, 0.24, 0.10] : [0.20, 0, 0.24, 0] })
}
function branch(c) {
    const k = c.t % 9
    paint(c, "bamboo-leaves", "sways", { x: 130, y: -10, w: 340, h: 340, g: c.wet(0, 0.7), from: [0.1, 1] })
    if (k < 2.4) sparrow(c, 390 + k * 190, 130 - k * 46 + Math.sin(k * 9) * 8, 92, Math.floor(k * 12))
}

function quiet(c) {
    const p = c.stage.pictureSize("whirlpool"), wide = Math.min(1, c.w / c.h * p.height / p.width), tall = Math.min(1, c.h / c.w * p.width / p.height)
    paint(c, "whirlpool", "stream", { run: 0.03, v: [1 - (1 - wide) / 2, (1 - tall) / 2, -wide, tall], g: c.wet(0, 0.8), from: [0.5, 0.5], reach: 6, night: 4, k: 0.55, edge: [0.10, 0.10, 0.10, 0.10] })
}

const HIT = 0.24
// leaving is seconds since it was sent away, below 0 while it stays
function trouble(c, z, x0, leaving) {
    const k = c.since, tall = 711 * z, y0 = c.h - tall - 22, away = leaving >= 0 ? soft(leaving / 0.30) : 0, f = clamp(k / HIT), e = f * f
    const land = k > HIT ? Math.exp(-(k - HIT) * 9) * Math.sin((k - HIT) * 26) : 0, w = 1378 * z * (1 + land * 0.012), h = tall * (1 - land * 0.035)
    const x = x0 + (1 - e) * 760 - away * 1500, y = y0 - Math.sin(f * Math.PI * 0.95) * 210 * (1 - f * 0.2) + (tall - h) - Math.sin(away * Math.PI) * 190
    const q = k < 3.4 ? k : (k - 3.4) % 4.6, paw = -0.30 * soft((q - 0.62) / 0.34) + 0.46 * soft((q - 1.04) / 0.09) - 0.16 * soft((q - 1.30) / 0.45)
    const sink = soft((k - 0.34) / 0.4) * (0.8 + 0.2 * Math.sin(k * 2.2)) + 0.5 * soft((q - 0.62) / 0.3) - 0.5 * soft((q - 1.05) / 0.12)
    const tail = (k + 0.3) % 1.9, flick = tail < 0.5 ? Math.sin(tail / 0.5 * TAU) * 0.24 : Math.sin(k * 1.6) * 0.03, shut = k > 1.8 && (k - 1.8) % 2.9 < 0.15
    dots(c, burst(x0 + 160 * z, c.h - 32, k - HIT, 5, { n: 24, v: 560, z: 10, wide: 3 }))
    paint(c, "tiger", "tiger", Object.assign({ x: x, y: y, w: w, h: h, jig: [flick, sink, paw, 0], jam: shut ? [0, 0] : c.gaze(x0 + 196 * z, y0 + 424 * z),
                                               lw: Math.max(0, 1 - (k + 2.2) % 3.4 / 0.35), shut: shut ? 1 : 0 }, solid(c)))
    dots(c, burst(x + 190 * z, y + 640 * z, k - 1.12, 8, { n: 36, v: 900, z: 11, dir: Math.PI * 1.08, wide: 1.9 }))
}

// woke is the seconds since its eyes were dotted, below 0 if not, and clear the room the words need
function finale(c, woke, clear) {
    const t = c.t, k = c.since, e = woke, q = clamp((e - 1.0) / 1.5), night = c.night, low = clear - 420, right = Math.max(low, c.w - 1440), eyes = [[806 + right, 420], [904 + right, 462]]
    const duck = e > 0.7 ? Math.sin(clamp((e - 0.7) / 0.4) * Math.PI) * 34 : 0, gone = (q * q * 0.7 + q * 0.3) * 1560, size = 1060 * (1 + 0.05 * soft((e - 0.8) / 0.3) - 0.22 * q)
    const shake = e > 0.9 ? Math.sin(e * 46) * 5 * Math.exp(-Math.max(0, e - 1.05) * 5) * step(e, 1.02) : 0
    const body = night ? {} : { c2: [0.945, 0.918, 0.868] }
    if (e > 0.55) paint(c, "storm", "storm", { x: 440 + low, w: c.w - 440 - low, g: soft((e - 0.6) / 0.4), k: night ? 0.46 : 1 })
    if (e > 1.2) paint(c, "bamboo-rain", "falling", { x: 520 + low, w: c.w - 520 - low, g: soft((e - 1.2) / 0.6) })
    if (e > 1.95) paint(c, "dragon-tail", "tail", Object.assign({ x: 830 + right, y: -560 + 540 * back((e - 1.95) / 0.7), w: 540, h: 494 }, solid(c), body))
    if (q < 1)
        paint(c, "dragon-blind", "blind", Object.assign({ x: 420 + right - (size - 1060) / 2 + shake + Math.sin(q * 7) * 70, y: -96 + duck - gone, w: size, h: size * 1561 / 1500,
                                                          g: out((k - 0.05) / 1.1), from: [0.5, 0.5], reach: 1.5, jig: [0, 0, soft((e - 0.75) / 0.35), 0], lw: e > 0.12 ? (e > 0.52 ? 1 : 0.5001) : 0,
                                                          jam: e > 0.8 ? c.gaze(860 + right, 440) : [0, 0],
                                                          edge: [night ? 0.24 : 0, night ? 0.12 : 0, 0, Math.max(night ? 0.20 : 0, 0.26 * clamp(q * 4))] }, solid(c), body))
    paint(c, "finished", "written", { x: 98, y: 66, w: 318, h: 350, g: soft((k - 0.50) / 1.15) * 1.03 })
    if (e < 0) return
    eyes.forEach((eye, i) => dots(c, burst(eye[0], eye[1], e - (i ? 0.50 : 0.10), 2 + i, { n: 22, v: 260, z: 8, wide: 6.3 })))
    for (const [at, x, y] of [[1.3, 800, 560], [1.55, 980, 420], [1.8, 880, 260]])
        dots(c, burst(x + right, y, e - at, 9, { n: 34, v: 520, z: 20, dir: Math.PI / 2, wide: 2.2 }))
    if (e < 1.0) {
        const m = e < 0.10 ? soft(e / 0.10) : e < 0.30 ? 1 : soft((e - 0.30) / 0.16), [a, b] = e < 0.10 ? [[1010 + right, 240], eyes[0]] : e < 0.30 ? [eyes[0], eyes[0]] : eyes
        const off = soft((e - 0.66) / 0.3), z = 420, x = mix(a[0], b[0], m) + off * 420
        const y = mix(a[1], b[1], m) - (e > 0.16 && e < 0.46 ? 46 * Math.sin(clamp((e - 0.16) / 0.30) * Math.PI) : 0) - off * 300
        paint(c, "brush", "brush", { x: x - 0.0184 * z, y: y - 0.9684 * z, w: z, h: z, lit: night ? 1.7 : 1, jig: [0.05, 0.3, 0, 0], fade: (1 - off) * clamp(e / 0.05 + 0.2) })
    }
}

function sparrows(c) {
    for (let i = 0; i < 7; i++) {
        const r = q => Scene.rnd(i * 6.1 + q), k = c.since, x = c.w + 80 + i * 74 - k * (330 + r(1) * 90)
        if (x > -90 && x < c.w + 90) sparrow(c, x, 74 + r(2) * 116 + Math.sin(k * 2.6 + i) * 20 + Math.sin(k * 9 + i * 2) * 4, 82 + r(3) * 30, Math.floor(k * 12 + i * 3))
    }
}
function pick(name, n) {
    let sum = 0
    for (let i = 0; i < name.length; i++) sum = (sum * 31 + name.charCodeAt(i)) % 9973
    return sum % n
}
