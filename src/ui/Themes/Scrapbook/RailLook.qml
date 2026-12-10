import QtQuick
import App

Skin {
    required property Item control
    Rectangle {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: Ui.sp(16)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#00000000" }
            GradientStop { position: 1; color: Theme.night ? "#50000000" : "#26000000" }
        }
    }
}
