import QtQuick
import App

Skin {
    id: look
    required property Item control
    tall: Ui.sp(15)
    Tinted {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        height: Ui.sp(5)
        source: "qrc:/App/resources/themes/ink/dry-4.webp"
        ink: look.pal.text
        opacity: 0.45
    }
}
