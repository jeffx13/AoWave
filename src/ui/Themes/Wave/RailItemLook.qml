import QtQuick

Skin {
    id: look
    required property var control
    readonly property bool current: control.current
    ink: current ? pal.chosenInk : control.hovered ? pal.link : pal.text
    Rectangle { visible: look.current; anchors.fill: parent; color: look.pal.chosen }
}
