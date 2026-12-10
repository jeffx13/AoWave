import QtQuick

// a paper slip's layout, lengths in pixels at 100 % before Ui.sp
QtObject {
    // "corner", or "page" for all of it, if not the window's middle
    property string place: ""
    property real width: 0
    property real left: 18
    property real top: 18
    property real right: 18
    property real bottom: 18
    // between two buttons
    property real apart: 10
    // in the colours of the paper that lies on a painting
    property bool slip: false
    property bool small: false
    // Cancel is a button with its word, and stands under the words
    property bool worded: false
    property bool centred: false
    // the small cross is in the corner, not in the row
    property bool cross: false
    // it comes in from the side
    property bool across: false
    // for an error, ms until it folds away and ms it mends before trying again
    property int folds: 0
    property int mends: 0
    // the page behind it goes dark, and it slams down from this size
    property bool veil: false
    property real slam: 1
}
