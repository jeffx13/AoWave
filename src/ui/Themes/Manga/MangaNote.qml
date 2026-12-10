import QtQuick
import App

// a few words on white paper with a line round it
Rectangle {
    property alias text: words.text
    property int size: 15
    implicitWidth: words.implicitWidth + 2 * Ui.sp(8) + 4
    implicitHeight: Math.round(Ui.sp(size) * 1.42) + 4
    color: "#fffdf8"
    border { width: 2; color: "#1b1718" }
    Text {
        id: words
        anchors.centerIn: parent
        color: "#1b1718"
        font.pixelSize: Ui.tp(parent.size)
    }
}
