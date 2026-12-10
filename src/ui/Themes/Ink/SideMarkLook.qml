import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool chosen: control.isSelected && control.page >= 0
    ink: chosen || control.hovered ? "#ffffff" : "#d9d3c6"
    Tinted {
        visible: look.chosen
        anchors { fill: parent; leftMargin: Ui.sp(5); rightMargin: Ui.sp(5); topMargin: Ui.sp(3); bottomMargin: Ui.sp(3) }
        rotation: -2
        source: "qrc:/App/resources/themes/ink/square-1.webp"
        ink: "#c53a27"
    }
}
