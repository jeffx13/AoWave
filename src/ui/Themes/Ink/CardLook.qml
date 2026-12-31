import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Card control
    readonly property bool lone: control.kind === "search"
    Rectangle { visible: look.lone || look.control.kind === "log"; anchors.fill: parent; color: look.pal.raised }
    InkStroke { visible: look.control.kind === "log"; anchors { fill: parent; margins: -Ui.sp(4) } name: "frame-3"; rim: Ui.sp(20); ink: look.pal.text; opacity: 0.7 }
    InkStroke {
        visible: look.control.kind === "" || look.lone
        readonly property bool wide: look.control.rule > 0
        anchors { fill: parent; leftMargin: -Ui.sp(wide ? 11 : 6); rightMargin: -Ui.sp(wide ? 11 : 6); topMargin: -Ui.sp(wide ? 9 : 6); bottomMargin: -Ui.sp(wide ? 9 : 6) }
        name: "box-" + (1 + Scenes.pick(String(Math.round(look.control.x / 9)), 2))
        rim: Ui.sp(30)
        ink: look.pal.text
        opacity: look.control.off ? 0.32 : 0.9
    }
}
