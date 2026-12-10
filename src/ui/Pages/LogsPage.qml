pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: logPage
    focus: true

    // levels as the log model numbers them
    readonly property var steps: [
        { level: 3, label: qsTr("Errors") },
        { level: 2, label: qsTr("Warnings") },
        { level: 1, label: qsTr("Info") },
        { level: 0, label: qsTr("Debug") }
    ]
    readonly property var levelNames: [qsTr("Debug"), qsTr("Info"), qsTr("Warning"), qsTr("Error")]
    readonly property var marks: ["·", "●", "▲", "■"]
    readonly property var areaLabels: ({
        "App": qsTr("App"), "Danmaku": qsTr("Danmaku"), "Downloads": qsTr("Downloads"), "Library": qsTr("Library"),
        "Player": qsTr("Player"), "Qt": qsTr("Interface"), "Shown": qsTr("Shown"), "Sources": qsTr("Sources"),
        "Startup": qsTr("Start-up"), "Subtitles": qsTr("Subtitles"), "Sync": qsTr("Sync"), "Web": qsTr("Web")
    })
    readonly property var areaTips: ({
        "Qt": qsTr("Warnings from the interface"), "Shown": qsTr("Messages and dialogs shown to you"),
        "Startup": qsTr("How long each step of start-up took")
    })
    function areaLabel(area) { return areaLabels[area] || area }
    function number(n) { return Number(n).toLocaleString(Qt.locale(), "f", 0) }

    // a contiguous selection; the row clicked last shows in full
    property int anchorRow: -1
    property int selFirst: -1
    property int selLast: -1
    // each read walks every entry, so a hidden page leaves the counts be
    readonly property int total: visible ? App.logView.total : 0
    readonly property var levelCounts: visible ? App.logView.levelCounts : []
    readonly property var areaCounts: visible ? App.logView.areaCounts : []
    function select(row, extend) {
        if (row < 0 || row >= logList.count) return
        if (extend && anchorRow >= 0) {
            selFirst = Math.min(anchorRow, row)
            selLast = Math.max(anchorRow, row)
        } else {
            anchorRow = row
            selFirst = row
            selLast = row
        }
        logList.positionViewAtIndex(row, ListView.Contain)
    }
    function clearSelection() { anchorRow = -1; selFirst = -1; selLast = -1 }
    function selectedRows() {
        const rows = []
        for (let row = selFirst; row >= 0 && row <= selLast; ++row) rows.push(row)
        return rows
    }
    function copySelected() { if (selFirst >= 0) App.copyToClipboard(App.logView.text(selectedRows())) }
    function copyShown() { App.copyToClipboard(App.diagnostics() + "\n\n" + App.logView.text()) }
    function clearLogs() {
        const handle = App.logList.hold()
        if (handle === 0) return
        Ui.offerUndo(qsTr("Cleared from this page. The log file keeps every line."),
                     () => App.logList.restoreHeld(handle), () => App.logList.settleHeld(handle))
    }
    function setLevel(level) {
        App.logView.minLevel = level
        App.settings.setValue("logging/minLevel", level)
    }
    // picks last the session and hidden areas are kept, so an area that first logs later still shows
    function setHidden(areas) {
        App.logView.hiddenAreas = areas
        App.settings.setValue("logging/hiddenAreas", areas)
    }
    function showOnly(area) {
        App.logView.areas = [area]
        setHidden([])
    }
    function showAllAreas() {
        App.logView.areas = []
        setHidden([])
    }
    function toggleArea(area) {
        if (App.logView.hiddenAreas.indexOf(area) >= 0) {
            setHidden(App.logView.hiddenAreas.filter(a => a !== area))
            return
        }
        const areas = App.logView.areas.slice()
        const at = areas.indexOf(area)
        if (at >= 0) areas.splice(at, 1)
        else areas.push(area)
        App.logView.areas = areas
    }
    function hideArea(area) {
        const areas = App.logView.areas.filter(a => a !== area)
        App.logView.areas = areas
        if (areas.length === 0) setHidden(App.logView.hiddenAreas.concat([area]))
    }
    function resetFilters() {
        searchField.text = ""
        setLevel(1)
        showAllAreas()
    }
    // the Menu key opens it at the row, a click where the pointer is
    function openRowMenu(row, keyed = false) {
        rowMenu.row = row
        rowMenu.entry = App.logView.entry(row)
        if (keyed) logList.positionViewAtIndex(row, ListView.Contain)
        const at = keyed ? logList.itemAtIndex(row) : null
        if (at) rowMenu.popup(at, Ui.sp(60), at.height / 2)
        else rowMenu.popup()
    }
    function linkified(text) {
        // StyledText hands an href on as written, so the address goes in raw; it holds no quote or bracket
        return String(text).split(/(https?:\/\/[^\s<>"']+)/)
            .map((part, i) => i % 2 ? "<a href=\"" + part + "\">" + Ui.escapeHtml(part) + "</a>" : Ui.escapeHtml(part)).join("")
    }
    function linkIn(text) {
        const found = /https?:\/\/[^\s<>"']+/.exec(String(text))
        return found ? found[0] : ""
    }

    Component.onCompleted: {
        const level = Number(App.settings.value("logging/minLevel", 1))
        App.logView.minLevel = isNaN(level) ? 1 : level
        App.logView.hiddenAreas = App.settings.history("logging/hiddenAreas")
        // opens on the newest lines; endQueued keeps a line that lands first from turning follow off
        logList.endQueued = true
        Qt.callLater(logList.toEnd)
    }
    onVisibleChanged: if (visible) {
        App.logList.markSeen()
        logList.forceActiveFocus()
    }
    onActiveFocusChanged: if (activeFocus) logList.forceActiveFocus()

    Connections {
        target: App.logList
        function onErrorsUnseenChanged() { if (logPage.visible && App.logList.errorsUnseen) App.logList.markSeen() }
    }
    Connections {
        target: App.logView
        function onFiltersChanged() { logPage.clearSelection() }
        function onModelReset() {
            logPage.clearSelection()
            logList.endQueued = true
            Qt.callLater(logList.toEnd)
        }
        function onRowsRemoved(parent, first, last) {
            if (logPage.selFirst < 0) return
            const removed = last - first + 1
            if (last < logPage.selFirst) {
                logPage.anchorRow -= removed
                logPage.selFirst -= removed
                logPage.selLast -= removed
            } else if (first <= logPage.selLast) {
                logPage.clearSelection()
            }
        }
    }

    Column {
        id: topBar
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 16 }
        spacing: 10

        PageHeader {
            width: parent.width
            height: Ui.controlHeight
            title: qsTr("Logs")
            subtitle: App.logView.count === logPage.total
                      ? (logPage.total === 1 ? qsTr("1 entry") : qsTr("%1 entries").arg(logPage.number(logPage.total)))
                      : qsTr("%1 of %2").arg(logPage.number(App.logView.count)).arg(logPage.number(logPage.total))
            AppTextField {
                id: searchField
                Layout.preferredWidth: Ui.sp(240)
                placeholderText: qsTr("Search logs")
                showClearButton: true
                onTextChanged: searchDelay.restart()
                Keys.onDownPressed: logList.forceActiveFocus()
                Timer {
                    id: searchDelay
                    interval: 150
                    onTriggered: App.logView.search = searchField.text
                }
            }
            AppButton {
                text: qsTr("Open folder")
                compact: true
                secondary: true
                onClicked: App.logList.openFolder()
            }
            AppButton {
                id: copyButton
                text: qsTr("Copy")
                compact: true
                secondary: true
                enabled: App.logView.count > 0
                onClicked: logPage.copyShown()
                AppToolTip { visible: copyButton.hovered; text: qsTr("Copy the shown entries with app and system details") }
            }
            AppButton {
                text: qsTr("Clear")
                compact: true
                secondary: true
                enabled: logPage.total > 0
                onClicked: logPage.clearLogs()
            }
        }

        Flow {
            width: parent.width
            spacing: 6

            Repeater {
                model: logPage.steps
                delegate: Chip {
                    required property var modelData
                    readonly property int count: logPage.levelCounts[modelData.level] || 0
                    interactive: true
                    checked: App.logView.minLevel === modelData.level
                    tint: modelData.level > App.logView.minLevel ? Theme.accent : "transparent"
                    label: modelData.label + "  " + logPage.number(count)
                    Accessible.name: modelData.label
                    onClicked: logPage.setLevel(modelData.level)
                }
            }

            Item { width: Ui.sp(10); height: 1 }

            Chip {
                interactive: true
                checked: App.logView.areas.length === 0 && App.logView.hiddenAreas.length === 0
                label: qsTr("All areas")
                onClicked: logPage.showAllAreas()
            }
            Repeater {
                model: logPage.areaCounts
                delegate: Chip {
                    id: areaChip
                    required property var modelData
                    readonly property bool picked: App.logView.areas.indexOf(modelData.area) >= 0
                    readonly property bool hiddenArea: App.logView.hiddenAreas.indexOf(modelData.area) >= 0
                    visible: picked || hiddenArea || modelData.count > 0
                    interactive: true
                    checked: picked
                    iconName: hiddenArea ? "eye-off" : ""
                    label: logPage.areaLabel(modelData.area) + "  " + logPage.number(modelData.count)
                    Accessible.name: hiddenArea ? qsTr("%1, hidden").arg(logPage.areaLabel(modelData.area))
                                                : logPage.areaLabel(modelData.area)
                    onClicked: logPage.toggleArea(modelData.area)
                    readonly property string tip: hiddenArea ? qsTr("Hidden") : logPage.areaTips[modelData.area] || ""
                    Loader {
                        active: areaChip.hovered && areaChip.tip !== ""
                        sourceComponent: AppToolTip { parent: areaChip; text: areaChip.tip; visible: true }
                    }
                }
            }
        }
    }

    FontMetrics { id: rowMetrics; font.family: Ui.fontFamily; font.pixelSize: Ui.sp(Theme.compactSize) }
    readonly property int timeWidth: Math.ceil(rowMetrics.advanceWidth("00:00:00")) + Ui.sp(12)
    readonly property int markWidth: Ui.sp(22)
    readonly property int areaWidth: {
        let widest = 0
        for (const entry of logPage.areaCounts)
            widest = Math.max(widest, rowMetrics.advanceWidth(areaLabel(entry.area)))
        return Math.min(Ui.sp(140), Math.ceil(widest * 1.1)) + Ui.sp(14)
    }

    Card {
        id: logCard
        anchors { left: parent.left; right: parent.right; top: topBar.bottom; bottom: parent.bottom; margins: 16; topMargin: 12 }

        ListView {
            id: logList
            anchors { fill: parent; margins: 4; rightMargin: Ui.sp(Theme.scrollbarGutter) }
            model: App.logView
            clip: true
            reuseItems: true
            activeFocusOnTab: true
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Log entries")

            ScrollBar.vertical: AppScrollBar {
                parent: logList.parent
                anchors { top: logList.top; left: logList.right; bottom: logList.bottom; leftMargin: 2 }
                width: 6
                barColor: Theme.textMuted
            }

            // stays on the newest line while it was at the end when lines arrive
            property bool follow: true
            property bool endQueued: false
            function toEnd() {
                endQueued = false
                follow = true
                positionViewAtEnd()
            }
            // at the cap a line in is a line out, so the count alone never says a line arrived
            function judgeFollow() { if (!endQueued) follow = atYEnd || count === 0 }
            Connections {
                target: App.logView
                function onRowsAboutToBeRemoved() { logList.judgeFollow() }
                function onRowsAboutToBeInserted() { logList.judgeFollow() }
                function onRowsInserted() {
                    if (!logList.follow || logList.endQueued) return
                    logList.endQueued = true
                    Qt.callLater(logList.toEnd)
                }
            }

            Keys.onPressed: event => {
                const ctrl = event.modifiers & Qt.ControlModifier
                const shift = event.modifiers & Qt.ShiftModifier
                const last = logList.count - 1
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                    const step = event.key === Qt.Key_Up ? -1 : 1
                    if (shift && logPage.anchorRow >= 0) {
                        // the end away from the anchor moves
                        const moving = logPage.selFirst < logPage.anchorRow ? logPage.selFirst : logPage.selLast
                        const row = Math.max(0, Math.min(last, moving + step))
                        logPage.selFirst = Math.min(logPage.anchorRow, row)
                        logPage.selLast = Math.max(logPage.anchorRow, row)
                        logList.positionViewAtIndex(row, ListView.Contain)
                    } else {
                        logPage.select(logPage.anchorRow < 0 ? (step < 0 ? last : 0)
                                                             : Math.max(0, Math.min(last, logPage.anchorRow + step)), false)
                    }
                } else if (event.key === Qt.Key_Home) {
                    logPage.select(0, shift)
                } else if (event.key === Qt.Key_End) {
                    if (shift) logPage.select(logList.count - 1, true)
                    else { logPage.clearSelection(); logList.toEnd() }
                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                    const page = Math.max(1, Math.floor(logList.height / Ui.sp(26)))
                    const base = logPage.anchorRow >= 0 ? logPage.anchorRow : logList.indexAt(0, logList.contentY)
                    logPage.select(Math.max(0, Math.min(logList.count - 1, base + (event.key === Qt.Key_PageUp ? -page : page))), shift)
                } else if (ctrl && event.key === Qt.Key_A) {
                    if (logList.count > 0) {
                        logPage.anchorRow = 0
                        logPage.selFirst = 0
                        logPage.selLast = logList.count - 1
                    }
                } else if (ctrl && event.key === Qt.Key_C) {
                    logPage.copySelected()
                } else if ((ctrl && event.key === Qt.Key_F) || event.key === Qt.Key_Slash) {
                    searchField.forceActiveFocus()
                } else if (event.key === Qt.Key_Escape && logPage.selFirst >= 0) {
                    logPage.clearSelection()
                } else if (Ui.isMenuKey(event) && logPage.anchorRow >= 0) {
                    logPage.openRowMenu(logPage.anchorRow, true)
                } else {
                    return
                }
                event.accepted = true
            }

            delegate: Item {
                id: row
                required property int index
                required property string time
                required property string stamp
                required property string area
                required property string message
                required property int level
                required property int repeats
                readonly property bool current: index === logPage.anchorRow
                readonly property bool selected: index >= logPage.selFirst && index <= logPage.selLast

                width: ListView.view.width
                height: Math.max(timeText.implicitHeight, messageText.implicitHeight) + Ui.sp(8)
                Accessible.role: Accessible.ListItem
                Accessible.name: logPage.levelNames[level] + ", " + logPage.areaLabel(area) + ", " + message

                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: row.selected ? Theme.accentSoft : rowHover.hovered ? Theme.surfaceAlt : "transparent"
                }
                Text {
                    id: timeText
                    x: 8
                    y: Ui.sp(4)
                    text: row.time
                    color: Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.features: { "tnum": 1 }
                    Loader {
                        active: timeHover.hovered
                        sourceComponent: AppToolTip {
                            parent: timeText
                            text: row.repeats > 1 ? qsTr("%1, the last of %2").arg(row.stamp).arg(row.repeats) : row.stamp
                            visible: true
                        }
                    }
                    HoverHandler { id: timeHover }
                }
                Text {
                    x: timeText.x + logPage.timeWidth
                    y: timeText.y
                    width: logPage.markWidth
                    text: logPage.marks[row.level] || ""
                    color: Theme.logColor(row.level)
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    horizontalAlignment: Text.AlignHCenter
                }
                Text {
                    id: areaText
                    x: timeText.x + logPage.timeWidth + logPage.markWidth
                    y: timeText.y
                    width: logPage.areaWidth
                    text: logPage.areaLabel(row.area)
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    id: messageText
                    x: areaText.x + areaText.width
                    y: Ui.sp(2)
                    width: row.width - x - (repeatsText.visible ? repeatsText.width + 16 : 8)
                    text: row.current ? logPage.linkified(row.message) : row.message
                    textFormat: row.current ? Text.StyledText : Text.PlainText
                    wrapMode: row.current ? Text.Wrap : Text.NoWrap
                    maximumLineCount: row.current ? 400 : 1
                    elide: row.current ? Text.ElideNone : Text.ElideRight
                    color: row.level >= 3 ? Theme.textDanger : Theme.textPrimary
                    linkColor: Theme.textAccent
                    font.pixelSize: Ui.sp(Theme.bodySize)
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
                Text {
                    id: repeatsText
                    anchors { right: parent.right; rightMargin: 8 }
                    y: timeText.y
                    visible: row.repeats > 1
                    text: "×" + logPage.number(row.repeats)
                    color: Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.features: { "tnum": 1 }
                }

                HoverHandler {
                    id: rowHover
                    cursorShape: messageText.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
                TapHandler {
                    id: rowTap
                    acceptedButtons: Qt.LeftButton
                    onTapped: {
                        logList.forceActiveFocus()
                        logPage.select(row.index, rowTap.point.modifiers & Qt.ShiftModifier)
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: {
                        logList.forceActiveFocus()
                        if (!row.selected) logPage.select(row.index, false)
                        logPage.openRowMenu(row.index)
                    }
                }
            }
        }
    }

    AppMenu {
        id: rowMenu
        property int row: -1
        // read once: lines that arrive while the menu is open move the rows under it
        property var entry: ({})
        readonly property string link: logPage.linkIn(entry.message)
        Action {
            icon.name: "copy"
            text: logPage.selLast > logPage.selFirst ? qsTr("Copy %1 entries").arg(logPage.selLast - logPage.selFirst + 1) : qsTr("Copy")
            onTriggered: logPage.copySelected()
        }
        Action {
            icon.name: "clipboard"
            text: qsTr("Copy message")
            onTriggered: App.copyToClipboard(rowMenu.entry.message)
        }
        Action {
            property bool shown: rowMenu.link !== ""
            icon.name: "link"
            text: qsTr("Copy link")
            onTriggered: App.copyToClipboard(rowMenu.link)
        }
        Action {
            property bool shown: rowMenu.link !== ""
            icon.name: "external-link"
            text: qsTr("Open in browser")
            onTriggered: Qt.openUrlExternally(rowMenu.link)
        }
        Action {
            icon.name: "search"
            text: qsTr("Only %1").arg(logPage.areaLabel(rowMenu.entry.area))
            onTriggered: logPage.showOnly(rowMenu.entry.area)
        }
        Action {
            icon.name: "eye-off"
            text: qsTr("Hide %1").arg(logPage.areaLabel(rowMenu.entry.area))
            onTriggered: logPage.hideArea(rowMenu.entry.area)
        }
    }

    EmptyState {
        anchors.centerIn: logCard
        visible: App.logView.count === 0
        icon: logPage.total > 0 ? "search" : "file"
        title: logPage.total > 0 ? qsTr("No entries match") : qsTr("No log entries")
        hint: logPage.total > 0 ? qsTr("Clear the search, or show more levels and areas.") : ""
        actionText: logPage.total > 0 ? qsTr("Reset filters") : ""
        onActionTriggered: logPage.resetFilters()
    }

    IconButton {
        size: "large"
        boxRadius: height / 2
        anchors { right: logCard.right; bottom: logCard.bottom; margins: 14 }
        readonly property bool away: !logList.atYEnd && logList.count > 0
        visible: opacity > 0.01
        opacity: away ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(140) } }
        active: true
        hoverColor: hovered ? Theme.accentLight : Theme.accent
        iconName: "arrow-down-to-line"
        iconColor: Theme.accentInk
        iconHoverColor: Theme.accentInk
        tip: qsTr("Jump to latest")
        onClicked: {
            logPage.clearSelection()
            logList.toEnd()
        }
    }
}
