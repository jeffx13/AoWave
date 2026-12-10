import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: foot
    property string paper: "library"
    readonly property var cutting: Scenes.tops[paper]
    clip: true
    Item {
        anchors.fill: parent
        rotation: 180
        ScrapPic {
            readonly property real grown: Math.max(Ui.sp(1000) / 1000, foot.width / foot.cutting[1])
            readonly property real room: Ui.sp(14)
            width: foot.cutting[1] * grown
            height: foot.cutting[2] * grown + room
            y: foot.height - height
            name: "top-" + foot.cutting[0]
            dim: "paper"
            rim: Qt.vector4d(0, 0, 0, room)
            cut: Qt.vector4d(0, 0, 0, 0.002)
            casts: true
            fall: Qt.vector4d(-0.5, 2, -1, 8)
        }
    }
}
