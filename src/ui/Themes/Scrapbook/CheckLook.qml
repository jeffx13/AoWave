import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property AppCheckBox control
    readonly property bool dark: overlay || Theme.night
    ScrapCut {
        anchors.fill: parent
        cut: Scenes.cuts[0]
        dark: look.dark
        color: look.pal.card
        line: look.control.hovered ? look.pal.accent : Scenes.inks(look.dark).edge
        edge: 1.5
        rest: [0, 1, 1, 2]
    }
    Tinted {
        visible: look.control.checkState === Qt.Checked
        x: parent.width * 0.12
        y: -parent.height * 0.08
        width: parent.width * 0.98
        height: width * 32 / 36
        source: "qrc:/App/resources/themes/scrapbook/tick.webp"
        ink: Scenes.inks(look.dark).red
    }
    ScrapStroke {
        visible: look.control.checkState === Qt.PartiallyChecked
        anchors { left: parent.left; right: parent.right; margins: Ui.sp(4); verticalCenter: parent.verticalCenter }
        height: Ui.sp(8)
        ink: Scenes.inks(look.dark).red
    }
}
