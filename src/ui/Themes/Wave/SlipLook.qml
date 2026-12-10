import QtQuick

Skin {
    id: look
    required property Item control
    inset: Ui.sp(18)
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(look.pal.card, 0.93)
        border { width: 1.5; color: look.pal.key }
        Rectangle { anchors { fill: parent; margins: 3.5 } color: "transparent"; border { width: 1; color: look.pal.line } }
    }
}
