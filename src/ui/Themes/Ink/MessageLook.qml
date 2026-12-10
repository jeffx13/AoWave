pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import App

Skin {
    id: look
    required property var control
    // how much of the paper is out; it overshoots a little
    property real out: 1
    told: Math.max(0, Math.min(1, (out - 0.6) / 0.3))
    SequentialAnimation {
        running: true
        PropertyAction { target: look; property: "out"; value: Theme.reduceMotion ? 1 : 0 }
        PauseAnimation { duration: Theme.dur(110) }
        NumberAnimation { target: look; property: "out"; to: 1.08; duration: Theme.dur(170); easing.type: Easing.OutCubic }
        NumberAnimation { target: look; property: "out"; to: 0.97; duration: Theme.dur(70) }
        NumberAnimation { target: look; property: "out"; to: 1; duration: Theme.dur(60) }
    }
    component Rod: Item {
        anchors { left: parent.left; right: parent.right; margins: -Ui.sp(9) }
        height: Ui.sp(10)
        Rectangle {
            anchors.fill: parent
            radius: 2
            color: "#d9cdb2"
            Rectangle {
                anchors { fill: parent; leftMargin: Ui.sp(7); rightMargin: Ui.sp(7) }
                gradient: Gradient {
                    GradientStop { position: 0; color: "#2b2119" }
                    GradientStop { position: 0.6; color: "#2b2119" }
                    GradientStop { position: 1; color: "#1c1510" }
                }
            }
        }
    }
    component Cord: Rectangle {
        property real slope: 1
        x: parent.width / 2 + slope * Ui.sp(30) - width / 2
        y: -Ui.sp(26) - height / 2
        width: Ui.sp(68)
        height: Math.max(1.5, Ui.sp(2))
        rotation: slope * 28
        color: look.pal.primary
        antialiasing: true
    }
    Cord { slope: -1 }
    Cord { slope: 1 }
    RectangularShadow { width: parent.width; height: paper.height; offset.y: Ui.sp(8); blur: Ui.sp(26); color: "#40000000" }
    Rectangle { id: paper; width: parent.width; height: Math.max(0, parent.height * look.out); color: look.pal.raised }
    Rod { y: -height }
    Rod { y: paper.height }
}
