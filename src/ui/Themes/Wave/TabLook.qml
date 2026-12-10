import QtQuick
import App

Skin {
    id: look
    required property var control
    ink: control.chosen ? pal.chosenInk : pal.text
    foot: control.chosen ? Ui.sp(control.stacked ? 4 : 8) : 0
    Behavior on foot { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
    Rectangle {
        anchors { fill: parent; topMargin: 1 }
        color: look.control.chosen ? look.pal.chosen : look.pal.card
        border { width: 1.5; color: look.pal.key }
        transform: Matrix4x4 { matrix: Qt.matrix4x4(1, look.lean, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
    }
    // the count is drawn faint, so it gets a small dark or pale ground of its own
    Rectangle {
        readonly property var tally: look.control.tally ?? null
        visible: opacity > 0
        opacity: tally?.shown ?? 0
        x: (tally?.x ?? 0) - Ui.sp(6)
        anchors.verticalCenter: parent.verticalCenter
        width: (tally?.width ?? 0) + Ui.sp(12)
        height: Ui.sp(24)
        radius: height / 2
        color: look.control.chosen ? "#0e1c31" : look.pal.paper
    }
    property real lean: 0
    readonly property bool hovered: control.hovered
    onHoveredChanged: if (hovered) sway.restart()
    SequentialAnimation {
        id: sway
        NumberAnimation { target: look; property: "lean"; to: 0.052; duration: Theme.dur(210); easing.type: Easing.InOutSine }
        NumberAnimation { target: look; property: "lean"; to: -0.035; duration: Theme.dur(245); easing.type: Easing.InOutSine }
        NumberAnimation { target: look; property: "lean"; to: 0; duration: Theme.dur(245); easing.type: Easing.InOutSine }
    }
}
