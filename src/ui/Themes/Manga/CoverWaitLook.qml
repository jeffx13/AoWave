pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property SkeletonCard control
    readonly property real high: control.footed
    readonly property real held: control.held
    holds: true
    Item {
        visible: look.held >= 0
        y: (parent.height - look.high) * (1 - look.held)
        width: parent.width
        height: parent.height - look.high - y
        clip: true
        Loader {
            y: -parent.y
            width: look.width
            height: look.height
            active: look.held >= 0
            sourceComponent: MangaPane {
                source: look.control.cover
                decodeWidth: 304
                wide: 304
                crop: 0.5
                pencil: true
                waits: true
                light: Theme.night ? 0.92 : 1
            }
        }
        Dashes { pencil: "#993f9fd6"; x: Ui.sp(6); y: Ui.sp(6) - parent.y; width: look.width - Ui.sp(12); height: look.height - look.high - Ui.sp(12) }
        Rectangle { width: parent.width; height: 2; color: "#3f9fd6" }
    }
    Loader { anchors.fill: parent; active: look.held < 0; sourceComponent: waiting }
    Component {
        id: waiting
        Item {
            Rectangle { x: 2; y: 2; width: parent.width + Ui.sp(6) - 2; height: parent.height + Ui.sp(6) - 2; color: Theme.night ? "#6d6462" : "#1b1718" }
            Rectangle { anchors { fill: parent; margins: -2 } color: "#1b1718" }
            Rectangle {
                anchors.fill: parent
                color: Theme.night ? "#ebe3d5" : "#fffdf8"
                Dashes { pencil: "#993f9fd6"; anchors { fill: parent; margins: Ui.sp(6); bottomMargin: look.high + Ui.sp(6) } }
                MangaSketch { anchors { fill: parent; margins: Ui.sp(8); bottomMargin: look.high + Ui.sp(6) } kind: look.control.place + Math.floor(look.control.place / 8) }
            }
            Rectangle { y: look.control.framed; width: parent.width; height: 2; color: "#1b1718" }
        }
    }
}
