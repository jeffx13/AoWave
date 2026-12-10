pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property IconButton control
    readonly property bool inBar: control.size === "top"
    readonly property bool dark: overlay || (inBar && Theme.night)
    // the water stays at the foot, so the sign keeps its ink
    ink: control.primary ? pal.primaryInk
         : control.destructive ? (control.hovered ? pal.bad : pal.sub)
         : control.size === "bar" ? (control.active ? "#ffcf6b" : "#fff4dc")
         : control.active ? (control.framed ? pal.chosenInk : pal.link)
         : inBar ? (dark ? "#fff4dc" : "#14233b") : control.framed || overlay && !control.size ? pal.text
         : control.hovered ? pal.link : overlay ? pal.text : pal.sub

    Loader {
        anchors.fill: parent
        active: look.inBar || look.control.primary || look.control.size === "overlay" || look.control.size === "play"
        sourceComponent: Rectangle {
            radius: height / 2
            color: look.control.primary || look.control.size === "play" ? look.pal.primary
                 : look.dark ? (look.overlay ? "#b30e1c31" : "#eb162843") : "#ebfbf4e2"
            border { width: 1.5; color: look.control.primary ? "transparent" : look.dark ? (look.overlay ? "#99f3e7cb" : "#d9cba6") : "#14233b" }
        }
    }
    Loader {
        anchors.fill: parent
        active: look.control.framed && !look.control.primary
        sourceComponent: Rectangle {
            color: look.control.active ? look.pal.chosen : look.pal.card
            border { width: 1.5; color: look.pal.key }
            Rectangle {
                visible: !look.control.active
                anchors { fill: parent; margins: 4 }
                color: "transparent"
                border { width: 1; color: look.pal.line }
            }
            Foot { wet: look.control.hovered && look.control.enabled; water: look.control.active ? "#8fb9c4" : "#3f7fb5" }
        }
    }
}
