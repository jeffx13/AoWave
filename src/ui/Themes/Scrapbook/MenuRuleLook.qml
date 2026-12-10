import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Item control
    Rectangle {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Ui.sp(10) }
        height: 1.5
        color: Scenes.inks(look.overlay || Ui.film || Theme.night).redRule
    }
}
