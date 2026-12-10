import QtQuick
import App

Skin {
    id: look
    required property TabStrip control
    foot: Ui.sp(5)
    ScrapStroke {
        visible: !look.control.stacked
        anchors { left: parent.left; right: parent.right; leftMargin: look.control.lead - Ui.sp(4) }
        y: Ui.sp(44)
        height: Ui.sp(8)
        ink: look.pal.text
        opacity: 0.5
    }
}
