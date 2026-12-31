import QtQuick

Item {
    id: back
    property bool dialog: false
    // hook is the opener button's centre along the top or -1, rise its bottom's height above
    property real hook: -1
    property real rise: 0
    property real unrolled: 1
    // menu, ask (a question), box (small, on video) or panel (player's, page list ends at rail)
    property string kind: "menu"
    property real rail: 0
    property rect page
    property real strength: 0.93
    readonly property bool overlay: Ui.inOverlay(back)
    readonly property color ink: look.skin?.ink ?? Theme.textPrimary
    Skinned { id: look; anchors.fill: parent; part: "Popup"; control: back }
    // sets an arrow over what lies below, except for a box on video, which opens by itself
    HoverHandler { cursorShape: back.kind === "box" ? undefined : Qt.ArrowCursor }
}
