import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    readonly property bool now: control.now
    ink: now ? "#ffffff" : control.seen ? pal.card : control.early ? "#3f9fd6" : pal.text
    // on the yellow strip, by night as well
    wordInk: now ? "#1b1718" : null
    inset: Ui.sp(5)
    TextMetrics { id: number; font.pixelSize: Ui.tp(17); text: look.control.tag }
    Rectangle { visible: look.now || look.control.hovered; anchors { fill: parent; topMargin: look.now ? Ui.sp(3) : 0; bottomMargin: look.now ? Ui.sp(4) : 0 } color: look.now ? "#ffe200" : look.pal.chosen; opacity: look.now ? 1 : 0.5 }
    Rectangle { y: parent.height - height; width: parent.width; height: 1.5; color: look.pal.line }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Ui.sp(28), number.advanceWidth) + 2 * look.inset
        height: Ui.sp(25)
        color: look.now ? "#e60012" : look.control.seen ? look.pal.key : look.pal.card
        border { width: 2; color: look.now ? "#e60012" : look.control.early ? "#3f9fd6" : look.pal.key }
    }
}
