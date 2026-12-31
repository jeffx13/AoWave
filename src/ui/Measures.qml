import QtQuick

// lengths are pixels at 100 %, before Ui.sp
QtObject {
    id: measures

    // name is what settings keep, label is shown and names the theme's folder
    property string name
    property string label

    property Shades day
    property Shades night
    property Shades slipDay: day
    property Shades slipNight: night
    property Shades film: night
    property bool filmAround: false
    property color veil
    property real signs: 0

    // both in ms
    property int turn: 0
    property int stamp: 360
    property bool tally: false
    // {id, name, riddle}
    property var secrets: []
    // in ms
    property int vanish: 560
    property real lead: 0
    property bool plainRows: false
    // colour under a link, "text" for the link's own, empty for none
    property string underline: ""
    property real switchWide: 46

    readonly property OfPageTop pageTop: OfPageTop {}
    readonly property OfCover cover: OfCover {}
    readonly property OfBadge badge: OfBadge {}
    readonly property OfSelection selection: OfSelection {}
    readonly property OfMenu menu: OfMenu {}
    readonly property OfToast toast: OfToast {}
    readonly property OfDialog dialog: OfDialog {}
    readonly property OfHeading heading: OfHeading {}
    readonly property OfChoice choice: OfChoice {}
    readonly property OfDetails details: OfDetails {}
    readonly property OfTrackers trackers: OfTrackers {}
    readonly property OfBalloons balloons: OfBalloons {}
    readonly property OfHistory history: OfHistory { tall: measures.pageTop.tall }
    readonly property OfStatistics statistics: OfStatistics {}
    readonly property OfDownloads downloads: OfDownloads {}
    readonly property OfSettings settings: OfSettings {}
    readonly property OfPlayer player: OfPlayer {}

    component OfPageTop: QtObject {
        property real tall: 200
        property real left: 34
        property real foot: 30
        property real low: 150
        property real lowLeft: 30
        property real lowFoot: 22
        property real beside: 0
        property real browse: 236
        property real slim: 88
        property real lists: -16
        property real listsLeft: 12
        property bool counted: false
        property bool lid: false
        property bool edge: false
    }

    component OfCover: QtObject {
        // width to height
        property real face: 1
        // insetShare caps the inset, as a share of the width
        property real inset: 0
        property real insetShare: 1
        property real side: 2
        property bool centred: false
        property bool framed: false
        property bool pokes: false
    }

    component OfBadge: QtObject {
        property bool drawn: false
        property string picture: ""
        // newsOut is a share of its height
        property string news: picture
        property real newsOut: 0
    }

    component OfSelection: QtObject {
        property bool atop: false
        property bool dark: false
        property bool flat: false
    }

    component OfMenu: QtObject {
        property real drop: 0
        // pops is the share of its size it jumps up from
        property bool unrolls: false
        property real pops: 0
        property bool caps: false
    }

    component OfToast: QtObject {
        property bool top: false
        // "never", "cover" (if it has one) or "always"
        property string stacked: "never"
        property real right: 26
        property real below: 18
        // 0 leaves it to whether it is stacked
        property real side: 0
        property real size: 16
        property real coverWide: 44
        property real coverHigh: 62
        property real apart: 6
        // both in degrees
        property real tilt: 0
        property real lean: 0
        property bool across: false
        property bool plain: false
        property bool slip: false
    }

    component OfDialog: QtObject {
        property real wide: 417
        property real side: 22
        property real title: 18
        property real gap: 10
        property real end: 0
        property real quickSide: 14
    }

    component OfHeading: QtObject {
        property bool plate: false
        property real left: 0
        property real right: 0
        property real above: 0
        property real below: 0
    }

    component OfChoice: QtObject {
        property real size: 15
        property real high: 34
        // on both sides of a word together
        property real pad: 26
    }

    component OfDetails: QtObject {
        property real tall: 250
        // coverTurn is in degrees
        property real coverWide: 184
        property real coverTop: 146
        property real coverTurn: 0
        property real coverShape: 0
        property real gap: 26
        property real words: 242
        property real title: 34
        property bool plates: false
        property real low: 0
        property real apart: 10
        property real chips: 8
        property real beside: 290
        property real clear: 26
        readonly property OfRow row: OfRow {}
        property real over: 20
        property real under: 16
        property bool ruled: false
        property bool facts: false
        readonly property OfNamed named: OfNamed {}
        // the width from which comments have the part Margin beside them, 0 for never
        property real margin: 0
        property real end: 210
        property real note: 520
        property bool photos: false

        property int lines: 1
        property real shotName: 28
        property real shotAbove: 5
        property real shotGap: 18
        property bool calm: false
        property real issueWide: 162
        property real issueHigh: 94
        property real boxWide: 66
        property real boxHigh: 56
        property real boxGap: 10
        property real pickWide: boxWide
        property real pickHigh: boxHigh
        property real pickGap: boxGap
        property real pickPad: 16
    }
    component OfRow: QtObject {
        property bool drawn: false
        property real high: 34
        property real gap: 8
        property real cell: 32
        property real right: 0
        // in degrees
        property real turn: 0
        property real score: 16
        property real above: 0
    }
    component OfNamed: QtObject {
        property bool drawn: false
        property real left: 0
        property real lap: 0
        property real above: 0
    }

    component OfTrackers: QtObject {
        property real gap: 16
        property real side: 16
        property real top: 14
        property real off: 0.45
        property real rim: 0
        property bool even: false
        property bool headed: false
    }

    component OfBalloons: QtObject {
        property bool drawn: false
        property real across: 940
        property real gap: 15
        readonly property OfBalloon each: OfBalloon {}
        readonly property OfBalloon best: OfBalloon {}
    }
    component OfBalloon: QtObject {
        property real face: 46
        property real wide: 0
        property real side: 0
        property real above: 0
        property real below: 0
        property real size: 17
    }

    component OfHistory: QtObject {
        property real tall
        property bool days: false
        property bool under: false
        property real side: 34
        property real foot: 30
        property real above: 0
        property real indent: 0
        property real row: 98
        property real face: 88
        property real gap: 26
        property real day: 52
        property real button: 0
        property int columns: 0
        property real least: 270
        property bool slip: false
    }

    component OfStatistics: QtObject {
        property real chart: 220
        property bool album: false
        property real figure: 28
        property real mainFigure: figure
        property real first: 1
        property real gap: 16
        property bool centred: false
        property bool ranks: false
        property bool paired: false
        property real coverWide: 28
        property real coverHigh: 40
        property real row: 46
        property real bareRow: 46
    }

    component OfDownloads: QtObject {
        property real side: 330
        property real gap: 26
        property bool short: false
        property real title: 28
        property bool topped: false
        property real tools: 62
        property real toolsFoot: 18
        property real above: 16
        property real head: 61
        property real headTop: 10
        property real headLeft: 0
        property real name: 18
        property real coverX: 0
        property real coverY: 11
        property real coverWide: 36
        property real coverHigh: 50
        property bool drawn: false
        property real row: 46
        property real left: 0
        property real right: 0
        property real words: 262
        property real figures: 232
        property real button: 122
        property real bar: 9
        property bool doneBar: true
        property bool tick: false
        property bool says: false
        property real done: 0
        property real percent: 0
        property bool calls: false
        property bool slip: false
    }

    component OfSettings: QtObject {
        property real swatch: 112
        property real swatchName: 16
        readonly property OfList list: OfList {}
        readonly property OfSheet sheet: OfSheet {}
        readonly property OfTile tile: OfTile {}
        readonly property OfStorage storage: OfStorage {}
    }
    component OfList: QtObject {
        property real wide: 252
        property real left: 24
        property real right: 14
        property real field: right
        property real row: 39
        property real rule: 19
        property real over: 0
        property bool said: false
    }
    component OfSheet: QtObject {
        property real side: 0
        property real top: 0
        property real foot: 0
        property bool inside: false
    }
    component OfTile: QtObject {
        property real gapX: 18
        property real gapY: 12
        property real left: 14
        property real right: 14
        property real high: 62
        property real over: 0
        property real apart: 13
        property bool framed: false
        property string mark: ""
        property bool slip: false
    }
    component OfStorage: QtObject {
        property real high: 18
        property real gap: 3
        property real key: 11
        property real side: 18
        property real pad: 30
    }

    component OfPlayer: QtObject {
        property real row: 46
        property real head: 56
        property real round: 0
        property real over: 0
        property real rail: 14
        property real listName: 16
        // width to height
        property real play: 1
    }
}
