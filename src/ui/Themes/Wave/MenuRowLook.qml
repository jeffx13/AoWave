import QtQuick
import App

Skin {
    id: look
    required property MenuRow control
    ink: control.hot ? "#fff4dc" : control.danger ? pal.bad : control.on ? pal.link : pal.text
    Rectangle {
        anchors.fill: parent
        color: look.control.danger ? look.pal.primary : look.pal.chosen
        visible: look.control.hot
    }
}
