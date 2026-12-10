pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Item control
    Repeater {
        model: 3
        Rectangle {
            required property int index
            x: look.width - Ui.sp(14) + Ui.sp(4) - (index + 1) * Ui.sp(24) + Ui.sp(5) + (Ui.sp(19) - width) / 2
            y: (look.height - height) / 2
            width: Ui.sp(19)
            height: width
            radius: width / 2
            color: "#1b1718"
        }
    }
}
