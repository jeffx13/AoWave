import QtQuick
import App

Skin {
    id: look
    required property ChipBack control
    Rectangle { anchors.fill: parent; radius: Ui.sp(5); color: "transparent"; border { width: 1; color: look.pal.text } }
}
