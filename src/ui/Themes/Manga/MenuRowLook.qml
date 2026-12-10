import QtQuick
import App

Skin {
    id: look
    required property MenuRow control
    ink: control.hot ? (control.danger ? "#ffffff" : "#1b1718") : pal.text
    Rectangle { visible: look.control.hot; anchors.fill: parent; color: look.control.danger ? look.pal.primary : look.pal.chosen }
}
