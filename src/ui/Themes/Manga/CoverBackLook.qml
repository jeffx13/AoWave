import QtQuick
import App

Skin {
    id: look
    required property ShowItem control
    Component.onCompleted: if (Theme.alive && !Theme.reduceMotion && Ui.scrolled === 0) { sink = Ui.sp(22); Qt.callLater(rise_) }
    function rise_() {
        const at = control.mapToItem(null, 0, 0)
        wait.duration = Math.max(0, Theme.dur(40 + Math.floor(at.y / Math.max(1, control.height)) * 40 + Math.floor(at.x / Math.max(1, control.width)) * 10))
        rising.start()
    }
    SequentialAnimation {
        id: rising
        PauseAnimation { id: wait }
        NumberAnimation { target: look; property: "sink"; to: 0; duration: Theme.dur(170); easing.type: Easing.OutCubic }
    }
    Rectangle { visible: !look.control.selected; x: 2; y: 2; width: parent.width + Ui.sp(6) - 2; height: parent.height + Ui.sp(6) - 2; color: Theme.night ? "#6d6462" : "#1b1718" }
    Rectangle { anchors { fill: parent; margins: -2 } color: "#1b1718" }
    Rectangle { anchors.fill: parent; color: Theme.night ? "#ebe3d5" : "#fffdf8" }
    Rectangle { visible: look.control.named; y: look.control.framed; width: parent.width; height: 2; color: "#1b1718" }
}
