import QtQuick
import App

Skin {
    id: look
    required property ShowNote control
    frame: SlipFrame { left: 18; right: 46; top: 14; bottom: 14 }
    Rectangle { anchors.fill: parent; color: look.pal.raised }
    InkStroke { anchors { fill: parent; margins: -Ui.sp(5) } name: "box-2"; rim: Ui.sp(16); ink: look.pal.text; opacity: 0.85 }
    Item {
        anchors { right: parent.right; bottom: parent.bottom; margins: Ui.sp(9) }
        width: Ui.sp(26)
        height: width
        Tinted { anchors.fill: parent; rotation: -4; source: "qrc:/App/resources/themes/ink/square-2.webp"; ink: look.pal.primary }
        Text { anchors.centerIn: parent; text: "记"; color: "#fbf3e4"; font { family: "KaiTi"; pixelSize: Ui.tp(17) } } // uilint: ok a seal
    }
}
