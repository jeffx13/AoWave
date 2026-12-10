import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: label.implicitWidth
    implicitHeight: label.implicitHeight
    MangaLabel { id: label; anchors.fill: parent; text: look.control.shown }
}
