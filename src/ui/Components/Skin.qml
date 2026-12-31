import QtQuick
import App

Item {
    property Place lies: null
    readonly property int side: lies?.side ?? 0
    readonly property bool overlay: side === 1
    readonly property Shades pal: side === 1 ? Theme.over : side === 2 ? Theme.slip : Theme.pal
    property color ink: pal.text
    property real inset: 0
    property real foot: 0
    property Item room: null
    // {shape, cut, rim, top}, cut is the shape's edge share that stays rim wide, top a tall picture's part
    property var cut: null
    property SlipFrame frame: Ui.plainSlip
    property int headline: 25
    property real told: 1
    property bool holds: false
    property bool watches: false
    property bool draws: false
    property bool steady: false
    property real tall: 0
    // in degrees
    property real tilt: 0
    property real rise: -1
    property real grow: 0
    property real brim: Ui.sp(2)
    property real sink: 0
    property real drift: 0
    property real glow: 1
    property var wordInk: null
    property real tail: 0
    property int figure: 17
    property bool nook: false
    property bool takes: false
    property bool busy: false
    property bool ready: true
}
