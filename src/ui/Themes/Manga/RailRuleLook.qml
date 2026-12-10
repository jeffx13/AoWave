import QtQuick
import App

Skin {
    id: look
    required property Item control
    Rectangle { y: Math.round(parent.height / 2) - 1; width: parent.width; height: 2; color: look.pal.key }
}
