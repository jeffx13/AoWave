import QtQuick

Skin {
    id: look
    required property Item control
    Rectangle { y: Math.round(parent.height / 2); width: parent.width; height: 1; color: look.pal.line }
}
