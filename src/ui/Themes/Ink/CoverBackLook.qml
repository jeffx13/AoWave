import QtQuick
import App

Skin {
    id: look
    required property ShowItem control
    InkStroke {
        readonly property real edge: Ui.sp(look.control.width < Ui.sp(90) ? 2 : 4)
        visible: !look.control.waiting
        x: -edge
        y: -edge
        width: parent.width + 2 * edge
        height: look.control.framed + 2 * edge
        name: "cover"
        rim: Math.min(Ui.sp(26), width / 3)
        ink: look.control.selected ? look.pal.primary : look.pal.text
    }
}
