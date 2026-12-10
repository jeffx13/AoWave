import QtQuick
import App

Skin {
    id: look
    required property var control
    Rectangle { anchors.fill: parent; color: "#40ffe200" }
    Rectangle {
        x: look.control.ending ? 0 : parent.width - width
        y: parent.height + Ui.sp(4) - height
        width: Ui.sp(3)
        height: Ui.sp(28)
        color: "#ffe200"
        MangaCut {
            id: flag
            x: parent.width - 0.5
            width: word.implicitWidth + Ui.sp(18)
            height: Ui.sp(15)
            fill: "#ffe200"
            transform: Scale { xScale: -1; origin.x: flag.width / 2 }
            e: Qt.point(Ui.sp(7), height / 2)
        }
        Text { id: word; x: parent.width + Ui.sp(5); y: (Ui.sp(15) - height) / 2; text: look.control.ending ? "ED" : "OP"; color: "#1b1718"; font.pixelSize: Ui.tp(15) }
    }
}
