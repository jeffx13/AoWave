.pragma library

const day = {
    print: "#fffdf6", slip: "#fffaee", sub: "#665843", rule: "#807fb0d8", redRule: "#c0e2857a",
    near: "#4a3a2a18", far: "#2b3a2a18", edge: "#61352c24", stamp: "#cf3a2b", blue: "#2c6cb2", red: "#cf3a2b", green: "#3f8f60",
    field: "#fffdf6", tag: "#f1e4c5", list: "#cfe9d2", cap: "#fffdf6", capInk: "#352c24"
}
const dark = {
    print: "#e6dccb", slip: "#352d27", sub: "#d3c6b0", rule: "#338fb8d6", redRule: "#80e2857a",
    near: "#aa000000", far: "#88000000", edge: "#55fff1da", stamp: "#ff5b45", blue: "#5fa8ea", red: "#ff6b55", green: "#4f9c6d",
    field: "#2b2420", tag: "#40382f", list: "#3f5b49", cap: "#5a5046", capInk: "#f4ead9"
}
function inks(night) { return night ? dark : day }
function dulled(c, light, rich) {
    const grey = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    return Qt.rgba((grey + (c.r - grey) * rich) * light, (grey + (c.g - grey) * rich) * light, (grey + (c.b - grey) * rich) * light, c.a)
}

const tabs = ["#ffd65a", "#94cdea", "#f6aebb", "#ff9d7a", "#a9dbb9", "#cdbdf0", "#e9d3a6"]
const tabInk = "#2f251c"
const tapes = ["yellow", "blue", "asters", "pink", "mint", "cranes"]

const cuts = [[0.012, 0.05, 0.993, 0, 1, 0.93, 0.48, 1, 0, 0.96],
              [0, 0, 0.98, 0.04, 1, 0.98, 0.55, 1, 0.015, 0.95],
              [0.015, 0.01, 0.6, 0, 0.99, 0.05, 0.993, 0.99, 0, 0.97]]

function pick(words, n) {
    let sum = 7
    const text = String(words)
    for (let i = 0; i < text.length; i++) sum = (sum * 31 + text.charCodeAt(i)) % 65521
    return sum % n
}
// folders and days take their colours by turns, and each keeps its own as long as the app runs
const met = { folder: {}, day: {} }
function placeOf(kind, name) {
    const all = met[kind]
    if (!(name in all)) all[name] = Object.keys(all).length
    return all[name]
}
const lerp = (a, b, k) => a + (b - a) * k
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))

const steps = {
    bright: k => [[k, 0, 0], [0, k, 0], [0, 0, k]],
    rich: s => [[0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s], [0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s], [0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s]],
    brown: a => [[1 - 0.607 * a, 0.769 * a, 0.189 * a], [0.349 * a, 1 - 0.314 * a, 0.168 * a], [0.272 * a, 0.534 * a, 1 - 0.869 * a]],
    turn: d => {
        const c = Math.cos(d * Math.PI / 180), s = Math.sin(d * Math.PI / 180)
        return [[0.213 + 0.787 * c - 0.213 * s, 0.715 - 0.715 * c - 0.715 * s, 0.072 - 0.072 * c + 0.928 * s],
                [0.213 - 0.213 * c + 0.143 * s, 0.715 + 0.285 * c + 0.140 * s, 0.072 - 0.072 * c - 0.283 * s],
                [0.213 - 0.213 * c - 0.787 * s, 0.715 - 0.715 * c + 0.715 * s, 0.072 + 0.928 * c + 0.072 * s]]
    }
}
function rows(list) {
    let m = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
    for (const [name, k] of list) {
        const s = steps[name](k)
        m = s.map(r => [0, 1, 2].map(j => r[0] * m[0][j] + r[1] * m[1][j] + r[2] * m[2][j]))
    }
    return m.map(r => Qt.vector4d(r[0], r[1], r[2], 0))
}
const plain = rows([])
const nights = {
    paper: rows([["bright", 0.6], ["rich", 0.86]]),
    card: rows([["bright", 0.29], ["brown", 0.75], ["turn", -9], ["rich", 1.25]]),
    slate: rows([["bright", 0.27], ["brown", 0.3]]),
    smoke: rows([["bright", 0.22], ["brown", 0.3]]),
    label: rows([["brown", 0.3], ["bright", 0.29], ["turn", 20], ["rich", 0.8]]),
    envelope: rows([["brown", 0.5], ["bright", 0.31]]),
    kraft: rows([["bright", 0.4]]),
    pale: rows([["bright", 0.3], ["rich", 0.6]]),
    graph: rows([["brown", 0.7], ["bright", 0.22], ["turn", -10], ["rich", 1.6]]),
    flower: rows([["bright", 0.75]]),
    box: rows([["bright", 0.86]]),
    corner: rows([["bright", 0.72]]),
    tack: rows([["bright", 0.9]]),
    steel: rows([["rich", 0.35], ["bright", 0.8]])
}
const days = { pale: rows([["bright", 1.13], ["rich", 0.62]]), kraft: rows([["bright", 1.08]]), slip: rows([["brown", 0.12]]), steel: rows([["rich", 0.35]]) }
function tone(name, night) { return (night ? nights[name] : days[name]) ?? plain }

// [sheet, width, height with the torn edge, foot below the page's top, washi pattern]
const tops = {
    browse: ["tall", 1400, 240, 4, "garden"], details: ["tall", 1400, 240, -36, "daisies"], library: ["low", 1400, 144, 14, "asters"],
    history: ["low", 1400, 142, 12, "plum"], statistics: ["low", 1400, 142, 12, "cranes"], downloads: ["low", 1400, 138, 8, "blue"],
    general: ["low", 1400, 144, 12, "mint"], player: ["low", 1400, 144, 12, "pink"], providers: ["low", 1400, 144, 12, "plum"],
    network: ["low", 1400, 144, 12, "yellow"]
}
const parts = { general: "general", appearance: "general", shortcuts: "general", player: "player", audio: "player", danmaku: "player", downloads: "player",
                providers: "providers", trackers: "providers", network: "network", data: "network", about: "network" }
function top(scene, sub) { return tops[scene === "settings" ? parts[sub] ?? "general" : scene] ?? tops.network }
const pages = ["general", "appearance", "shortcuts", "player", "audio", "danmaku", "downloads", "providers", "trackers", "network", "data", "about"]

// what outlives a page; drop is when the last cover fell, slapped the sticker just put down
const kept = { ribbon: null, drop: 0, waiting: [], slapped: 0, board: null, statistics: false, stub: null }
