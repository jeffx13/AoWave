import QtQuick
import App

Skin {
    id: look
    required property Item control
    MangaBox { anchors.fill: parent; key: look.pal.key; fill: look.pal.card }
}
