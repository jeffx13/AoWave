import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool dark: overlay || Theme.night
    ink: control.chosen ? Scenes.tabInk : pal.text
    foot: control.stacked ? 0 : Ui.sp(7)
    ScrapFile {
        anchors { fill: parent; topMargin: Ui.sp(look.control.stacked ? 2 : 6); bottomMargin: look.foot }
        hue: Scenes.tabs[[0, 1, 2, 4, 5, 3, 6][look.control.index % 7]]
        open: look.control.chosen
        hovered: look.control.hovered
        dark: look.dark
    }
}
