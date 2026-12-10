import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property ChipBack control
    readonly property bool dark: overlay || Theme.night
    ink: Scenes.inks(dark).capInk
    Rectangle {
        anchors.fill: parent
        radius: Ui.sp(4)
        color: Scenes.inks(look.dark).cap
        ScrapShade { z: -1; anchors.fill: parent; radius: Ui.sp(4); dark: look.dark; fall: [1, 1, 2, 3]; spread: 1 }
    }
}
