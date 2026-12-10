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

    // a popup stays up when its control hides (the control bar hiding under a still pointer)
    Connections {
        target: tip.parent
        function onVisibleChanged() { if (!tip.parent.visible) tip.close() }
    }

    background: Rectangle {
        radius: 7
        color: Theme.surfaceAlt
        border.color: Theme.border
        border.width: 1
    }
}
