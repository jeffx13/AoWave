import QtQuick
import App

Skin {
    id: look
    required property var control
    MangaBox { anchors.fill: parent; key: look.pal.key; fill: look.pal.card }
    Rectangle { x: 2; anchors.bottom: parent.bottom; width: (parent.width - 4) * look.control.played; height: Ui.sp(4); color: "#00a0e9" }
}
