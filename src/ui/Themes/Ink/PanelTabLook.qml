import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: control.chosen || control.hovered ? "#ffffff" : "#d8d4c9"
    InkStroke {
        visible: look.control.hovered && !look.control.chosen
        anchors.fill: parent
        rim: Ui.sp(14)
        ink: "#24ffffff"
    }
    Tinted {
        visible: look.control.chosen
        // a twelfth of its picture is empty on each side
        anchors { fill: parent; margins: Ui.sp(1); leftMargin: -parent.width * 0.09; rightMargin: -parent.width * 0.09 }
        rotation: 3
        source: "qrc:/App/resources/themes/ink/square-2.webp"
        ink: "#c53a27"
        NumberAnimation on scale { running: look.control.chosen; from: 1.35; to: 1; duration: Theme.dur(150); easing.type: Easing.OutCubic }
    }
}
