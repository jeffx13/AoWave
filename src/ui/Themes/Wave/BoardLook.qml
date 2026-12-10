import QtQuick
import App

Skin {
    id: look
    required property Item control
    inset: Ui.sp(14)
    foot: Ui.sp(11)
    Rectangle { anchors.fill: parent; color: look.pal.card; border { width: 1.5; color: look.pal.key } }
    Rectangle { anchors { fill: parent; margins: 4.5 } color: "transparent"; border { width: 1; color: look.pal.line } }
}
