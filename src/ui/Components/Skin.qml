import QtQuick
import App

Item {
    property Place lies: null
    readonly property int side: lies?.side ?? 0
    readonly property bool overlay: side === 1
    readonly property Shades pal: side === 1 ? Theme.over : side === 2 ? Theme.slip : Theme.pal
    // what the control reads back: word colour, room at its edges (a tab's words go left by it) and foot
    property color ink: pal.text
    property real inset: 0
    property real foot: 0
    // where the control's own picture goes, if not all over it
    property Item room: null
    // {shape, cut, rim, top}; cut is the shape's edge share that stays rim wide, top a tall picture's part
    property var cut: null
    // of a slip that stands on its own (the loader's, an error's) or bears an empty list's words
    property SlipFrame frame: Ui.plainSlip
    // title size of an empty list
    property int headline: 25
    // how much of a message's or error's words show while it opens
    property real told: 1
    // of a cover's stand-in, whether it comes over a held one itself rather than fading in
    property bool holds: false
    // whether a part over the pages follows the pointer
    property bool watches: false
    // whether it draws the control's own picture too
    property bool draws: false
    // of a page's top, what lies on it scrolls away with it without fading
    property bool steady: false
    // height of a page's top or a menu's rule, if not the usual
    property real tall: 0
    // degrees a print lies askew until the pointer straightens it, the Skip button always
    property real tilt: 0
    // how far up it then comes, if not as usual, and how much it grows
    property real rise: -1
    property real grow: 0
    // the room at both sides of an episode's name
    property real brim: Ui.sp(2)
    // how far a stamp pushes a print, a cover sits below its place or a figure above its own
    property real sink: 0
    // how far a thing that is sent off is from its place, to the side
    property real drift: 0
    // how bright what lies on the side bar is, less where the bar steps back beside a video
    property real glow: 1
    // colour of words and buttons over an episode's line or a side bar mark
    property var wordInk: null
    // room after an episode's name, for a mark there, or under a show's facts, if not as over them
    property real tail: 0
    // size of a numbered box's number, and whether it stands in the upper corner
    property int figure: 17
    property bool nook: false
    // whether a part over the pages takes presses on empty spots
    property bool takes: false
    // keeps a count's badge shown at zero while its part still animates
    property bool busy: false
    property bool ready: true
}
