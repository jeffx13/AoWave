pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Item control
    Repeater {
        model: [[0, 2, 0.94], [4, 1.5, 0.66], [8, 1, 0.42]]
        Rectangle {
            required property var modelData
            y: Ui.sp(modelData[0])
            width: look.width * modelData[2]
            height: modelData[1]
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: look.pal.key }
                GradientStop { position: 1; color: Qt.alpha(look.pal.key, 0) }
            }
        }
    }
}
