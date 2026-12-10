import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property real edge: Ui.sp(control.cast ? 5 : 3)
    readonly property bool dark: overlay || Theme.night
    rotation: control.cast ? (control.place % 2 ? 0.6 : -0.5) : 0
    room: inside
    ScrapCut { anchors.fill: parent; color: Scenes.inks(look.dark).print; rest: [1, 2, 4, 8] }
    Rectangle { anchors { fill: parent; margins: look.edge } color: look.dark ? "#3a322b" : "#ece2cd" }
    Item { id: inside; anchors { fill: parent; margins: look.edge } }
}
