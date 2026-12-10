pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool current: control["current"]
    ink: current ? "#1b1718" : pal.text
    Rectangle { visible: look.current; anchors { fill: parent; margins: -1 } color: "#1b1718" }
    Rectangle { visible: look.current || look.control["hovered"]; anchors { fill: parent; margins: look.current ? 1 : 0 } color: look.current ? "#ffe200" : look.pal.chosen; opacity: look.current ? 1 : 0.55 }
    Item {
        id: dots
        readonly property real from: look.control["wordsEnd"] ?? 0
        visible: (look.control["said"] ?? "") !== ""
        x: from
        y: look.control["wordsLow"] ?? 0
        opacity: 0.55
        Repeater {
            model: dots.visible ? Math.max(0, Math.floor((look.control["saidStart"] - dots.from - Ui.sp(4)) / Ui.sp(5))) : 0
            Rectangle {
                required property int index
                x: index * Ui.sp(5)
                width: 2 * Ui.uiScale
                height: width
                radius: width / 2
                color: look.ink
            }
        }
    }
}
