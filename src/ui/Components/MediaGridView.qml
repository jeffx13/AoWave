pragma ComponentBehavior: Bound
import QtQuick
import App

GridView {
    id: grid

    property real imageAspectRatio: Ui.coverAspect
    property bool rows: false
    readonly property real usualWidth: imageAspectRatio < 1 ? 230 : Ui.posterCell
    readonly property real minCellWidth: usualWidth * App.settings.cardSize / 100
    readonly property real gap: Ui.sp(rows ? 26 : 18)
    readonly property real tileWidth: cellWidth - gap
    readonly property int columns: rows ? (width > Ui.sp(900) ? 2 : 1) : width > 0 ? Math.max(1, Math.floor(width / minCellWidth)) : 1

    cellWidth: Math.max(1, Math.floor(width / columns))
    cellHeight: rows ? Ui.sp(88)
                     : Math.max(1, Math.round(tileWidth * imageAspectRatio) + Ui.coverFoot + Ui.sp(14))

    reuseItems: true
    cacheBuffer: Math.round(cellHeight * 2)

    boundsBehavior: Flickable.StopAtBounds
    boundsMovement: Flickable.StopAtBounds

    currentIndex: -1
    highlightFollowsCurrentItem: true
    highlightMoveDuration: Theme.dur(130)
    // what the keys bring a card clear of; never bound to the scroll, or Qt moves the list by it
    property real covered: 0
    highlightRangeMode: GridView.ApplyRange
    preferredHighlightBegin: covered + Ui.sp(12)
    preferredHighlightEnd: height - Ui.sp(12)
    // the range knows nothing of the header, so the first row brings the page's top along
    NumberAnimation { id: climb; target: grid; property: "contentY"; duration: Theme.dur(200); easing.type: Easing.OutCubic }
    bottomMargin: Ui.sp(12) + Ui.miniRoom

    // holds the top while the head resizes; contentYChanged is too late, originY may move first
    property real topWas: 0
    onOriginYChanged: {
        if (contentY <= topWas + 1) contentY = originY
        topWas = originY
    }

    onModelChanged: currentIndex = -1
    onCountChanged: if (currentIndex >= count) currentIndex = -1

    // the card at a point of the view, else the first in sight, and how far down it the point is
    function anchor(x, y) {
        const at = (column, down) => indexAt(Math.max(0, Math.min(columns - 1, column)) * cellWidth + 1, contentY + down)
        let down = y
        let index = at(Math.floor(x / cellWidth), down)
        if (index < 0) {
            down = Math.max(covered, -contentY) + 1
            index = at(0, down)
        }
        const item = index < 0 ? null : itemAtIndex(index)
        return item ? { index: index, into: (contentY + down - item.y) / cellHeight, y: down } : null
    }
    function hold(mark) {
        if (!mark) return
        climb.stop()
        forceLayout()
        positionViewAtIndex(mark.index, GridView.Contain)
        const item = itemAtIndex(mark.index)
        if (!item) return
        const end = originY + contentHeight + bottomMargin - height
        contentY = Math.max(originY, Math.min(end, item.y + mark.into * cellHeight - mark.y))
    }

    // wheel steps short of a notch
    property real turned: 0
    // card the wheel keeps in place while pointer and list rest between notches
    property var wheeled: null
    function sizeBy(steps, x, y) {
        if (rows || count === 0) return
        turned += steps
        const notches = Math.trunc(turned)
        turned -= notches
        const wanted = Math.max(1, columns - notches)
        if (wanted === columns) return
        // the middle of the sizes that give so many columns
        const size = Math.max(60, Math.min(200, Math.round(100 * width / ((wanted + 0.5) * usualWidth))))
        if (Math.max(1, Math.floor(width / (usualWidth * size / 100))) === columns) return
        const rests = wheeled && Math.abs(wheeled.x - x) < 3 && Math.abs(wheeled.y - y) < 3 && Math.abs(wheeled.at - contentY) < 1
        const mark = rests ? wheeled.mark : anchor(x, y)
        App.settings.cardSize = size
        hold(mark)
        wheeled = { x: x, y: y, mark: mark, at: contentY }
    }

    // set while the size is dragged, so the first card in sight stays there
    property bool pulled: false
    property var mark: null
    property real markedHeight: 0
    function remember() {
        mark = atYBeginning ? null : anchor(0, covered + gap)
        markedHeight = cellHeight
    }
    onPulledChanged: if (pulled) remember()
    onContentYChanged: if (pulled && cellHeight === markedHeight) remember()
    onCellHeightChanged: if (pulled) Qt.callLater(() => { hold(mark); markedHeight = cellHeight })

    function climbTo(y) {
        climb.stop()
        climb.to = Math.max(grid.originY, Math.min(grid.originY + grid.contentHeight + grid.bottomMargin - grid.height, y))
        climb.start()
    }
    function leap(key) {
        const rows = Math.max(1, Math.floor((grid.height - grid.covered) / grid.cellHeight)), at = grid.currentIndex
        const back = key === Qt.Key_Home || key === Qt.Key_PageUp, whole = key === Qt.Key_Home || key === Qt.Key_End
        if (at < 0) {
            climbTo(whole ? (back ? grid.originY : Infinity) : grid.contentY + (back ? -rows : rows) * grid.cellHeight)
            return
        }
        const last = grid.count - 1
        const to = whole ? (back ? 0 : last) : back ? Math.max(at % grid.columns, at - rows * grid.columns) : Math.min(last, at + rows * grid.columns)
        climb.stop()
        grid.currentIndex = to
        if (to < grid.columns) climbTo(grid.originY)
    }
    function moveCursor(key) {
        if (grid.count <= 0) return false
        if ([Qt.Key_Home, Qt.Key_End, Qt.Key_PageUp, Qt.Key_PageDown].includes(key)) { leap(key); return true }
        const step = key === Qt.Key_Up || key === Qt.Key_Down ? grid.columns : 1
        const back = key === Qt.Key_Left || key === Qt.Key_Up
        if (!back && key !== Qt.Key_Right && key !== Qt.Key_Down) return false
        const target = grid.currentIndex < 0 ? 0 : grid.currentIndex + (back ? -step : step)
        // Down from above a short last row lands on its last card
        const lastRow = Math.floor((grid.count - 1) / grid.columns)
        if (target < 0 || (key === Qt.Key_Down && Math.floor(grid.currentIndex / grid.columns) === lastRow)) return true
        grid.currentIndex = Math.min(grid.count - 1, target)
        climb.stop()
        if (grid.currentIndex < grid.columns && grid.contentY > grid.originY) climbTo(grid.originY)
        return true
    }
}
