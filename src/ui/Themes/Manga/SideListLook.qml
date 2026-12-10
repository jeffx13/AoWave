import QtQuick
import App

Skin {
    id: look
    required property var control
    inset: Ui.sp(14)
    MangaPaper { anchors.fill: parent; dark: true; color: "#1c191b" }
    Rectangle { width: Ui.sp(4); height: parent.height; color: "#f7f1e6" }
    Rectangle { visible: look.control["showCover"] !== ""; x: look.inset - 2; y: Ui.sp(Ui.fullscreen ? 14 : 52) - 2; width: Ui.sp(44) + 4; height: Ui.sp(62) + 4; color: "#f7f1e6" }
}
