import QtQuick
import App

Skin {
    id: look
    required property AppSlider control
    Tinted {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Ui.sp(6)
        source: "qrc:/App/resources/themes/ink/dry-1.webp"
        ink: look.pal.text
        opacity: 0.45
    }
    InkStroke {
        x: -Ui.sp(2)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Ui.sp(6), parent.width * look.control.visualPosition + Ui.sp(4))
        height: Ui.sp(12)
        name: "stroke-4"
        rim: Ui.sp(7)
        tip: Ui.sp(34)
        ink: look.pal.text
    }
}
