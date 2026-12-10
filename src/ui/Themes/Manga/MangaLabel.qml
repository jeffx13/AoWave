import QtQuick
import App

Rectangle {
    id: label
    property alias text: words.text
    property alias format: words.textFormat
    property color ink: "#ffffff"
    property int size: 15
    property int pad: 8
    property real most: Infinity
    readonly property alias clipped: words.truncated
    implicitWidth: Math.min(most, words.implicitWidth + 2 * Ui.sp(pad))
    implicitHeight: Math.round(Ui.sp(size) * 1.42)
    antialiasing: rotation !== 0
    color: "#1b1718"
    Text {
        id: words
        anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: Ui.sp(label.pad); rightMargin: Ui.sp(label.pad) }
        color: label.ink
        font.pixelSize: Ui.tp(label.size)
        elide: Text.ElideRight
    }
}
