import QtQuick

Skin {
    required property Item control
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "#fff4dc"
        border { width: 2; color: "#14233b" }
        Rectangle { anchors { fill: parent; margins: parent.width * 0.29 } radius: width / 2; color: "#b8321c" }
    }
}
