pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property PopupBack control
    readonly property bool bare: overlay && control.kind !== "menu"
    readonly property bool hung: !bare && !control.dialog
    Rectangle {
        visible: look.hung
        x: Ui.sp(4)
        y: Ui.sp(6)
        width: parent.width
        height: parent.height * look.control.unrolled
        color: Theme.isLight && !look.overlay ? "#4214233b" : "#66000000"
    }
    Loader {
        anchors.fill: parent
        active: look.control.dialog
        sourceComponent: Mount { ground: look.pal.raised }
    }
    Rectangle {
        visible: !look.control.dialog
        width: parent.width
        height: parent.height * look.control.unrolled
        color: look.bare ? Qt.alpha(look.pal.paper, look.control.strength) : look.pal.raised
        border { width: 1.5; color: look.pal.key }
        WavePaper { visible: !look.bare; anchors { fill: parent; margins: 1.5 } }
        Rectangle {
            visible: parent.height > 12
            anchors { fill: parent; margins: 4; topMargin: look.hung ? Ui.sp(8) : 4 }
            color: "transparent"
            border { width: 1; color: look.bare ? "#4df3e7cb" : look.pal.line }
        }
    }
    Rectangle {
        visible: look.control.rail > 0
        anchors { top: parent.top; bottom: parent.bottom; margins: 4 }
        x: look.control.rail
        width: 1
        color: "#40f3e7cb"
    }
    Loader {
        active: look.hung
        anchors { left: parent.left; right: parent.right; margins: -Ui.sp(10) }
        sourceComponent: Item {
            id: dowel
            readonly property bool dark: Theme.night || look.overlay
            readonly property bool corded: look.control.hook >= 0 && look.control.rise >= Ui.sp(12)
            readonly property real peg: Math.max(Ui.sp(26), Math.min(width - Ui.sp(26), look.control.hook + Ui.sp(10)))
            readonly property real nail: -look.control.rise + Ui.sp(4)
            Repeater {
                model: dowel.corded ? [Ui.sp(5), dowel.width - Ui.sp(5)] : []
                Rectangle {
                    required property real modelData
                    x: modelData
                    y: -2 - height / 2
                    width: Math.hypot(dowel.peg - x, dowel.nail + 2)
                    height: 1.4
                    transformOrigin: Item.Left
                    rotation: Math.atan2(dowel.nail + 2, dowel.peg - x) * 180 / Math.PI
                    antialiasing: true
                    color: dowel.dark ? "#d9cba6" : "#4a3120"
                }
            }
            Rectangle {
                visible: dowel.corded
                x: dowel.peg - width / 2
                y: dowel.nail - height / 2
                width: Ui.sp(8)
                height: width
                radius: width / 2
                color: "#4a2a17"
                border { width: 1; color: "#1d0f08" }
            }
            Rectangle {
                x: Ui.sp(6)
                y: -height / 2
                width: parent.width - 2 * x
                height: Ui.sp(7)
                color: dowel.dark ? "#7c4c2a" : "#5a341c"
                border { width: 1; color: dowel.dark ? "#d9a56e" : "#1d0f08" }
                Rectangle { x: 2; y: Math.round(parent.height * 0.28); width: parent.width - 4; height: 1; color: "#b07a48" }
            }
            Repeater {
                model: [0, 1]
                Rectangle {
                    required property int modelData
                    x: modelData ? dowel.width - width : 0
                    y: -height / 2
                    width: Ui.sp(9)
                    height: Ui.sp(12)
                    radius: Ui.sp(3)
                    color: dowel.dark ? "#7c4c2a" : "#3b2112"
                    border { width: 1; color: dowel.dark ? "#d9a56e" : "#140a05" }
                    Rectangle { x: Ui.sp(2); y: Ui.sp(2.5); width: Ui.sp(5); height: 1.5; radius: 1; color: "#a8714a" }
                }
            }
        }
    }
}
