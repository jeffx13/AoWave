import QtQuick
import App

Skin {
    id: look
    required property ListRow control
    ink: control.current || control.selected ? "#1b1718" : pal.text
    Rectangle {
        readonly property bool lit: look.control.current || look.control.selected
        // clear of the box round the rows
        anchors { fill: parent; topMargin: lit ? 0 : 3; bottomMargin: lit ? 0 : 3 }
        color: lit ? "#ffe200" : look.pal.chosen
        opacity: look.control.current || look.control.selected ? 1 : look.control.hovered ? 0.45 : 0
    }
    Rectangle { visible: look.control.lined && !look.control.current && !look.control.last; y: parent.height - 1.5; width: parent.width; height: 1.5; color: look.pal.line }
}
