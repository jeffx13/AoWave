import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    ink: control.hovered ? Theme.over.primaryInk : Theme.over.text
    ScrapCut {
        anchors.fill: parent
        dark: true
        cut: Scenes.cuts[1]
        color: look.control.hovered ? Theme.over.primary : "#f0403830"
        Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
        line: "#66fff1da"
        edge: 1
        rest: [1, 3, 4, 12]
    }
}
