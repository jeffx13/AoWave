import QtQuick

Connections {
    required property var view
    property real at: NaN
    readonly property bool holding: !isNaN(at)

    // forgets the place, for a list that has become another one
    function drop() { at = NaN }
    // of several resets in a row only the first still sees the place
    function onModelAboutToBeReset() {
        if (holding || view.count === 0) return
        at = view.contentY - view.originY
        Qt.callLater(restore)
    }
    function restore() {
        if (!holding) return
        view.forceLayout()
        view.contentY = view.originY + at
        view.returnToBounds()
        drop()
    }
}
