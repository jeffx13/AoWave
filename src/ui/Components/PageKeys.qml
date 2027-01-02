import QtQuick
import QtQuick.Controls

QtObject {
    required property Flickable flick
    property real covered: 0

    function scrollTo(y) {
        flick.contentY = Math.max(flick.originY, Math.min(flick.originY + flick.contentHeight - flick.height, y))
    }
    function take(event) {
        if (event.modifiers & ~Qt.KeypadModifier) return
        const page = (flick.height - covered) * 0.9
        const by = { [Qt.Key_Up]: -Ui.sp(64), [Qt.Key_Down]: Ui.sp(64), [Qt.Key_PageUp]: -page, [Qt.Key_PageDown]: page,
                     [Qt.Key_Home]: -flick.contentHeight, [Qt.Key_End]: flick.contentHeight }[event.key]
        if (by === undefined) return
        scrollTo(flick.contentY + by)
        event.accepted = true
    }

    readonly property Item keyed: flick.Window.activeFocusItem
    onKeyedChanged: {
        // a click must not move the page away under the pointer
        if (!keyed || (keyed as Control)?.focusReason === Qt.MouseFocusReason) return
        // nor when a field lets go, which leaves the focus to the whole tab or card around it
        if (keyed instanceof Loader) return
        for (let item = keyed; item; item = item.parent)
            if (item === flick.contentItem) return keepInView(keyed)
    }
    function keepInView(item) {
        const top = item.mapToItem(flick.contentItem, 0, 0).y, edge = Ui.sp(24)
        if (top - edge < flick.contentY + covered) scrollTo(top - edge - covered)
        else if (top + item.height + edge > flick.contentY + flick.height)
            scrollTo(Math.min(top - edge - covered, top + item.height + edge - flick.height))
    }
}
