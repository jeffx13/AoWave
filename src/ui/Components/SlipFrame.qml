import QtQuick

// lengths are pixels at 100 %, before Ui.sp
QtObject {
    // "corner", "page" for all of it, else the window's middle
    property string place: ""
    property real width: 0
    property real left: 18
    property real top: 18
    property real right: 18
    property real bottom: 18
    property real apart: 10
    property bool slip: false
    property bool small: false
    property bool worded: false
    property bool centred: false
    property bool cross: false
    property bool across: false
    // both in ms
    property int folds: 0
    property int mends: 0
    property bool veil: false
    property real slam: 1
}
