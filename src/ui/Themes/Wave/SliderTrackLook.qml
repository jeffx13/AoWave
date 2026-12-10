import QtQuick
import App

Skin {
    id: look
    required property AppSlider control
    Rectangle {
        y: (parent.height - height) / 2
        width: parent.width
        height: Ui.sp(6)
        color: look.pal.line
        Rectangle { width: parent.width * look.control.visualPosition; height: parent.height; color: look.pal.accent }
    }
}
