pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Card control
    readonly property bool dark: overlay || Theme.night
    readonly property bool open: control.kind === "store" || control.kind === "picks"
    Loader {
        anchors.fill: parent
        active: !look.open
        sourceComponent: ScrapPaper {
            dark: look.dark
            Rectangle {
                visible: look.control.rule > 0 && parent.height - look.control.rule > Ui.sp(24)
                x: Ui.sp(16)
                y: look.control.rule
                width: parent.width - 2 * x
                height: 2
                color: Scenes.inks(look.dark).redRule
            }
        }
    }
}
