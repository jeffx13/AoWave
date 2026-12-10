import QtQuick

Skin {
    id: look
    required property Item control
    foot: Ui.sp(9)
    Rectangle { width: parent.width; height: 2; color: look.pal.key }
}
