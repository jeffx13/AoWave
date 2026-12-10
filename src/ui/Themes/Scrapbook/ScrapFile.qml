import QtQuick
import App

Item {
    id: file
    property color hue
    property bool open: false
    property bool hovered: false
    property bool dark: Theme.night
    property color paper: dark ? Theme.over.card : Theme.pal.card
    property real rise: open ? Ui.sp(6) : hovered ? Ui.sp(3) : 0
    property real sink: open ? Ui.sp(4) : 0
    Behavior on rise { NumberAnimation { duration: Theme.dur(140); easing.type: Easing.OutCubic } }
    Behavior on sink { NumberAnimation { duration: Theme.dur(140) } }
    ScrapShade { anchors.fill: card; anchors.bottomMargin: file.sink; radius: Ui.sp(6); dark: file.dark; fall: [0, 2, 0, 2] }
    Rectangle {
        id: card
        anchors { fill: parent; topMargin: -file.rise; bottomMargin: -file.sink }
        topLeftRadius: Ui.sp(6)
        topRightRadius: Ui.sp(7)
        color: file.hue
        Rectangle {
            visible: !file.open
            anchors { fill: parent; topMargin: Ui.sp(5) }
            color: file.paper
        }
    }
}
