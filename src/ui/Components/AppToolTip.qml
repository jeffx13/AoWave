import QtQuick
import QtQuick.Controls

ToolTip {
    id: tip
    delay: 450
    padding: Ui.sp(7)
    // wraps a long text; a popup's contentWidth would feed back into itself
    implicitWidth: Math.min(implicitContentWidth, Ui.sp(420)) + leftPadding + rightPadding

    contentItem: Text {
        text: tip.text
        color: Theme.pal.deepInk
        wrapMode: Text.Wrap
        font.family: Ui.fontFamily
        font.pixelSize: Ui.tp(Theme.metadataSize)
    }

    // a popup stays up when its control hides (the control bar hiding under a still pointer)
    Connections {
        target: tip.parent
        function onVisibleChanged() { if (!tip.parent.visible) tip.close() }
    }
    // it would lie on the menu, until the pointer comes back
    Connections {
        target: Ui
        function onPopupsChanged() { tip.close() }
    }

    background: Rectangle {
        radius: 3
        color: Theme.pal.deep
        border { width: 1; color: Theme.over.line }
    }
}
