import QtQuick
import QtQuick.Controls

ToolTip {
    id: tip
    delay: 450
    padding: 7
    // wraps a long text; a popup's contentWidth would feed back into itself
    implicitWidth: Math.min(implicitContentWidth, Ui.sp(420)) + leftPadding + rightPadding

    contentItem: Text {
        text: tip.text
        color: Theme.textPrimary
        wrapMode: Text.Wrap
        font.family: Ui.fontFamily
        font.pixelSize: Ui.sp(Theme.metadataSize)
    }

    background: Rectangle {
        radius: 7
        color: Theme.surfaceAlt
        border.color: Theme.border
        border.width: 1
    }
}
