import QtQuick

Skin {
    required property Item control
    Swell { width: parent.width; height: Ui.sp(8); y: (parent.height - height) / 2; kind: 5; period: Ui.sp(28); fill: 0; foam: "#5f8ea6" }
}
