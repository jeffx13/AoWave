import QtQuick
import App

// only for the legend of the boxes' marks; the boxes draw their own (EpisodeBox)
Skin {
    id: look
    required property var control
    readonly property string sign: control.sign
    readonly property bool boxed: !!(control as EpisodeTile)
    Item {
        visible: !look.boxed
        anchors.centerIn: parent
        width: Ui.sp(22)
        height: width
        Tinted { visible: look.sign === "here"; anchors.fill: parent; source: "qrc:/App/resources/themes/ink/full-box.webp"; ink: look.pal.chosen }
        Tinted { visible: look.sign === "picked"; anchors.fill: parent; source: "qrc:/App/resources/themes/ink/ring.webp"; ink: look.pal.primary }
        Tinted { visible: look.sign === "failed"; anchors { fill: parent; margins: Ui.sp(2) } source: "qrc:/App/resources/themes/ink/cross.svg"; ink: look.pal.primary }
        Rectangle { visible: look.sign === "running"; anchors { fill: parent; topMargin: Ui.sp(3); bottomMargin: Ui.sp(3) } color: "transparent"; border { width: 1.5; color: look.pal.chosen } }
        Rectangle { visible: look.sign === "running"; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Ui.sp(3) } height: Ui.sp(10); color: look.pal.chosen }
        AppIcon { visible: look.sign === "waiting" || look.sign === "paused"; anchors.centerIn: parent; name: look.sign === "paused" ? "pause" : "clock"; size: Ui.sp(18); color: look.pal.text }
    }
}
