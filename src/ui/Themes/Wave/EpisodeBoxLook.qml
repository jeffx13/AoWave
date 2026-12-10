pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    readonly property bool lit: control.now || control.picked
    ink: lit ? pal.chosenInk : control.seen && !control.hovered ? pal.sub : pal.text
    opacity: control.early ? 0.5 : 1
    Rectangle {
        anchors.fill: parent
        color: look.lit ? look.pal.chosen : look.control.hovered ? look.pal.tint : look.control.seen ? "transparent" : look.pal.card
        border { width: look.control.aside ? 0 : 1.5; color: look.pal.key }
    }
    Loader {
        anchors { right: parent.right; top: parent.top; margins: Ui.sp(2) }
        width: Ui.sp(18)
        height: width
        active: look.control.seen
        sourceComponent: Skinned { part: "Seen"; control: look.control }
    }
}
