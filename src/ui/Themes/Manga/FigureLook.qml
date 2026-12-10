import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool main: control["main"]
    readonly property bool first: control.x < 1
    readonly property bool last: control.parent ? control.x + control.width > control.parent.width - 2 : true
    readonly property real lean: Ui.sp(22)
    ink: main ? "#1b1718" : pal.text
    inset: Ui.sp(first ? 20 : 36)
    foot: Ui.sp(11)
    SequentialAnimation {
        id: drop
        PauseAnimation { duration: Math.max(0, look.control.x) * 200 / Math.max(1, look.width * 5) }
        NumberAnimation { target: look; property: "sink"; to: 0; duration: Theme.dur(140) }
    }
    Component.onCompleted: if (Theme.alive && !Theme.reduceMotion) { sink = Ui.sp(70); Qt.callLater(drop.start) }
    MangaCut {
        anchors.fill: parent
        rim: 3
        edge: look.pal.key
        fill: look.main ? "#ffe200" : look.pal.card
        a: Qt.point(look.first ? 0 : look.lean, 0)
        c: Qt.point(width - (look.last ? 0 : look.lean), height)
    }
}
