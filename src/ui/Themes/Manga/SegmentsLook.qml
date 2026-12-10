pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Segmented control
    ink: "#1b1718"
    property point at: hover.point.position
    MangaBox { anchors.fill: parent; key: look.pal.key; fill: look.pal.card; ruled: false; off: 0 }
    Repeater {
        model: look.control.parts.length
        Rectangle {
            required property int index
            readonly property bool under: hover.hovered && look.at.x >= x && look.at.x < x + width
            x: look.control.offset(index)
            width: look.control.widths[index] ?? 0
            height: look.height
            color: look.pal.chosen
            opacity: under && index !== look.control.at ? 0.45 : 0
        }
    }
    Rectangle {
        visible: look.control.at >= 0
        x: look.control.offset(Math.max(0, look.control.at))
        width: look.control.widths[Math.max(0, look.control.at)] ?? 0
        height: parent.height
        color: look.pal.chosen
        Behavior on x { NumberAnimation { duration: Theme.dur(110); easing.type: Easing.OutCubic } }
    }
    Repeater {
        model: Math.max(0, look.control.parts.length - 1)
        Rectangle {
            required property int index
            x: look.control.offset(index + 1) - 1
            width: 2
            height: look.height
            color: look.pal.key
        }
    }
    MangaBox { anchors.fill: parent; key: look.pal.key; fill: "transparent" }
    HoverHandler { id: hover }
}
