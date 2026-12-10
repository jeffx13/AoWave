pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property AppButton control
    readonly property bool wet: control.hovered && control.enabled && !control.flat
    // a disabled button drops its fill, or its words could not be read once faded
    readonly property bool filled: (control.primary && control.enabled) || control.on
    // the water never reaches the label, which keeps its ink
    ink: filled ? pal.chosenInk
         : control.destructive && !control.flat ? (overlay || Theme.night ? "#ff9d80" : pal.primary)
         : control.flat ? (control.hovered ? (control.destructive ? pal.bad : overlay ? pal.lit : pal.link) : overlay ? pal.text : pal.sub)
         : pal.text

    Rectangle {
        anchors.fill: parent
        visible: !look.control.flat
        color: !look.filled ? look.pal.card : look.control.primary ? look.pal.primary : look.pal.chosen
        border { width: 1.5; color: look.control.primary && !look.filled ? look.pal.primary : look.pal.key }
        Foot {
            wet: look.wet
            water: look.control.primary ? "#f3c9a6" : look.control.on ? "#8fb9c4" : "#3f7fb5"
            foam: look.control.primary ? "#fff0d2" : "#fffaf0"
        }
        Rectangle {
            visible: !look.control.on
            anchors { fill: parent; margins: 4 }
            color: "transparent"
            border { width: 1; color: look.filled && look.control.primary ? "#80fff0d2" : look.pal.line }
        }
    }
}
