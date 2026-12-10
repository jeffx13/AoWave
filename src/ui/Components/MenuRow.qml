import QtQuick

Item {
    id: row
    property bool hot: false
    property bool on: false
    property bool danger: false
    readonly property bool overlay: Ui.inOverlay(row)
    readonly property color ink: look.skin?.ink ?? Theme.textPrimary
    Skinned { id: look; anchors.fill: parent; part: "MenuRow"; control: row }
}
