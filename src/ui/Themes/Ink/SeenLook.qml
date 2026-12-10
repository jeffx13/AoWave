import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property var set: Scenes.stamped((control.stamp ?? 1) * 2)
    Tinted {
        anchors.centerIn: parent
        width: Math.min(parent.width, Ui.sp(20))
        height: width
        scale: look.set[0]
        opacity: look.set[1]
        source: "qrc:/App/resources/themes/ink/tick.svg"
        ink: look.control.quiet === true ? look.pal.text : look.pal.primary
    }
}
