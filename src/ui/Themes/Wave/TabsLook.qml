import QtQuick
import App

Skin {
    id: look
    required property TabStrip control
    inset: Ui.sp(14)
    foot: -1.5
    Rectangle { width: parent.width; height: 2.5; color: look.pal.key }
}
