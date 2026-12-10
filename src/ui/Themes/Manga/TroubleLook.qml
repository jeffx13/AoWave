import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real picture: Math.min(210, control.space * 0.3)
    frame: SlipFrame { width: look.control.wide ? 656 : 560; left: 24; top: look.picture + 16; right: 24; bottom: 20; slip: true; veil: true; slam: 1.18 }
    function arrive() {
        if (Theme.reduceMotion) return
        panel.strike()
        Sounds.play("smash", 1, 0.6)
    }
    onVisibleChanged: if (visible) arrive()
    Component.onCompleted: if (visible) arrive()

    Rectangle { x: Ui.sp(11) - 4; y: Ui.sp(13) - 4; width: parent.width + 8; height: parent.height + 8; color: "#731b1718" }
    Rectangle { visible: Theme.night; anchors { fill: parent; margins: -7 } color: "#f7f1e6" }
    Rectangle { anchors { fill: parent; margins: -4 } color: "#1b1718" }
    Rectangle { anchors.fill: parent; color: "#fffdf8" }
    MangaShock {
        id: panel
        width: parent.width
        height: Ui.sp(look.picture)
    }
    Picture { y: Ui.sp(look.picture - 20); width: parent.width; height: Ui.sp(24); source: "qrc:/App/resources/themes/manga/torn.svg"; sourceSize.width: 1312 }
}
