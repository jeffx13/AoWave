import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property MenuRow control
    ink: control.hot ? Scenes.tabInk : control.danger ? pal.bad : control.on ? pal.link : pal.text
    ScrapStroke {
        visible: shown > 0
        anchors { fill: parent; margins: Ui.sp(2); topMargin: Ui.sp(3); bottomMargin: Ui.sp(1) }
        shape: "mark"
        ink: look.pal.chosen
        shown: look.control.hot ? 1 : 0
        pace: 120
    }
}
