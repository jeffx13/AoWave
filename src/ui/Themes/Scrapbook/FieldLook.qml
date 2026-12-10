import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property FieldBackground control
    readonly property bool dark: overlay || Theme.night
    readonly property var inks: Scenes.inks(dark)
    ScrapShade { anchors.fill: parent; radius: 3; dark: look.dark; fall: [0, 1, 1, 2] }
    Rectangle {
        anchors.fill: parent
        radius: 3
        color: look.inks.field
        border { width: 1; color: look.inks.edge }
        Rectangle { x: 1; y: parent.height - Ui.sp(9); width: parent.width - 2; height: 1.5; color: look.inks.rule }
    }
    ScrapStroke {
        visible: shown > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Math.min(Ui.sp(36), parent.width * 0.2); rightMargin: Ui.sp(12); bottomMargin: Ui.sp(3) }
        height: Ui.sp(9)
        ink: look.inks.red
        shown: look.control.focused ? 1 : 0
    }
}
