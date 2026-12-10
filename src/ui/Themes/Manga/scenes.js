.pragma library

// each sound word as [width, height, letters as [x, y, w, h]]
const WORDS = {
    pon: [418, 216, [[0, 0, 213, 216], [218, 15, 200, 185]]],
    don: [888, 266, [[0, 23, 244, 220], [250, 76, 279, 114], [535, 0, 353, 266]]],
    jaan: [946, 237, [[0, 9, 241, 221], [247, 23, 180, 192], [433, 82, 242, 75], [680, 0, 266, 237]]],
    dosa: [352, 154, [[0, 0, 114, 154], [118, 8, 133, 138], [255, 30, 97, 94]]],
    pikon: [414, 106, [[0, 1, 99, 104], [101, 4, 94, 99], [198, 32, 101, 43], [302, 0, 112, 106]]],
    jiro: [202, 76, [[0, 0, 84, 76], [87, 8, 67, 67], [156, 26, 46, 48]]]
}

// each way's keyframes as [p, x, y, scale x, scale y, opacity]
const LANDS = {
    slam: [[0, 0, 0, 2.2, 2.2, 0], [0.7, 0, 0, 0.94, 0.94, 1], [1, 0, 0, 1, 1, 1]],
    drop: [[0, 0, -150, 1, 1, 0], [0.62, 0, 4, 1.2, 0.68, 1], [1, 0, 0, 1, 1, 1]],
    spring: [[0, -46, 0, 0.2, 1, 0], [0.55, 0, 0, 1.25, 1, 1], [1, 0, 0, 1, 1, 1]]
}
const PACE = { slam: [170, 48], drop: [240, 18], spring: [170, 48] }

function landed(way, p) {
    const steps = LANDS[way], q = 1 - (1 - p) * (1 - p)
    let k = 1
    while (k < steps.length - 1 && steps[k][0] < q) ++k
    const from = steps[k - 1], to = steps[k], f = Math.max(0, Math.min(1, (q - from[0]) / (to[0] - from[0])))
    return from.map((v, i) => v + (to[i] - v) * f)
}
