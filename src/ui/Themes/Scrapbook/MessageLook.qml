import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool dark: overlay || Theme.night
    ScrapShade { anchors { fill: parent; margins: Ui.sp(4); topMargin: Ui.sp(12) } dark: look.dark; fall: [1, 2, 8, 26] }
    ScrapNote { anchors { fill: parent; topMargin: -Ui.sp(16); rightMargin: -Ui.sp(20) } dark: look.dark }
    ScrapTape {
        readonly property real whole: Ui.sp(80)
        x: look.width * 0.66 + whole - width
        y: -Ui.sp(11)
        dark: look.dark
        width: Math.max(Ui.sp(6), whole * look.control.life)
        height: Ui.sp(21)
        rotation: 4
        pattern: "blue"
    }
}
