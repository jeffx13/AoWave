import QtQuick
import App

Skin {
    id: look
    required property Item control
    Tinted {
        parent: look.control
        z: -1
        visible: !look.overlay
        anchors { right: parent?.right; rightMargin: -Ui.sp(6) }
        y: -Ui.sp(6)
        width: Ui.sp(232)
        height: Ui.sp(56)
        source: "qrc:/App/resources/themes/ink/ground.webp"
        ink: look.pal.paper
        transform: Scale { origin.x: Ui.sp(116); xScale: -1 }
    }
}
