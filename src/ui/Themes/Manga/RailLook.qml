import QtQuick
import App

Skin {
    id: look
    required property Item control
    Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 3; color: look.pal.key }
}
