import QtQuick
import App

Skin {
    id: look
    required property Item control
    Rectangle { anchors.fill: parent; color: look.pal.paper }
    ScrapPage { anchors.fill: parent }
}
