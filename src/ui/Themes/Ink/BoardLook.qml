import QtQuick
import App

Skin {
    id: look
    required property Item control
    inset: Ui.sp(18)
    foot: Ui.sp(12)
    InkPaper { anchors.fill: parent }
    InkStroke {
        anchors { fill: parent; leftMargin: -Ui.sp(11); rightMargin: -Ui.sp(11); topMargin: -Ui.sp(9); bottomMargin: -Ui.sp(9) }
        name: "box-1"
        rim: Ui.sp(30)
        ink: look.pal.text
        opacity: 0.9
    }
}
