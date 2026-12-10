import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    ScrapCut { anchors.fill: parent; cut: Scenes.cuts[1]; color: Scenes.inks(Theme.night).slip; rest: [1, 1.4, 2, 7] }
    ScrapLine {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(6); rightMargin: Ui.sp(6) }
        height: Ui.sp(6)
        thick: Ui.sp(6)
        thin: Ui.sp(4)
        share: look.control.played
        over: look.pal.primary
    }
}
