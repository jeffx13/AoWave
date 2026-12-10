import QtQuick

// what is built once asked for; a popup in it takes it, as large as its opener, for its parent
Loader {
    default property Component body
    readonly property var kept: item
    // whether a popup in it is open
    readonly property bool up: kept?.visible === true
    function made(): var {
        active = true
        return item
    }
    active: false
    sourceComponent: body
}
