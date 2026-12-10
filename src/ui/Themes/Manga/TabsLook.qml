import QtQuick
import App

Skin {
    id: look
    required property TabStrip control
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Ui.sp(4); color: look.pal.key }
}
