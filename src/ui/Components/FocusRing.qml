import QtQuick

Rectangle {
    property bool shown: false
    property real outset: Ui.sp(3)

    anchors { fill: parent; margins: -outset }
    visible: shown
    color: "transparent"
    radius: Ui.sp(4)
    border { width: 2; color: Ui.inOverlay(parent) ? Theme.over.link : Theme.textAccent }
}
