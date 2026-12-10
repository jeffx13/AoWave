import QtQuick
import App

Skin {
    id: look
    required property AppCheckBox control
    InkStroke {
        visible: !look.control.marked
        anchors { fill: parent; margins: -Ui.sp(1) }
        name: "frame-1"
        rim: Ui.sp(7)
        ink: look.pal.text
        opacity: look.control.hovered ? 1 : 0.8
    }
    Tinted {
        visible: look.control.marked
        anchors { fill: parent; margins: -Ui.sp(2) }
        rotation: -4
        source: "qrc:/App/resources/themes/ink/square-1.webp"
        ink: look.pal.primary
    }
    Tinted {
        visible: look.control.marked && look.control.checkState !== Qt.PartiallyChecked
        anchors { fill: parent; margins: Ui.sp(2) }
        source: "qrc:/App/resources/themes/ink/tick.svg"
        ink: "#ffffff"
    }
    Rectangle {
        visible: look.control.checkState === Qt.PartiallyChecked
        anchors.centerIn: parent
        width: parent.width * 0.55
        height: Ui.sp(3)
        color: "#ffffff"
    }
}
