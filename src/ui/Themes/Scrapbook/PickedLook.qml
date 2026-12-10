import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property SelectionBar control
    readonly property bool dark: overlay || Theme.night
    ScrapShade { anchors { fill: parent; margins: Ui.sp(3) } dark: look.dark; fall: [2, 5, 8, 24] }
    // no Shape, which keeps the old light's colour and leaves pale words on pale paper
    ScrapCut {
        anchors.fill: parent
        casts: false
        cut: [0, 0.06, 1, 0, 0.994, 0.96, 0.004, 1]
        color: Scenes.inks(look.dark).slip
        line: Scenes.inks(look.dark).edge
        edge: look.dark ? 1 : 0
    }
}
