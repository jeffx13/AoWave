import QtQuick
import QtQuick.Effects
import App

Item {
    id: mount
    property color ground: "#f7ecd3"
    property real picture: 0
    default property alias content: pane.data
    RectangularShadow {
        anchors.fill: board
        offset.y: Ui.sp(18)
        blur: Ui.sp(40)
        color: "#66081020"
    }
    Rectangle {
        id: board
        anchors { fill: parent; margins: -Ui.sp(8) }
        color: "#fbf4e2"
        border { width: 1.5; color: "#14233b" }
    }
    Rectangle {
        anchors.fill: parent
        color: mount.ground
        border { width: 2; color: "#14233b" }
        WavePaper { anchors { fill: parent; margins: 2 } }
    }
    Item {
        id: pane
        visible: mount.picture > 0
        x: 2
        y: 2
        width: parent.width - 4
        height: Math.max(0, mount.picture - 2)
        clip: true
    }
    Rectangle { visible: mount.picture > 0; x: 2; y: mount.picture; width: parent.width - 4; height: 2; color: "#14233b" }
}
