import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool current: control.current
    readonly property bool hot: control.hovered
    ink: current ? pal.chosenInk : pal.text
    InkStroke {
        visible: run > 0
        anchors { fill: parent; leftMargin: -Ui.sp(4); rightMargin: -Ui.sp(4) }
        rim: Ui.sp(20)
        ink: look.current ? look.pal.chosen : Qt.alpha(look.pal.text, 0.2)
        run: look.current || look.hot ? 1 : 0
        Behavior on run { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    }
}
