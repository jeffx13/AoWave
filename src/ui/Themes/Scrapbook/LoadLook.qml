pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool head: control.head
    readonly property bool last: control.last && (!head || !control.open)
    readonly property int sheet: Scenes.placeOf("folder", control.folder) % Scenes.tapes.length
    readonly property real ragged: last ? Ui.sp(11) : 0
    ScrapCard {
        first: look.head ? 1 : 0
        last: look.last ? 1 : 0
        at: look.control.y
        size: Qt.size(look.width, look.height + look.ragged)
        corner: look.head ? Qt.size(Ui.sp(18), Ui.sp(29)) : Qt.size(0, 0)
        fall: Qt.vector4d(1, 2, 4, 10)
        source.asynchronous: true
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: -pad; rightMargin: -pad; topMargin: look.head ? -pad : 0 }
        height: look.height + look.ragged + (first + last) * pad
    }
    ScrapTape {
        visible: look.head
        x: -Ui.sp(24)
        y: -Ui.sp(5)
        width: Ui.sp(64)
        height: Ui.sp(19)
        rotation: -40
        pattern: Scenes.tapes[look.sheet]
        z: 1
    }
    Rectangle {
        visible: look.head
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(116); rightMargin: Ui.sp(42) }
        height: 1.5
        color: Theme.night ? "#38f1e5cf" : "#404a3420"
    }
    Tinted {
        visible: !look.head && !look.control.isTask
        x: Ui.sp(116)
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(23)
        height: Ui.sp(20)
        source: "qrc:/App/resources/themes/scrapbook/tick.webp"
        ink: Scenes.inks(Theme.night).green
    }
    Rectangle { visible: !look.head && look.control.hovered; anchors { fill: parent; leftMargin: Ui.sp(106); rightMargin: Ui.sp(8) } color: Theme.night ? "#14ffffff" : "#33ffffff" }
}
