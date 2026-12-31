import QtQuick

Loader {
    default property Component body
    readonly property var kept: item
    readonly property bool up: kept?.visible === true
    function made(): var {
        active = true
        return item
    }
    active: false
    sourceComponent: body
}
