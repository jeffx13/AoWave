import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property IconButton control
    readonly property bool dark: overlay || Theme.night
    // a dot sets a title bar button off the patterned paper, until the page scrolls
    readonly property bool dot: control.size === "top"
    readonly property bool snipped: control.framed || control.size === "play" || control.size === "overlay" || control.primary
    readonly property bool held: control.active && !control.primary
    readonly property real edge: control.size !== "bar" ? 0 : Ui.sp(control.primary ? -3 : 4)
    property real lift: snipped && control.hovered && control.enabled && !control.down ? 1 : 0
    Behavior on lift { NumberAnimation { duration: Theme.dur(130); easing.type: Easing.OutCubic } }
    // an error that waits
    readonly property bool flag: dot && control.destructive
    ink: control.primary || control.size === "play" || flag ? "#ffffff"
         : control.size === "bar" ? (held ? "#2f251c" : "#ffffff")
         : held && snipped ? "#2f251c"
         : control.destructive ? (control.hovered ? pal.bad : pal.sub)
         : held ? pal.link : snipped || dot || control.hovered || overlay ? pal.text : pal.sub

    Rectangle {
        visible: look.dot && !look.flag
        anchors { fill: parent; margins: Ui.sp(1) }
        radius: width / 2
        color: look.overlay ? "#59000000" : look.pal.card
        opacity: Ui.scrolled > 6 && !look.overlay ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
        ScrapShade { visible: !look.overlay; z: -1; anchors.fill: parent; radius: width / 2; dark: look.dark; fall: [1, 2, 1, 4] }
    }
    ScrapCut {
        id: slapped
        visible: look.flag
        anchors { fill: parent; margins: Ui.sp(1) }
        rotation: look.control.hovered ? 0 : -5
        cut: Scenes.cuts[2]
        color: look.pal.primary
        rest: [1, 1.2, 2, 6]
        onVisibleChanged: if (visible) slap.restart()
        NumberAnimation { id: slap; target: slapped; property: "scale"; from: 1.6; to: 1; duration: Theme.dur(170); easing.type: Easing.InQuad }
    }
    ScrapCut {
        visible: look.snipped || look.held && look.control.size === "bar"
        anchors { fill: parent; margins: look.edge; topMargin: look.edge - 2 * look.lift; bottomMargin: look.edge + 2 * look.lift }
        rotation: -1.2 * look.lift
        dark: look.dark
        cut: Scenes.cuts[Scenes.pick(look.control.iconName, 3)]
        color: look.control.primary || look.control.size === "play" ? look.pal.primary : look.held ? look.pal.chosen : look.pal.card
        lit: look.dark && !look.control.primary && !look.held && look.control.size !== "play"
        rest: look.control.down ? [0, 2, 0, 1] : [1, 1.2, 2, 6]
        raised: [1, 2, 6, 12]
        lift: look.lift
    }
    Binding { target: look.control.contentItem; property: "rotation"; value: -1.2 * look.lift; when: look.snipped && !look.control.busy }
    Binding { target: look.control; property: "bottomPadding"; value: 4 * look.lift; when: look.snipped }
}
