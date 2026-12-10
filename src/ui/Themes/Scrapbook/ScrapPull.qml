import QtQuick
import App

Item {
    id: pull
    property string pattern: "yellow"
    // which way its free end lies: -1 to the left, 1 to the right
    required property int side
    required property ScrapHinge hinge
    readonly property bool up: hinge.loose === side
    property real lifted: up ? 1 : 0
    Behavior on lifted { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

    Rectangle {
        visible: pull.lifted > 0
        anchors { fill: parent; topMargin: pull.lifted * Ui.sp(7); bottomMargin: -pull.lifted * Ui.sp(7) }
        opacity: 0.2 * pull.lifted
        color: "#000000"
        transform: Scale { origin.x: pull.side < 0 ? pull.width : 0; xScale: 1 - 0.3 * pull.lifted }
    }
    ScrapTape {
        anchors.fill: parent
        pattern: pull.pattern
        shade: 1 + 0.06 * pull.lifted
        transform: [
            Rotation { origin.x: pull.side < 0 ? pull.width : 0; origin.y: pull.height / 2; axis { x: 0; y: 1; z: 0 } angle: -pull.side * 58 * pull.lifted },
            Rotation { origin.x: pull.side < 0 ? pull.width : 0; origin.y: pull.height / 2; angle: -pull.side * 9 * pull.lifted }
        ]
    }
    MouseArea {
        anchors { fill: parent; margins: -Ui.sp(5) }
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        property point from
        onPressed: mouse => from = Qt.point(mouse.x, mouse.y)
        onPositionChanged: mouse => {
            if (pressed && Math.hypot(mouse.x - from.x, mouse.y - from.y) > Ui.sp(6)) pull.hinge.pull(pull.side)
        }
        // a pull has let it go already, and the release after it is no click
        onClicked: mouse => {
            if (Math.hypot(mouse.x - from.x, mouse.y - from.y) > Ui.sp(6)) return
            if (pull.hinge.loose === 0) pull.hinge.pull(pull.side)
            else pull.hinge.press()
        }
    }
}
