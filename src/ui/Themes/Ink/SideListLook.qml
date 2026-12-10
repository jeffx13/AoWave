import QtQuick
import App

Skin {
    id: look
    required property Item control
    readonly property color ground: "#f40e0f12"
    inset: Ui.sp(28)
    Rectangle { anchors { fill: parent; leftMargin: Ui.sp(25) } color: look.ground }
    Item {
        x: -Ui.sp(14)
        width: Ui.sp(39)
        height: parent.height
        clip: true
        Tinted {
            width: Ui.sp(78)
            height: parent.height
            source: "qrc:/App/resources/themes/ink/side.webp"
            ink: look.ground
            transform: Scale { origin.x: Ui.sp(39); xScale: -1 }
        }
    }
}
