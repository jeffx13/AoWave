import QtQuick
import App

Skin {
    id: look
    required property var control
    ScrapTape { anchors.fill: parent; pattern: ["blue", "asters", "mint", "plum", "yellow", "pink"][look.control.index % 6]; grain: Ui.sp(26); torn: false; body: 1 }
}
