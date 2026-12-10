import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property int place: Scenes.placeOf("day", control.number) % 4
    ScrapTape {
        y: Ui.sp(14)
        width: Math.max(Ui.sp(230), words.implicitWidth + Ui.sp(60))
        height: Ui.sp(30)
        rotation: -0.5
        pattern: ["pink", "blue", "yellow", "mint"][look.place]
        pale: 0.55
        shade: Theme.night ? 0.52 : 1
        Text {
            id: words
            x: Ui.sp(22)
            anchors.verticalCenter: parent.verticalCenter
            text: look.control.text
            color: look.pal.text
            font.pixelSize: Ui.tp(Theme.nameSize)
            Accessible.role: Accessible.Heading
        }
    }
}
