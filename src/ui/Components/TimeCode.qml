pragma ComponentBehavior: Bound
import QtQuick

Row {
    id: root

    property string text: ""
    property color color: Theme.textPrimary
    property real pixelSize: Ui.tp(Theme.bodySize)

    FontMetrics {
        id: metrics
        font.family: Ui.fontFamily
        font.pixelSize: root.pixelSize
    }
    readonly property real digitWidth: { void metrics.font; return Math.max(...Array.from("0123456789", d => metrics.advanceWidth(d))) }

    Repeater {
        model: root.text.length
        Text {
            required property int index
            readonly property string character: root.text.charAt(index)
            width: character >= "0" && character <= "9" ? root.digitWidth : implicitWidth
            horizontalAlignment: Text.AlignHCenter
            text: character
            color: root.color
            font.family: Ui.fontFamily
            font.pixelSize: root.pixelSize
        }
    }
}
