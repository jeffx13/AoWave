import QtQuick
import App

Skin {
    id: look
    required property ShowNote control
    readonly property real pitch: Math.ceil(metrics.lineSpacing)
    frame: SlipFrame { left: 36; right: 16; top: 14; bottom: 14 }
    ink: "#1d3461"

    FontMetrics { id: metrics; font: Qt.font({ family: Ui.fontFamily, pixelSize: Ui.tp(Theme.bodySize) }) }
    ScrapLeaf {
        sheet: look
        first: Ui.sp(look.frame.top) + Math.round(metrics.ascent) + 3
        pitch: look.pitch
        margin: Ui.sp(look.frame.left) - Ui.sp(8)
    }
    Rectangle {
        visible: look.control.writing
        anchors { fill: parent; margins: -Ui.sp(3) }
        color: "transparent"
        border { width: 1.5; color: look.pal.accent }
    }
    ScrapTape {
        x: -Ui.sp(20)
        y: Ui.sp(2)
        width: Ui.sp(58)
        height: Ui.sp(18)
        rotation: -42
        pattern: "mint"
    }
    ScrapTape {
        x: parent.width - Ui.sp(34)
        y: -Ui.sp(5)
        width: Ui.sp(52)
        height: Ui.sp(18)
        rotation: 20
        pattern: "mint"
    }
}
