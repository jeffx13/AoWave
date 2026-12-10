import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property EpisodeTile control
    inset: Ui.sp(11)
    ink: control.now ? Scenes.tabInk : pal.sub
    wordInk: control.now ? Scenes.tabInk : null
    opacity: control.early ? 0.75 : 1
    Rectangle { anchors { fill: parent; bottomMargin: 1 } visible: look.control.now || look.control.hovered; color: look.control.now ? look.pal.chosen : Qt.alpha(look.pal.chosen, 0.26) }
    Rectangle { visible: look.control.now; width: Ui.sp(5); height: parent.height; color: look.pal.primary }
    Rectangle { x: Ui.sp(50); width: 1.5; height: parent.height; color: Scenes.inks(Theme.night).redRule }
    Rectangle { y: parent.height - height; width: parent.width; height: 1.5; color: Scenes.inks(Theme.night).rule }
}
