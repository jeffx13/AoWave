import QtQuick
import App

Skin {
    id: look
    required property FieldBackground control
    Tinted {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Ui.sp(7)
        source: "qrc:/App/resources/themes/ink/dry-1.webp"
        ink: look.pal.text
        opacity: 0.7
    }
    InkStroke {
        visible: run > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: -Ui.sp(2); rightMargin: -Ui.sp(2); bottomMargin: -Ui.sp(3) }
        height: Ui.sp(11)
        name: "stroke-2"
        ink: look.pal.text
        run: look.control.focused ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
    }
}
