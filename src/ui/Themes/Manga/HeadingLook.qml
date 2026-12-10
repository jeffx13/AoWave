import QtQuick
import App

Skin {
    required property Item control
    ink: Theme.night ? "#1b1718" : "#ffffff"
    MangaCut {
        anchors.fill: parent
        fill: Theme.night ? "#f7f1e6" : "#1b1718"
        c: Qt.point(width - Ui.sp(9), height)
    }
}
