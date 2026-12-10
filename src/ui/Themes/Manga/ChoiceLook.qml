import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool chosen: control["chosen"]
    readonly property bool hot: control["hovered"]
    ink: chosen ? "#1b1718" : pal.text
    MangaBox { anchors.fill: parent; key: look.pal.key; snug: look.hot; fill: look.chosen ? "#ffe200" : look.pal.card }
    Item {
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 2 }
        height: look.control["tall"]
        clip: true
        Picture {
            anchors.fill: parent
            source: look.control["picture"]
            fillMode: Image.PreserveAspectCrop
            mipmap: true
            scale: look.hot ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; color: look.pal.key }
    }
}
