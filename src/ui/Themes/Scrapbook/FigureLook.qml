import QtQuick
import App

Skin {
    required property Item control
    ink: Theme.night ? "#f1e5cf" : "#352c24"
    inset: Ui.sp(14)
    foot: Ui.sp(14)
    // two shadows, since the label's corners are cut in
    ScrapShade { anchors { fill: parent; leftMargin: Ui.sp(9); rightMargin: Ui.sp(9) } fall: [1, 2, 3, 6] }
    ScrapShade { anchors { fill: parent; topMargin: Ui.sp(9); bottomMargin: Ui.sp(9) } fall: [1, 2, 3, 6] }
    ScrapPic {
        anchors.fill: parent
        name: "label"
        dim: "label"
        rim: Qt.vector4d(22, 22, 22, 22)
        cut: Qt.vector4d(0.1833, 0.275, 0.1833, 0.275)
    }
}
