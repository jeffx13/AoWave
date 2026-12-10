import QtQuick
import App

Skin {
    id: look
    required property Item control
    readonly property Flickable list: control.parent?.parent?.parent as Flickable
    InkStill { x: Ui.sp(4); y: Ui.sp(30); width: Ui.sp(14); height: Math.max(0, parent.height - Ui.sp(34)); name: "thread"; side: 1; ink: look.pal.text; opacity: 0.9; Component.onCompleted: come() }
    Tinted {
        readonly property real foot: (look.list?.height ?? 0) - (look.control.parent?.y ?? 0)
        x: (look.list?.width ?? 0) - width
        y: Math.max(parent.height + Ui.sp(20), Math.min(parent.height + Ui.sp(365), foot)) - height
        width: Ui.sp(1100)
        height: Ui.sp(455)
        source: "qrc:/App/resources/themes/ink/dragons-mist.webp"
        ink: look.pal.text
        opacity: 0.16
    }
}
