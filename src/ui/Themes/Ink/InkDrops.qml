pragma ComponentBehavior: Bound
import QtQuick
import App
import "../scene.js" as Scene

Item {
    id: drops
    property var strokes: []
    property string kind
    property rect area
    property real k
    readonly property var from: {
        const all = []
        for (const s of strokes)
            for (const p of s) all.push(p)
        const some = []
        for (let i = 0; i < Math.min(54, all.length); i++) some.push(all[Math.floor(i * all.length / Math.min(54, all.length))])
        return some
    }

    NumberAnimation on k { from: 0; to: 1; duration: 1700; onFinished: drops.destroy() } // uilint: ok the ink running off

    Repeater {
        model: drops.from.length
        Tinted {
            required property int index
            readonly property var start: drops.from[index]
            readonly property var goal: {
                const r = n => Scene.rnd(index * 3 + n), a = drops.area, cx = a.x + a.width / 2, cy = a.y + a.height / 2
                switch (drops.kind) {
                case "rain": case "snow": return [start[0] + (r(1) - 0.5) * 420, Ui.sp(30) + r(2) * Ui.sp(130)]
                case "swallows": case "birds": case "petals": return [cx + (start[0] - cx) * 3.4 + (r(1) - 0.5) * 150, cy + (start[1] - cy) * 2.6 - 80 - r(2) * 120]
                case "moon": case "circle": return [cx + (start[0] - cx) * 0.5, cy + (start[1] - cy) * 0.5]
                case "upright": return [cx + (r(1) - 0.5) * 60, a.y + a.height - r(2) * a.height * 1.1]
                case "zigzag": return [cx + (start[0] - cx) * 1.6, a.y + a.height * 0.7 + (r(2) - 0.5) * 60]
                }
                return [cx + (r(1) - 0.5) * 90, cy + (r(2) - 0.5) * 70]
            }
            readonly property real own: Math.max(0, Math.min(1, drops.k * 1.55 - Scene.rnd(index) * 0.55))
            readonly property real way: own * own * (3 - 2 * own)
            width: Ui.sp(7 + Scene.rnd(index + 9) * 16) * (1 - 0.6 * way)
            height: width
            x: start[0] + (goal[0] - start[0]) * way + Math.sin(way * 3.14) * (Scene.rnd(index + 5) - 0.5) * 110 - width / 2
            y: start[1] + (goal[1] - start[1]) * way - Math.sin(way * 3.14) * Scene.rnd(index + 7) * 60 - height / 2
            opacity: own <= 0 ? 0 : 0.9 * Math.min(1, (1 - own) * 3)
            rotation: index * 53
            source: "qrc:/App/resources/themes/ink/blot-" + (1 + index % 3) + ".webp"
            ink: Theme.night ? "#e8e3d7" : "#121216"
        }
    }
}
