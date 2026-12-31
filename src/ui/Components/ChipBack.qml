import QtQuick

Item {
    id: back
    property bool hovered: false
    property bool held: false
    property bool picked: false
    property bool interactive: true
    property bool cap: false
    property int filed: -1
    // "tag" a genre, "shelf" a show's list, "option" a filter's choice
    property string use: ""
    property color tint: "transparent"
    readonly property bool overlay: Ui.inOverlay(back)
    readonly property color ink: look.skin?.ink ?? Theme.textPrimary
    readonly property real lead: look.skin?.inset ?? 0
    Skinned { id: look; anchors.fill: parent; part: back.cap ? "Cap" : "Chip"; control: back }
}
