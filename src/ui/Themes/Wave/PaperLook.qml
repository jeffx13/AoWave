import QtQuick

Skin {
    id: look
    required property Item control
    Rectangle { anchors.fill: parent; color: look.pal.paper }
    WavePaper { anchors.fill: parent }
}
