import QtQuick
import App

Skin {
    id: look
    required property PageTop control
    Item {
        visible: opacity > 0
        opacity: Math.max(0, Math.min(1, (look.control.gone - Ui.sp(6)) / Ui.sp(24)))
        x: -Ui.sp(Theme.look.lead)
        y: look.control.gone
        width: parent.width - x
        height: Ui.barHeight
        clip: true
        InkPaper { anchors.fill: parent }
    }
}
