pragma ComponentBehavior: Bound
import QtQuick
import App

// the Nines of Winter chart, one of its 81 petals painted a day from the winter solstice
Item {
    id: plum
    readonly property bool counting: World.coldDay > 0
    property var days: []
    property var shows: []
    readonly property real px: width / 1500
    height: width * 605 / 1500

    // the nine flowers in the painting's pixels, from the trunk out to the tips
    readonly property var nine: [[1180, 290], [1070, 470], [925, 345], [935, 190], [790, 75], [605, 175], [430, 300], [235, 255], [90, 190]]
    readonly property var places: [[1405, 358], [657, 268], [178, 332], [520, 316], [996, 231], [782, 218], [1051, 478], [1133, 399], [1413, 437], [1060, 153], [1333, 372], [1135, 210], [737, 106], [896, 257], [359, 309], [1241, 210], [1001, 547], [1225, 437], [440, 313], [981, 120], [641, 119], [200, 278], [602, 332], [915, 90], [177, 217], [1204, 495], [1127, 323], [184, 138], [1018, 299], [285, 310], [1262, 347], [596, 174], [55, 220], [1319, 264], [1108, 539], [546, 393], [1174, 279], [136, 263], [543, 487], [849, 28], [828, 97], [839, 238], [1123, 125], [573, 546], [1061, 340], [1183, 162], [1093, 259], [963, 468], [1476, 439], [925, 342], [689, 161], [1027, 82], [1189, 557], [1074, 423], [710, 231], [535, 178], [643, 208], [588, 232], [935, 552], [917, 183], [234, 203], [107, 85], [505, 258], [1369, 308], [791, 27], [286, 244], [954, 274], [977, 408], [978, 44], [691, 492], [1273, 404], [1059, 211], [866, 366], [1204, 334], [620, 581]].filter(p => p[1] > 120 && p[0] < 1300)

    readonly property var today: { void Ui.now; const d = new Date(Ui.now); return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
    function dayOf(n: int): date { return new Date(today.getFullYear(), today.getMonth(), today.getDate() - World.coldDay + n) }
    function count() {
        if (counting) days = App.keepsakes.span(dayOf(1), today).days
        else shows = App.keepsakes.finished()
    }
    function arrive() { if (visible) Qt.callLater(count) }
    onVisibleChanged: arrive()
    onCountingChanged: arrive()
    onTodayChanged: arrive()
    Component.onCompleted: arrive()
    Connections { target: App.library; function onWatchTimeChanged() { plum.arrive() } }

    function petal(k: int, seed: int, r: real): var {
        const own = ((seed * 7 + k * 13) % 11) / 11 - 0.5
        const inner = k > 4
        const turn = (inner ? (k - 5) * 90 + 9 : k * 72 - 90) + own * 16
        const far = r * (inner ? 0.24 : 0.60) * (1 + own * 0.14)
        return { x: Math.cos(turn * Math.PI / 180) * far, y: Math.sin(turn * Math.PI / 180) * far, turn: turn + 90,
                 wide: r * (inner ? 0.46 : 0.88) * (1 + own * 0.22) }
    }
    component Petal: Item {
        id: one
        property real turn: 0
        property bool painted: false
        property bool due: false
        property real wide: 10
        width: 1
        height: 1
        rotation: turn
        // filled with paper until painted, so that the branch does not show through
        Tinted {
            x: -width / 2; y: -height / 2
            width: one.wide * 0.98
            height: width * 1.02
            source: "qrc:/App/resources/themes/ink/dot-" + (1 + Math.abs(Math.round(one.turn)) % 3) + ".webp"
            ink: one.painted ? (Theme.night ? "#e0503c" : "#c23826") : Theme.pal.paper
        }
        Tinted {
            x: -width / 2; y: -height / 2
            width: one.wide * 1.04
            height: width
            source: "qrc:/App/resources/themes/ink/ring.webp"
            ink: one.painted ? (Theme.night ? "#ff9c85" : "#7d1d14") : one.due ? Theme.pal.primary : Theme.pal.text
        }
    }
    component Heart: Item {
        id: heart
        property real r: 20
        Repeater {
            model: 7
            Tinted {
                required property int index
                readonly property real a: index * 0.898
                readonly property real far: index === 0 ? 0 : heart.r * (index % 2 ? 0.24 : 0.17)
                width: heart.r * (index === 0 ? 0.20 : 0.075)
                height: width
                x: Math.cos(a) * far - width / 2
                y: Math.sin(a) * far - height / 2
                source: "qrc:/App/resources/themes/ink/dot-2.webp"
                ink: "#1c1210"
            }
        }
    }

    Tinted { anchors.fill: parent; source: "qrc:/App/resources/themes/ink/plum.webp"; ink: Theme.pal.text }

    Repeater {
        model: plum.counting ? 9 : 0
        Item {
            id: blossom
            required property int index
            readonly property real r: Math.max(Ui.sp(19), 58 * plum.px)
            x: plum.nine[index][0] * plum.px
            y: plum.nine[index][1] * plum.px
            rotation: index * 37
            Repeater {
                model: 9
                Item {
                    id: seat
                    required property int index
                    readonly property var at: plum.petal(index, blossom.index, blossom.r)
                    readonly property int day: blossom.index * 9 + index + 1
                    x: at.x
                    y: at.y
                    Petal {
                        wide: seat.at.wide
                        turn: seat.at.turn
                        painted: (plum.days[seat.day - 1] ?? 0) > 0
                        due: seat.day === World.coldDay
                    }
                }
            }
            Heart { r: blossom.r }
        }
    }
    Repeater {
        model: plum.counting ? [] : plum.shows.slice(0, plum.places.length)
        Item {
            id: bloom
            required property int index
            readonly property real r: Math.max(Ui.sp(11), 36 * plum.px)
            x: plum.places[index][0] * plum.px
            y: plum.places[index][1] * plum.px
            rotation: index * 53
            Repeater {
                model: 5
                Item {
                    id: leafed
                    required property int index
                    readonly property var at: plum.petal(index, bloom.index, bloom.r)
                    x: at.x
                    y: at.y
                    Petal { wide: leafed.at.wide; turn: leafed.at.turn; painted: true }
                }
            }
            Heart { r: bloom.r }
        }
    }

    readonly property string words: {
        const p = hover.point.position
        if (counting) {
            const r = Math.max(Ui.sp(19), 58 * px)
            let day = World.coldDay, near = r
            for (let i = 0; i < 81; i++) {
                const c = nine[Math.floor(i / 9)], at = petal(i % 9, Math.floor(i / 9), r)
                const a = Math.floor(i / 9) * 37 * Math.PI / 180
                const d = Math.hypot(p.x - c[0] * px - at.x * Math.cos(a) + at.y * Math.sin(a), p.y - c[1] * px - at.x * Math.sin(a) - at.y * Math.cos(a))
                if (d < near) { near = d; day = i + 1 }
            }
            return qsTr("Day %1 of 81").arg(day) + " · " + Ui.dateText(dayOf(day), "day")
        }
        const n = Math.min(shows.length, places.length)
        for (let i = 0; i < n; i++)
            if (Math.hypot(p.x - places[i][0] * px, p.y - places[i][1] * px) < Math.max(Ui.sp(11), 36 * px)) return shows[i].title
        return shows.length === 1 ? qsTr("1 finished show") : qsTr("%1 finished shows").arg(shows.length)
    }
    HoverHandler {
        id: hover
        onHoveredChanged: if (hovered) Secrets.find("i-plum")
    }
    AppToolTip { parent: plum; visible: hover.hovered; text: plum.words; x: hover.point.position.x + Ui.sp(14); y: hover.point.position.y + Ui.sp(18) }
}
