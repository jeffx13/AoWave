import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool on: control.isSelected && control.page >= 0
    readonly property real tip: Ui.sp(14)
    ink: on ? "#1b1718" : control.hovered ? "#ffe200" : "#fffdf8"
    MangaCut {
        visible: look.on
        x: -(Ui.sp(62) - parent.width) / 2
        y: (parent.height - height) / 2
        // it stops short of the name once the bar is open
        width: Ui.sp(look.control.width > Ui.sp(90) ? 62 : 62 + 13)
        height: Ui.sp(48)
        fill: Theme.night ? "#f7f1e6" : "#1b1718"
        b: Qt.point(width - look.tip, 0)
        c: Qt.point(width, height / 2)
        d: Qt.point(width - look.tip, height)
        e: Qt.point(0, height)
        MangaCut {
            y: Ui.sp(3)
            width: parent.width - Ui.sp(4)
            height: parent.height - Ui.sp(6)
            fill: "#ffe200"
            b: Qt.point(width - look.tip, 0)
            c: Qt.point(width, height / 2)
            d: Qt.point(width - look.tip, height)
            e: Qt.point(0, height)
        }
    }
}
