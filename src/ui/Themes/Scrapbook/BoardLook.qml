import QtQuick
import App

Skin {
    required property var control
    inset: Ui.sp(26)
    foot: Ui.sp(14)
    rotation: 0.8
    ScrapPaper {
        anchors.fill: parent
        margin: Ui.sp(14)
        ScrapTape { x: Math.min(Ui.sp(92), parent.width * 0.4); y: -Ui.sp(13); width: Ui.sp(104); height: Ui.sp(24); rotation: -3; pattern: "blue" }
    }
}
