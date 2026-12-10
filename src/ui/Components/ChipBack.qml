import QtQuick

Item {
    id: back
    property bool hovered: false
    // its list is open
    property bool held: false
    // on, or set to something of its own
    property bool picked: false
    property bool interactive: true
    // a key of the keyboard
    property bool cap: false
    // its place in a row of filters, which a theme may draw as a file's tabs
    property int filed: -1
    // for theme colours, "tag" a genre, "shelf" a show's list, "option" a filter's choice
    property string use: ""
    property color tint: "transparent"
    readonly property bool overlay: Ui.inOverlay(back)
    readonly property color ink: look.skin?.ink ?? Theme.textPrimary
    // room before the words, for a mark of the theme's
    readonly property real lead: look.skin?.inset ?? 0
    Skinned { id: look; anchors.fill: parent; part: back.cap ? "Cap" : "Chip"; control: back }
}
