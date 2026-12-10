pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Segmented control
    ink: pal.chosenInk
    Rectangle { anchors.fill: parent; color: look.pal.card }
    Rectangle {
        visible: look.control.at >= 0
        x: look.control.offset(Math.max(0, look.control.at))
        width: look.control.widths[Math.max(0, look.control.at)] ?? 0
        height: parent.height
        color: look.pal.chosen
        Behavior on x { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    }
    Repeater {
        model: Math.max(0, look.control.parts.length - 1)
        Rectangle {
            required property int index
            x: look.control.offset(index + 1)
            width: 1.5
            height: look.height
            color: look.pal.key
        }
    }
    Rectangle { anchors.fill: parent; color: "transparent"; border { width: 1.5; color: look.pal.key } }
}
