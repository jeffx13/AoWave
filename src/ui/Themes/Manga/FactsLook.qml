import QtQuick
import App

Skin {
    id: look
    required property Item control
    inset: Ui.sp(20)
    brim: Ui.sp(28)
    foot: Ui.sp(52)
    tail: Ui.sp(11)
    Item {
        anchors { fill: parent; rightMargin: Ui.sp(8) }
        Rectangle { x: Ui.sp(7); y: Ui.sp(8); width: parent.width; height: parent.height; color: look.pal.key }
        Rectangle { anchors.fill: parent; color: look.pal.card; border { width: 3; color: look.pal.key } }
        Rectangle {
            width: parent.width
            height: Ui.sp(46)
            color: look.pal.key
            Text { x: Ui.sp(18); anchors.verticalCenter: parent.verticalCenter; text: qsTr("Profile"); color: look.pal.paper; font.pixelSize: Ui.tp(21) }
        }
    }
}
