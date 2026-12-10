import QtQuick
import App

Item {
    id: balloon
    property color fill: Theme.pal.raised
    property color line: Theme.pal.key
    property real rim: 3
    property real round: Ui.sp(20)
    property bool shaded: true
    // where the tail leaves the top edge, or the left one with side on; -1 for no tail
    property real tail: -1
    property bool side: false
    Rectangle { visible: balloon.shaded; x: Ui.sp(6); y: Ui.sp(7); width: parent.width; height: parent.height; radius: balloon.round; color: Theme.night ? "#99000000" : "#591b1718" }
    Rectangle { anchors.fill: parent; radius: balloon.round; color: balloon.line }
    Rectangle { anchors { fill: parent; margins: balloon.rim } radius: Math.max(0, balloon.round - balloon.rim); color: balloon.fill }
    Item {
        visible: balloon.tail >= 0
        x: balloon.side ? balloon.rim - Ui.sp(20) : balloon.tail - Ui.sp(13)
        y: balloon.side ? balloon.tail - Ui.sp(11) : balloon.rim - Ui.sp(17)
        width: Ui.sp(balloon.side ? 20 : 26)
        height: Ui.sp(balloon.side ? 22 : 17)
        MangaCut {
            anchors.fill: parent
            fill: balloon.line
            a: balloon.side ? Qt.point(0, height * 0.72) : Qt.point(width * 0.24, 0)
            b: balloon.side ? Qt.point(width, 0) : Qt.point(width * 0.3, 0)
            c: Qt.point(width, height)
            d: balloon.side ? Qt.point(0, height * 0.78) : Qt.point(0, height)
        }
        MangaCut {
            anchors.fill: parent
            fill: balloon.fill
            a: balloon.side ? Qt.point(width * 0.3, height * 0.66) : Qt.point(width * 0.31, height * 0.34)
            b: balloon.side ? Qt.point(width + 1, height * 0.2) : Qt.point(width * 0.36, height * 0.34)
            c: balloon.side ? Qt.point(width + 1, height * 0.8) : Qt.point(width * 0.82, height + 1)
            d: balloon.side ? Qt.point(width * 0.3, height * 0.72) : Qt.point(width * 0.18, height + 1)
        }
    }
}
