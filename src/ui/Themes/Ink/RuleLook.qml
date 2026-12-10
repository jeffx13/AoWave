import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Item control
    readonly property var kind: [["stroke-7", 112], ["stroke-6", 86], ["stroke-4", 132]][Scenes.pick(String((control.parent as Heading)?.text), 3)]
    Tinted {
        x: -look.control.x - Ui.sp(6)
        y: (look.control.parent?.height ?? Ui.sp(28)) - look.control.y - Ui.sp(3)
        width: Ui.sp(look.kind[1])
        height: Ui.sp(8)
        source: "qrc:/App/resources/themes/ink/" + (look.kind[0] + ".webp")
        ink: look.pal.text
    }
}
