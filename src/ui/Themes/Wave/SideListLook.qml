import QtQuick

Skin {
    id: look
    required property Item control
    inset: Ui.sp(14)
    Rectangle { anchors.fill: parent; color: look.pal.paper }
    Rectangle { width: 1.5; height: parent.height; color: look.pal.key }
}
