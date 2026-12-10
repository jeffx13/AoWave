import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    ScrapTape {
        x: look.control.ending ? parent.width - width : 0
        y: -Ui.sp(24)
        width: Math.max(parent.width, Ui.sp(34))
        height: Ui.sp(18)
        dark: false
        pattern: look.control.ending ? "pink" : "yellow"
        pale: 0.72
        Text {
            anchors.centerIn: parent
            text: look.control.ending ? "ED" : "OP" // uilint: ok the same in every language
            color: Scenes.tabInk
            font.pixelSize: Ui.tp(Theme.captionSize)
        }
    }
}
