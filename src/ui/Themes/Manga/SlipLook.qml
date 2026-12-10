import QtQuick
import App

Skin {
    id: look
    required property Item control
    inset: Ui.sp(18)
    MangaBox { anchors.fill: parent; key: look.pal.key; fill: look.pal.card }
}
