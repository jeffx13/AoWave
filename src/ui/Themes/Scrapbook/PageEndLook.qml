import QtQuick
import App

Skin {
    required property Item control
    implicitHeight: Ui.sp(90)
    ScrapFoot { anchors.fill: parent; paper: "details" }
}
