import QtQuick

Item {
    id: card
    // "store" is the bar of what is stored, which some themes lay on no sheet
    property string kind: ""
    // how far down its head ends, where a theme may draw a line
    property real rule: 0
    // of a tracker the show is not on
    property bool off: false
    readonly property bool overlay: Ui.inOverlay(card)
    Skinned { anchors.fill: parent; part: "Card"; control: card }
}
