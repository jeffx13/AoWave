import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property color shade: (Theme.night ? ["#e6e1d5", "#b3afa5", "#878379", "#a84132", "#5e5b54", "#46443f"] : ["#15171c", "#4d5057", "#7c7f84", "#8b2a1d", "#a5a49f", "#c3c0b7"])[control.index % 6]
    InkStroke { visible: !look.control.legend; anchors.fill: parent; rim: Ui.sp(8); tip: Ui.sp(9); ink: look.shade }
    Tinted { visible: look.control.legend; anchors.centerIn: parent; width: Ui.sp(14); height: width; source: "qrc:/App/resources/themes/ink/dot-1.webp"; ink: look.shade }
}
