pragma ComponentBehavior: Bound
import QtQuick

Skin {
    id: look
    required property var control
    // the words stay above the water
    foot: 8
    Rectangle { x: Ui.sp(4); y: Ui.sp(6); width: parent.width; height: parent.height; color: Theme.night ? "#66000000" : "#4714233b" }
    Rectangle {
        id: paper
        anchors.fill: parent
        color: look.pal.raised
        border { width: 1.5; color: look.pal.key }
        Item {
            anchors { left: parent.left; bottom: parent.bottom; margins: 1.5 }
            width: Math.max(0, look.control.clear - Ui.sp(8))
            height: Ui.sp(19)
            clip: true
            Swell {
                anchors { left: parent.left; right: parent.right }
                height: parent.height
                y: height * (1 - look.control.life)
                kind: 6
                period: Ui.sp(60)
                lap: 2.4
                water: Theme.night ? "#2c5f94" : "#1f4a78"
                foam: Theme.night ? "#d9cfb9" : "#fbf4e2"
            }
            Rectangle {
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: Ui.sp(46)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(paper.color, 0) }
                    GradientStop { position: 1; color: paper.color }
                }
            }
        }
        Rectangle { anchors { fill: parent; margins: 4 } color: "transparent"; border { width: 1; color: look.pal.line } }
    }
}
