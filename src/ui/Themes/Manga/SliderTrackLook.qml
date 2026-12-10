import QtQuick
import App

Skin {
    id: look
    required property AppSlider control
    Rectangle {
        y: Math.round((parent.height - height) / 2)
        width: parent.width
        height: Ui.sp(8) + 4
        color: look.pal.key
        Rectangle { anchors { fill: parent; margins: 2 } color: look.pal.card }
        Rectangle { x: 2; y: 2; width: Math.max(0, (parent.width - 4) * look.control.visualPosition); height: parent.height - 4; color: look.pal.accent }
    }
}
