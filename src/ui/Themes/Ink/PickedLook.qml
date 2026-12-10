import QtQuick
import QtQuick.Effects
import App

Skin {
    id: look
    required property SelectionBar control
    RectangularShadow { anchors.fill: parent; offset.y: Ui.sp(5); blur: Ui.sp(12); color: "#77000000" }
    InkPaper { anchors { fill: parent; leftMargin: -Ui.sp(11); rightMargin: -Ui.sp(11); topMargin: -Ui.sp(3); bottomMargin: -Ui.sp(3) } }
    InkStroke {
        anchors { fill: parent; leftMargin: -Ui.sp(14); rightMargin: -Ui.sp(14); topMargin: -Ui.sp(6); bottomMargin: -Ui.sp(6) }
        name: "frame-3"
        rim: Ui.sp(16)
        ink: look.pal.text
    }
}
