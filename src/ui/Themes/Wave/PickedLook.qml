import QtQuick
import App

Skin {
    required property SelectionBar control
    ink: "#fff4dc"
    Rectangle { y: Ui.sp(6); width: parent.width; height: parent.height; color: "#330a1220" }
    Rectangle {
        anchors.fill: parent
        color: "#1f4a78"
        border { width: 1.5; color: "#14233b" }
        Rectangle { anchors { fill: parent; margins: 3 } color: "transparent"; border { width: 1; color: "#66fff0d2" } }
    }
    Swell {
        id: hem
        anchors { left: parent.left; right: parent.right; top: parent.bottom; topMargin: -1.5 }
        height: Ui.sp(9)
        transform: Scale { origin.y: hem.height / 2; yScale: -1 }
        kind: 4
        period: Ui.sp(46)
        water: "#1f4a78"
        foam: "#fbf4e2"
    }
}
