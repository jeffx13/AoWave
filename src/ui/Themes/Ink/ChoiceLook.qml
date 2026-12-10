import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool chosen: control.chosen
    inset: Ui.sp(3)
    ink: control.hovered ? pal.link : pal.text
    CutImage {
        width: parent.width
        height: look.control.tall
        source: Picture { source: look.control.picture; asynchronous: true; mipmap: true }
        way: ({ shape: "../ink/cover", cut: 0.2, rim: 26, top: 0.5 })
    }
    Item {
        visible: look.chosen
        anchors { right: parent.right; rightMargin: -Ui.sp(7) }
        y: -Ui.sp(9)
        width: Ui.sp(36)
        height: width
        Tinted { anchors.fill: parent; rotation: -4; source: "qrc:/App/resources/themes/ink/square-1.webp"; ink: look.pal.primary }
        Tinted { x: Ui.sp(7); y: Ui.sp(7); width: Ui.sp(23); height: width; source: "qrc:/App/resources/themes/ink/tick.svg"; ink: "#ffffff" }
        NumberAnimation on scale { running: look.chosen; from: 1.9; to: 1; duration: Theme.dur(170); easing.type: Easing.OutBack }
    }
}
