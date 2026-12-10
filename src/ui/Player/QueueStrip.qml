pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

// the shows beside the one whose episodes the side list shows: what comes next, then what is past
Item {
    id: strip
    // as Playlist::listAt tells of each, with its cover
    property var shows: []
    property var coming: []
    // the row whose episodes are looked at, -1 for none
    property int looked: -1
    // the room it may have at most
    property real room: 0
    signal lookRequested(int row)
    signal menuRequested(int row)
    signal removeRequested(int row, string name)
    signal clearRequested()

    readonly property var rows: [...shows.filter(show => !show.past), ...coming.map(show => Object.assign({ row: -1, loading: true }, show)),
                                 ...shows.filter(show => show.past)]
    readonly property int next: shows.filter(show => !show.past).length + coming.length
    readonly property real cell: Ui.sp(60)
    // whole rows, up to three
    readonly property real few: head.height + cell * Math.max(1, Math.min(3, Math.floor((room * 0.42 - head.height) / cell)))
    readonly property real whole: head.height + list.contentHeight
    property bool open: false
    readonly property bool opens: whole > few + 1

    property int dragFrom: -1
    property int dropAt: -1
    onRowsChanged: { dragFrom = -1; dropAt = -1 }

    visible: rows.length > 0
    height: visible ? Math.min(whole, open ? Math.max(few, room * 0.7) : few) : 0
    Behavior on height { enabled: strip.opens; NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }

    // the list row a place in the strip stands for, as the lists before the playing one lie last here
    function drop(from, to) {
        const moved = rows[from]?.row ?? -1, at = rows[to]?.row ?? -1
        if (moved >= 0 && at >= 0 && moved !== at) App.playlist.moveRoot(moved, at)
    }

    Item {
        id: head
        width: parent.width
        height: Ui.sp(46)
        Heading {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            text: strip.next > 0 ? qsTr("Next up") + (strip.next > 1 ? " · " + qsTr("%1 shows").arg(strip.next) : "") : qsTr("Played before")
            size: Theme.bodySize
            color: Theme.onOverlay
            IconButton {
                visible: strip.opens
                iconName: "chevron-down"
                rotation: strip.open ? 0 : 180
                tip: strip.open ? qsTr("Less") : qsTr("Show all")
                onClicked: strip.open = !strip.open
            }
            IconButton { iconName: "clear"; tip: qsTr("Clear playlist"); onClicked: strip.clearRequested() }
        }
    }

    ListView {
        id: list
        anchors { top: head.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: strip.rows
        ScrollBar.vertical: AppScrollBar {
            parent: strip
            anchors { top: list.top; bottom: list.bottom; left: list.right; leftMargin: Ui.sp(2) }
        }
        delegate: Item {
            id: one
            required property var modelData
            required property int index
            readonly property bool loading: modelData.loading ?? false
            readonly property bool past: modelData.past ?? false
            // the first of those the playlist has gone past says so, unless the head does
            readonly property bool begins: past && strip.next > 0 && !(strip.rows[index - 1]?.past ?? false)
            width: list.width
            height: (begins ? Ui.sp(30) : 0) + strip.cell

            Text {
                visible: one.begins
                anchors { left: parent.left; bottom: row.top; bottomMargin: Ui.sp(4) }
                text: qsTr("Played before")
                color: Theme.onOverlayDim
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
            ListRow {
                id: row
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: strip.cell
                lined: !Theme.look.plainRows
                selected: strip.dragFrom === one.index || strip.looked >= 0 && strip.looked === one.modelData.row
                hovered: hover.hovered
                opacity: one.past && !hover.hovered ? 0.7 : 1
                HoverHandler { id: hover; enabled: !one.loading }
                Accessible.role: Accessible.Button
                Accessible.name: one.modelData.title
                Accessible.description: place.text
                Accessible.onPressAction: strip.lookRequested(one.modelData.row)

                MouseArea {
                    anchors.fill: parent
                    enabled: !one.loading
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    preventStealing: true
                    cursorShape: strip.dragFrom >= 0 ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property real startY: 0
                    property bool moved: false
                    onPressed: mouse => { startY = mouse.y; moved = false }
                    onPositionChanged: mouse => {
                        if (!(pressedButtons & Qt.LeftButton)) return
                        if (strip.dragFrom < 0) {
                            if (Math.abs(mouse.y - startY) < Ui.sp(8)) return
                            moved = true
                            strip.dragFrom = one.index
                        }
                        const at = list.indexAt(1, mapToItem(list.contentItem, mouse.x, mouse.y).y)
                        if (at >= 0 && (strip.rows[at]?.row ?? -1) >= 0) strip.dropAt = at
                    }
                    onReleased: {
                        const from = strip.dragFrom, to = strip.dropAt
                        strip.dragFrom = -1
                        strip.dropAt = -1
                        if (from >= 0 && to >= 0 && from !== to) strip.drop(from, to)
                    }
                    onCanceled: { strip.dragFrom = -1; strip.dropAt = -1 }
                    onClicked: mouse => {
                        if (moved) return
                        if (mouse.button === Qt.RightButton) strip.menuRequested(one.modelData.row)
                        else strip.lookRequested(one.modelData.row)
                    }
                }
                Item {
                    id: front
                    anchors { left: parent.left; leftMargin: Ui.sp(9); verticalCenter: parent.verticalCenter }
                    width: Ui.sp(34)
                    height: Ui.sp(48)
                    CoverImage {
                        anchors.fill: parent
                        visible: !!one.modelData.cover
                        radius: 0
                        source: one.modelData.cover ?? ""
                        decodeWidth: 120
                    }
                    AppIcon {
                        anchors.centerIn: parent
                        visible: !one.modelData.cover
                        name: one.modelData.local ? "folder" : "list-video"
                        size: Ui.sp(22)
                        color: row.ink
                    }
                }
                Column {
                    anchors { left: front.right; leftMargin: Ui.sp(11); right: end.left; rightMargin: Ui.sp(8); verticalCenter: parent.verticalCenter }
                    MarqueeText {
                        id: name
                        width: parent.width
                        text: one.modelData.title
                        color: row.ink
                        horizontalAlignment: Text.AlignLeft
                        active: hover.hovered
                        marqueeSpeed: 50
                    }
                    Text {
                        id: place
                        width: parent.width
                        visible: text !== ""
                        text: one.loading ? qsTr("Loading…") : Ui.placeOf(one.modelData)
                        color: row.selected ? row.ink : Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                }
                Item {
                    id: end
                    anchors { right: parent.right; rightMargin: Ui.sp(2); verticalCenter: parent.verticalCenter }
                    width: Ui.sp(32)
                    height: Ui.sp(32)
                    AppSpinner { anchors.centerIn: parent; visible: one.loading; running: visible; width: Ui.sp(20); height: width; color: row.ink }
                    IconButton {
                        anchors.centerIn: parent
                        visible: !one.loading && (one.modelData.removable ?? false)
                        size: "small"
                        iconName: "x"
                        destructive: true
                        tip: qsTr("Remove")
                        onClicked: strip.removeRequested(one.modelData.row, one.modelData.title)
                    }
                }
            }
            Rectangle {
                visible: strip.dropAt === one.index && strip.dragFrom >= 0 && strip.dragFrom !== one.index
                anchors { left: parent.left; right: parent.right }
                y: strip.dropAt > strip.dragFrom ? parent.height - 1 : parent.height - strip.cell - 1
                z: 2
                height: 2
                color: Theme.onOverlayAccent
            }
        }
    }
}
