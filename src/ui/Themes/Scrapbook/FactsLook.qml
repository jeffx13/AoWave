import QtQuick
import App

Skin {
    required property Item control
    inset: Ui.sp(30)
    foot: Ui.sp(14)
    brim: Ui.sp(18)
    ScrapPaper {
        anchors.fill: parent
        rotation: 0.4
        margin: Ui.sp(15)
        ScrapTape { x: parent.width - Ui.sp(122); y: -Ui.sp(12); width: Ui.sp(96); height: Ui.sp(23); rotation: 4; pattern: "pink" }
    }
}
