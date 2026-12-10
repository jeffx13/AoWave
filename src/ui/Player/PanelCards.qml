import QtQuick
import QtQuick.Controls

Flickable {
    id: scroll
    default property alias cards: board.data
    readonly property real gap: Ui.sp(12)
    readonly property bool two: width >= Ui.sp(560)
    onTwoChanged: { chain(); place() }
    // the cards as written, which is their order in a single column
    property var written: []

    anchors { fill: parent; bottomMargin: Ui.sp(16) }
    contentHeight: board.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: AppScrollBar {
        parent: scroll.parent
        anchors { top: scroll.top; bottom: scroll.bottom; left: scroll.right; leftMargin: Ui.sp(4) }
    }

    Item {
        id: board
        width: scroll.width
        onWidthChanged: scroll.place()
    }
    function reveal(row) {
        const at = row ? row.mapToItem(board, 0, 0).y : 0
        if (!row || (at >= contentY && at + row.height <= contentY + height)) return
        contentY = Math.max(0, Math.min(contentHeight - height, at + (row.height - height) / 2))
    }
    // Tab follows child order, so it goes down one column, then the other
    function chain() {
        const order = [], beside = []
        for (const card of written) {
            if (two && card.column === 1) { beside.push(card); continue }
            if (card.column === 2) order.push(...beside.splice(0))
            order.push(card)
        }
        for (const card of order.concat(beside)) {
            card.parent = scroll.contentItem
            card.parent = board
        }
    }
    function place() {
        const half = Math.floor((board.width - gap) / 2), ends = [0, 0]
        for (const card of written) {
            const wide = !two || card.column === 2, at = wide ? 0 : card.column
            card.x = at * (half + gap)
            card.y = wide ? Math.max(ends[0], ends[1]) : ends[at]
            card.width = wide ? board.width : half
            card.height = card.implicitHeight
            const end = card.y + card.height + gap
            if (wide) ends[0] = ends[1] = end
            else ends[at] = end
        }
        board.height = Math.max(0, Math.max(ends[0], ends[1]) - gap)
    }
    Component.onCompleted: {
        written = Array.from(board.children).filter(card => card instanceof PanelCard)
        for (const card of written) card.implicitHeightChanged.connect(place)
        chain()
        place()
    }
}
