.pragma library

// strokes are lists of [x, y] in the order the brush took them

const N = 80

// each character as its strokes on a square of 100, the usual order; variants where hands differ
const WRITTEN = [
    ["rain", "15,12 85,12|20,32 20,95|20,32 82,32 82,92 72,88|50,12 50,90|30,45 40,55|30,68 40,78|62,45 72,55|62,68 72,78"],
    ["snow", "22,3 78,3|18,14 18,32|18,14 82,14 82,32 76,30|50,3 50,48|30,23 38,28|30,37 38,42|62,23 70,28|62,37 70,42|24,58 76,58 76,98|28,77 74,77|20,97 76,97"],
    ["dragon", "18,35 75,30|45,8 42,40 34,66 12,92|48,34 48,80 56,90 86,90 90,70|82,46 68,64 50,76|64,8 76,20"],
    ["dragon", "22,4 27,11|10,17 40,17|15,24 20,34|36,23 30,35|6,41 44,41|16,50 15,76 8,96|16,50 39,50 39,96 32,90|18,65 37,65|18,80 37,80|54,12 90,10|58,12 58,40|58,26 82,26|58,40 86,40|62,46 62,90 68,96 92,96 95,80|62,58 86,55|62,70 86,67|62,82 86,79"],
    ["carp", "40,4 22,26|36,12 64,12 50,28|28,32 28,66|28,32 72,32 72,66|28,49 72,49|50,32 50,66|28,66 72,66|10,86 90,86"],
    ["carp", "40,3 22,23|36,10 64,10 50,25|28,28 28,60|28,28 72,28 72,60|28,44 72,44|50,28 50,60|28,60 72,60|18,76 10,94|36,78 40,92|57,78 62,92|78,76 90,94"],
    ["swallows", "48,3 38,18|32,19 70,19 68,46 60,42|45,30 56,38|32,19 32,60 80,60 77,93 65,88|10,77 62,77"],
    ["swallows", "50,2 44,13|30,14 30,60|30,14 72,14 72,60|30,29 72,29|30,44 72,44|30,60 85,60 82,93 72,88|20,76 12,92|34,76 38,90|50,76 55,90|65,76 71,88"],
    ["petals", "8,18 92,18|32,4 32,32|68,4 68,32|36,38 14,64|26,52 26,96|80,46 52,68|55,38 55,88 62,95 90,95 93,78"],
    ["tiger", "50,2 50,19|50,10 70,10|22,32 22,23 80,23 74,34|24,26 24,62 10,96|36,42 66,37|50,28 50,50 70,52 76,44|42,62 40,80 26,97|42,62 68,62 66,90 74,96 92,95 93,82"],
    ["horse", "28,10 70,10 66,45|32,14 30,46 80,46 76,93 63,88|10,70 62,70"],
    ["horse", "28,8 28,64|28,8 76,8|28,22 70,22|28,36 70,36|52,8 52,50|28,50 86,50 81,95 70,90|22,68 14,88|36,68 41,82|50,68 55,82|64,66 70,82"],
    ["moon", "30,8 30,55 14,95|30,8 76,8 76,93 63,86|31,36 74,36|30,62 74,62"]
]

function parse(text) { return text.split("|").map(s => s.split(" ").map(p => p.split(",").map(Number))) }

function lengthOf(s) {
    let sum = 0
    for (let i = 1; i < s.length; i++) sum += Math.hypot(s[i][0] - s[i - 1][0], s[i][1] - s[i - 1][1])
    return sum
}

function even(s, n) {
    const total = lengthOf(s)
    if (total <= 0 || n < 2) return [s[0].slice()]
    const step = total / (n - 1), out = [s[0].slice()]
    let done = 0
    for (let i = 1; i < s.length && out.length < n; i++) {
        let [ax, ay] = s[i - 1]
        const [bx, by] = s[i]
        let d = Math.hypot(bx - ax, by - ay)
        while (d > 0 && done + d >= step && out.length < n) {
            const k = (step - done) / d
            ax += (bx - ax) * k
            ay += (by - ay) * k
            out.push([ax, ay])
            d = Math.hypot(bx - ax, by - ay)
            done = 0
        }
        done += d
    }
    while (out.length < n) out.push(s[s.length - 1].slice())
    return out
}

function box(strokes) {
    let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
    for (const s of strokes)
        for (const [x, y] of s) {
            x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y)
        }
    return { x: x0, y: y0, w: x1 - x0, h: y1 - y0, cx: (x0 + x1) / 2, cy: (y0 + y1) / 2 }
}

// points as [x, y, cos 2a, sin 2a], doubled so either way along a stroke reads alike
function cloud(strokes) {
    const total = strokes.reduce((sum, s) => sum + Math.max(lengthOf(s), 1), 0), points = []
    for (const s of strokes) {
        const n = Math.max(2, Math.round(Math.max(lengthOf(s), 1) / total * N))
        const e = even(s, n)
        for (let i = 0; i < e.length; i++) {
            const a = e[Math.max(0, i - 2)], b = e[Math.min(e.length - 1, i + 2)], t = 2 * Math.atan2(b[1] - a[1], b[0] - a[0])
            points.push([e[i][0], e[i][1], Math.cos(t), Math.sin(t)])
        }
    }
    while (points.length > N) points.splice(Math.floor(Math.random() * points.length), 1)
    while (points.length < N) points.push(points[points.length - 1].slice())
    const b = box(strokes), most = Math.max(b.w, b.h, 1)
    const sx = b.w > most * 0.45 ? b.w : most, sy = b.h > most * 0.45 ? b.h : most
    let mx = 0, my = 0
    for (const p of points) { mx += p[0]; my += p[1] }
    mx /= N; my /= N
    return points.map(p => [(p[0] - mx) / sx, (p[1] - my) / sy, p[2], p[3]])
}

function apart(a, b) {
    const x = a[0] - b[0], y = a[1] - b[1], u = a[2] - b[2], v = a[3] - b[3]
    return Math.sqrt(x * x + y * y + (u * u + v * v) * 0.012)
}

function matching(a, b, start, best) {
    const taken = new Array(N).fill(false)
    let i = start, sum = 0, weight = 0
    for (let n = 0; n < N; n++) {
        let near = 1e9, at = -1
        for (let j = 0; j < N; j++) {
            if (taken[j]) continue
            const d = apart(a[i], b[j])
            if (d < near) { near = d; at = j }
        }
        taken[at] = true
        const w = 1 - n / N
        sum += w * near
        weight += w
        if (sum / (N / 2 + 0.5) >= best) return 1e9
        i = (i + 1) % N
    }
    return sum / weight
}

function likeness(a, b) {
    let best = 1e9
    for (let start = 0; start < N; start += 16)
        best = Math.min(best, matching(a, b, start, 1e9), matching(b, a, start, 1e9))
    return best
}

let known = null
function templates() {
    if (!known) known = WRITTEN.map(([name, text]) => {
        const strokes = parse(text)
        return { name: name, strokes: strokes.length, cloud: cloud(strokes) }
    })
    return known
}

// {name, score, next} of the nearest character, next the best score of any other
function read(strokes) {
    const c = cloud(strokes), scores = {}
    for (const t of templates()) {
        // hands run strokes together, but never down to a third of their number
        if (strokes.length > t.strokes + 3 || strokes.length < Math.max(2, t.strokes * 0.4)) continue
        const d = likeness(c, t.cloud) + Math.abs(t.strokes - strokes.length) * 0.004
        if (scores[t.name] === undefined || d < scores[t.name]) scores[t.name] = d
    }
    const order = Object.keys(scores).sort((a, b) => scores[a] - scores[b])
    if (order.length === 0) return { name: "", score: 9, next: 9 }
    return { name: order[0], score: scores[order[0]], next: order.length > 1 ? scores[order[1]] : 9 }
}

// one stroke as a drawing: circle, birds, wave, upright, zigzag or ""
function shape(stroke) {
    const b = box([stroke]), length = lengthOf(stroke)
    if (length < 60 || Math.max(b.w, b.h) < 40) return ""
    const p = even(stroke, 64), first = p[0], last = p[63]
    const smooth = lengthOf(even(stroke, 16)), chord = Math.hypot(last[0] - first[0], last[1] - first[1]), diagonal = Math.hypot(b.w, b.h)
    if (chord / smooth > 0.92) return b.h > b.w * 2.2 && b.h > 80 ? "upright" : ""
    const headings = []
    for (let i = 3; i < 64; i += 3) headings.push(Math.atan2(p[i][1] - p[i - 3][1], p[i][0] - p[i - 3][0]))
    let turned = 0
    for (let i = 1; i < headings.length; i++) {
        let d = headings[i] - headings[i - 1]
        while (d > Math.PI) d -= 2 * Math.PI
        while (d < -Math.PI) d += 2 * Math.PI
        turned += d
    }
    if (chord < diagonal * 0.3 && Math.abs(turned) > 4.2 && b.w > b.h * 0.55 && b.h > b.w * 0.55) {
        let mean = 0, spread = 0
        const radii = p.map(q => Math.hypot((q[0] - b.cx) / Math.max(b.w, 1), (q[1] - b.cy) / Math.max(b.h, 1)))
        for (const r of radii) mean += r / 64
        for (const r of radii) spread += (r - mean) * (r - mean) / 64
        return Math.sqrt(spread) / mean < 0.16 ? "circle" : ""
    }
    let low = 0
    for (let i = 1; i < 64; i++) if (p[i][1] > p[low][1]) low = i
    if (low > 14 && low < 50) {
        const straight = (from, to) => Math.hypot(p[to][0] - p[from][0], p[to][1] - p[from][1]) / (lengthOf(p.slice(from, to + 1)) || 1)
        const rise = Math.min(p[low][1] - first[1], p[low][1] - last[1])
        if (rise > b.h * 0.6 && rise > b.w * 0.25 && straight(0, low) > 0.9 && straight(low, 63) > 0.9
                && (p[low][0] - first[0]) * (last[0] - p[low][0]) > 0) return "birds"
    }
    if (b.w > b.h * 1.1) {
        const turns = [], least = b.h * 0.3
        let way = 0, far = 0
        for (let i = 1; i < 64; i++) {
            const y = p[i][1]
            if (way >= 0 && y > p[far][1]) { far = i; way = 1 }
            else if (way <= 0 && y < p[far][1]) { far = i; way = -1 }
            else if (way !== 0 && Math.abs(y - p[far][1]) > least) {
                if (far > 2 && far < 61) turns.push(far)
                way = -way
                far = i
            }
        }
        const run = Math.abs(last[0] - first[0])
        if (turns.length >= 2 && run > b.w * 0.8 && lengthOf(stroke) < run + b.h * (turns.length + 2) * 1.2) {
            // mountains keep to the straight lines from crest to foot, water swells off them
            const corners = [0].concat(turns, [63])
            let off = 0
            for (let i = 1; i < corners.length; i++) {
                const from = p[corners[i - 1]], to = p[corners[i]], dx = to[0] - from[0], dy = to[1] - from[1], far = Math.hypot(dx, dy) || 1
                for (let j = corners[i - 1]; j < corners[i]; j++) off += Math.abs((p[j][0] - from[0]) * dy - (p[j][1] - from[1]) * dx) / far / 63
            }
            return off / b.h < 0.029 ? "zigzag" : "wave"
        }
    }
    return ""
}

function recognise(strokes) {
    const real = strokes.filter(s => s.length > 1 && lengthOf(s) > 6)
    if (real.length === 0) return ""
    if (real.length === 1) {
        const drawn = shape(real[0])
        if (drawn !== "") return drawn
    }
    const b = box(real)
    if (Math.max(b.w, b.h) < 50) return ""
    const got = read(real)
    return got.score < 0.14 && got.next - got.score > 0.006 ? got.name : ""
}
