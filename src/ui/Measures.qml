import QtQuick

// a theme's colours and the measures its pages differ by, as they are if it says nothing else.
// Lengths are pixels at 100 %, before Ui.sp
QtObject {
    id: measures

    // name is what settings keep; label is what people read, also the theme's folder name
    property string name
    property string label

    property Shades day
    property Shades night
    // of the paper that lies on a painting
    property Shades slipDay: day
    property Shades slipNight: night
    // of what lies over a video, and whether messages and menus beside the video are in them too
    property Shades film: night
    property bool filmAround: false
    // under the player's bar
    property color veil
    // how much higher its signs on the player's bar push the buttons above it
    property real signs: 0

    // ms a page takes to become the next, and a watched episode's mark to land
    property int turn: 0
    property int stamp: 360
    // the show's count turns over once the mark is down
    property bool tally: false
    // the theme's pages in the book of secrets, {id, name, riddle}
    property var secrets: []
    // ms a removed card takes to go, by the part Gone
    property int vanish: 560
    // how much further from the side bar a page begins
    property real lead: 0
    // rows of shows stand without a line between them, a finished one with a tick in place of its bar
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
        // where the page's name begins, and how high over the foot it stands
        property real left: 34
        property real foot: 30
        // the same in Settings and Logs, and how much higher a button beside that name stands
        property real low: 150
        property real lowLeft: 30
        property real lowFoot: 22
        property real beside: 0
        // on Browse, and without Continue watching there
        property real browse: 236
        property real slim: 88
        // how far under its foot Library's lists begin, and how far in the first of them
        property real lists: -16
        property real listsLeft: 12
        // Library says how many episodes are to go
        property bool counted: false
        // the part Lid lies over it, and the part Edge under the tools below it
        property bool lid: false
        property bool edge: false
    }

    component OfCover: QtObject {
        // width to height of an actor's picture
        property real face: 1
        // the frame round the picture, at most this share of its width
        property real inset: 0
        property real insetShare: 1
        // how far in the name below begins, and whether it is centred and inside the frame
        property real side: 2
        property bool centred: false
        property bool framed: false
        // Ctrl and a click pokes it, by the part CoverFront
        property bool pokes: false
    }

    component OfBadge: QtObject {
        // whether the theme draws it itself, by the part Badge
        property bool drawn: false
        // the picture behind a count, if not a disc
        property string picture: ""
        // the same of new episodes, and the share of its height it reaches out by
        property string news: picture
        property real newsOut: 0
    }

    component OfSelection: QtObject {
        // over the page's tools, not at the window's foot
        property bool atop: false
        property bool dark: false
        property bool flat: false
    }

    component OfMenu: QtObject {
        // how much lower than its button it opens
        property real drop: 0
        // it unrolls, or it jumps up from this share of its size
        property bool unrolls: false
        property real pops: 0
        // its keys lie on the part Cap
        property bool caps: false
    }

    component OfToast: QtObject {
        property bool top: false
        // when buttons stand under the words, "never", "cover" if it has one, or "always"
        property string stacked: "never"
        // from the window's right edge, and from the title bar
        property real right: 26
        property real below: 18
        // from its left edge to what it holds; 0 leaves it to whether it is stacked
        property real side: 0
        property real size: 16
        property real coverWide: 44
        property real coverHigh: 62
        // between two buttons
        property real apart: 6
        // degrees it swings in from, and news stay askew by
        property real tilt: 0
        property real lean: 0
        property bool across: false
        // an Undo is plain words and a frame
        property bool plain: false
        // written on the paper that lies on a painting
        property bool slip: false
    }

    component OfDialog: QtObject {
        property real wide: 417
        property real side: 22
        property real title: 18
        // between its buttons, and after the last
        property real gap: 10
        property real end: 0
        property real quickSide: 14
    }

    // the plate a part's name lies on, by the part Heading, and the room round the words
    component OfHeading: QtObject {
        property bool plate: false
        property real left: 0
        property real right: 0
        property real above: 0
        property real below: 0
    }

    // a choice of pages that lies on a painting
    component OfChoice: QtObject {
        property real size: 15
        property real high: 34
        // on both sides of a word together
        property real pad: 26
    }

    component OfDetails: QtObject {
        property real tall: 250
        // the cover's width, how far down it begins, and degrees it is turned by
        property real coverWide: 184
        property real coverTop: 146
        property real coverTurn: 0
        // its shape until the picture says
        property real coverShape: 0
        // the name's gap from the cover, how far down, its size, and whether the part Title draws it
        property real gap: 26
        property real words: 242
        property real title: 34
        property bool plates: false
        // how far down its facts begin at the least
        property real low: 0
        // between its buttons, and between its genres
        property real apart: 10
        property real chips: 8
        // how wide the trackers beside it are, and the room that keeps them clear of the name
        property real beside: 290
        property real clear: 26
        readonly property OfRow row: OfRow {}
        // over the tabs and under them
        property real over: 20
        property real under: 16
        // the theme's line after About's headings, and its facts on the part Facts
        property bool ruled: false
        property bool facts: false
        readonly property OfNamed named: OfNamed {}
        // from this width on, comments have the part Margin beside them; 0 for never
        property real margin: 0
        // the least room for the page's end under a short list
        property real end: 210
        // the user's note at the most, and whether the part Photos has the screenshots beside it
        property real note: 520
        property bool photos: false

        // lines of an episode's name, the first one's height, the room over it and between rows
        property int lines: 1
        property real shotName: 28
        property real shotAbove: 5
        property real shotGap: 18
        // the name of the one being watched keeps its colour
        property bool calm: false
        // a variety show's issue
        property real issueWide: 162
        property real issueHigh: 94
        // a numbered box, and one to pick downloads by, with the room round those
        property real boxWide: 66
        property real boxHigh: 56
        property real boxGap: 10
        property real pickWide: boxWide
        property real pickHigh: boxHigh
        property real pickGap: boxGap
        property real pickPad: 16
    }
    // a tracker beside a show's name
    component OfRow: QtObject {
        // on the part Service
        property bool drawn: false
        property real high: 34
        property real gap: 8
        // the room for its sign, and after its last button
        property real cell: 32
        property real right: 0
        // degrees every other one is turned by
        property real turn: 0
        // the size of its score
        property real score: 16
        // over the links below
        property real above: 0
    }
    // an actor's name on the part Named
    component OfNamed: QtObject {
        property bool drawn: false
        property real left: 0
        property real lap: 0
        property real above: 0
    }

    // a show's trackers under their tab
    component OfTrackers: QtObject {
        property real gap: 16
        property real side: 16
        property real top: 14
        // how strong the sign of one without the show is
        property real off: 0.45
        property real rim: 0
        property bool even: false
        // one without the show is as high as its name's row
        property bool headed: false
    }

    // a page's comments in balloons, by the part Say
    component OfBalloons: QtObject {
        property bool drawn: false
        // all of them together, and from a face to its balloon
        property real across: 940
        property real gap: 15
        readonly property OfBalloon each: OfBalloon {}
        readonly property OfBalloon best: OfBalloon {}
    }
    // how large the face is, how wide the balloon, and the room round its words and their size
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
        // the parts Past and Day draw its line of days
        property bool days: false
        // Shows and Statistics stand under the page's name, or this far from the right and over the foot
        property bool under: false
        property real side: 34
        property real foot: 30
        // more room over the tools
        property real above: 0
        // from the day line to rows, row height with and without gap, column gap, a day's name
        property real indent: 0
        property real row: 98
        property real face: 88
        property real gap: 26
        property real day: 52
        property real button: 0
        // panels in a line at the most, drawn by the part PastRow, and the least width of one
        property int columns: 0
        property real least: 270
        property bool slip: false
    }

    component OfStatistics: QtObject {
        property real chart: 220
        // the part Album begins the page
        property bool album: false
        // size of the top numbers, the first one's size and share of the row, and their gap
        property real figure: 28
        property real mainFigure: figure
        property real first: 1
        property real gap: 16
        property bool centred: false
        // shows, types and sites by the part Ranks
        property bool ranks: false
        // their lines side by side; a cover's width and height, a line's height with and without one
        property bool paired: false
        property real coverWide: 28
        property real coverHigh: 40
        property real row: 46
        property real bareRow: 46
    }

    component OfDownloads: QtObject {
        // the painting at the side, and the gap to it
        property real side: 330
        property real gap: 26
        // the painted top ends where it begins
        property bool short: false
        // the page name's size, whether it lies on the painting, and the tools' room over and under
        property real title: 28
        property bool topped: false
        property real tools: 62
        property real toolsFoot: 18
        // a folder: the room over it, and its head
        property real above: 16
        property real head: 61
        property real headTop: 10
        property real headLeft: 0
        property real name: 18
        property real coverX: 0
        property real coverY: 11
        property real coverWide: 36
        property real coverHigh: 50
        // the part Load draws the pictures
        property bool drawn: false
        // an episode row's height, the room at both ends, and the widths of its columns
        property real row: 46
        property real left: 0
        property real right: 0
        property real words: 262
        property real figures: 232
        property real button: 122
        property real bar: 9
        // whether a finished one keeps its bar, shows a tick or a word, and how far it is set in
        property bool doneBar: true
        property bool tick: false
        property bool says: false
        property real done: 0
        // how far one is in figures of this size
        property real percent: 0
        // Play has its full colour until the episode is watched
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
    // the list of pages
    component OfList: QtObject {
        property real wide: 252
        property real left: 24
        property real right: 14
        property real field: right
        property real row: 39
        // between two groups
        property real rule: 19
        // it reaches out over the page
        property real over: 0
        // what each is set to
        property bool said: false
    }
    // the paper under a part's rows
    component OfSheet: QtObject {
        property real side: 0
        property real top: 0
        property real foot: 0
        // the part's name lies on it
        property bool inside: false
    }
    // a tracker
    component OfTile: QtObject {
        property real gapX: 18
        property real gapY: 12
        property real left: 14
        property real right: 14
        property real high: 62
        // over the first, and from a sign to its name
        property real over: 0
        property real apart: 13
        // its button never calls, and this picture tells that it is signed in
        property bool framed: false
        property string mark: ""
        property bool slip: false
    }
    component OfStorage: QtObject {
        property real high: 18
        property real gap: 3
        // a colour's sign under it
        property real key: 11
        property real side: 18
        property real pad: 30
    }

    component OfPlayer: QtObject {
        // the panel's rows and its head, and the corners of its cards
        property real row: 46
        property real head: 56
        property real round: 0
        // how far its title stands out over its upper edge
        property real over: 0
        // how far under that edge its side tabs begin
        property real rail: 14
        property real listName: 16
        // the play button's width to its height
        property real play: 1
    }
}
