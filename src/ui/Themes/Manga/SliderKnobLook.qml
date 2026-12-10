import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool hot: control["active"] ?? false
    readonly property real lean: Ui.sp(3)
    MangaCut {
        anchors.centerIn: parent
        width: Ui.sp(16) + 2 * look.lean
        height: Ui.sp(30)
        a: Qt.point(2 * look.lean, 0)
        c: Qt.point(width - 2 * look.lean, height)
        rim: 2
        edge: look.hot ? "#1b1718" : look.pal.card
        fill: look.hot ? look.pal.chosen : look.pal.key
    }
}
