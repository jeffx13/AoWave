import QtQuick
import App

// the user's note on a show, in ink on a ruled leaf
Item {
    property alias text: note.text
    property alias lines: note.maximumLineCount
    visible: text !== ""
    height: note.implicitHeight + Ui.sp(28)
    ScrapLeaf { pitch: note.pitch }
    Text {
        id: note
        readonly property real pitch: Math.ceil(metrics.lineSpacing)
        x: Ui.sp(36)
        y: Ui.sp(14)
        width: parent.width - Ui.sp(52)
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        elide: Text.ElideRight
        color: "#1d3461"
        lineHeight: pitch
        lineHeightMode: Text.FixedHeight
        font.pixelSize: Ui.tp(Theme.bodySize)
        FontMetrics { id: metrics; font: note.font }
    }
}
