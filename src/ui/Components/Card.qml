import QtQuick

Item {
    id: card
    // "store" is the bar of stored data, which some themes lay on no sheet
    property string kind: ""
    property real rule: 0
    property bool off: false
    readonly property bool overlay: Ui.inOverlay(card)
    Skinned { anchors.fill: parent; part: "Card"; control: card }
}
