pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: logPage
    focus: true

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

    property int anchorRow: -1
    property int selFirst: -1
    property int selLast: -1
    // each read walks every entry, so a hidden page leaves the counts be
    readonly property int total: visible ? App.logView.total : 0
    readonly property var levelCounts: visible ? App.logView.levelCounts : []
    readonly property var areaCounts: visible ? App.logView.areaCounts : []
    // one string, so chips are not rebuilt when only their counts change
    readonly property string areaNames: JSON.stringify(areaCounts.map(entry => entry.area))
    // bring scrolls to the row, as keys do; a clicked row stays put while it opens
    function select(row, extend, bring = true) {
        if (row < 0 || row >= logList.count) return
        const item = logList.itemAtIndex(row)
        const at = item ? item.y - logList.contentY : 0
        if (extend && anchorRow >= 0) {
            selFirst = Math.min(anchorRow, row)
            selLast = Math.max(anchorRow, row)
        } else {
            anchorRow = row
            selFirst = row
            selLast = row
        }
        // the row open before closes, which would pull this one up
        logList.forceLayout()
        const now = logList.itemAtIndex(row)
        if (item && now) {
            logList.contentY = now.y - at
            logList.returnToBounds()
        }
        if (bring) logList.positionViewAtIndex(row, ListView.Contain)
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
        fade.turn(() => App.logView.minLevel = level)
        App.settings.setValue("logging/minLevel", level)
    }
    // hidden areas are saved, not shown ones, so an area that first logs later still shows
    function setHidden(areas) {
        App.logView.hiddenAreas = areas
        App.settings.setValue("logging/hiddenAreas", areas)
    }
    function showOnly(area) {
        fade.turn(() => {
            App.logView.areas = [area]
            setHidden([])
        })
    }
    function showAllAreas() {
        fade.turn(() => {
            App.logView.areas = []
            setHidden([])
        })
    }
    function toggleArea(area) {
        fade.turn(() => pickArea(area))
    }
    function pickArea(area) {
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
        fade.turn(() => {
            const areas = App.logView.areas.filter(a => a !== area)
            App.logView.areas = areas
            if (areas.length === 0) setHidden(App.logView.hiddenAreas.concat([area]))
        })
    }
    function resetFilters() {
        fade.turn(() => {
            searchField.text = ""
            App.logView.minLevel = 1
            App.settings.setValue("logging/minLevel", 1)
            App.logView.areas = []
            setHidden([])
        })
    }
    function openRowMenu(row, keyed = false) {
        const menu = rowMenu.made()
        menu.entry = App.logView.entry(row)
        if (keyed) logList.positionViewAtIndex(row, ListView.Contain)
        const at = keyed ? logList.itemAtIndex(row) : null
        if (at) menu.popup(at, Ui.sp(60), at.height / 2)
        else menu.popup()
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

    PageTop {
        id: banner
        scene: "logs"
        title: qsTr("Logs")
        tall: Ui.sp(Theme.look.pageTop.low)
        // folded away where large text in a small window would leave the list but a line or two
        held: logPage.height - height - topBar.height < Ui.tp(200) ? height : 0
        PageTitle { visible: banner.held === 0; text: banner.title; low: true }
    }

    Column {
        id: topBar
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: Ui.pageMargin; topMargin: Math.max(banner.below, Ui.barHeight) + Ui.sp(14) }
        spacing: Ui.sp(10)

        GridLayout {
            width: parent.width
            columnSpacing: Ui.sp(8)
            rowSpacing: Ui.sp(8)
            columns: searchField.implicitWidth + entries.implicitWidth + logTools.implicitWidth + Ui.sp(60) > width ? 1 : 2
            RowLayout {
                spacing: Ui.sp(8)
                AppTextField {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.maximumWidth: Ui.sp(440)
                    iconName: "search"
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
                Text {
                    id: entries
                    Layout.leftMargin: Ui.sp(6)
                    Layout.fillWidth: true
                    text: App.logView.count === logPage.total
                          ? (logPage.total === 1 ? qsTr("1 entry") : qsTr("%1 entries").arg(logPage.number(logPage.total)))
                          : qsTr("%1 of %2").arg(logPage.number(App.logView.count)).arg(logPage.number(logPage.total))
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    elide: Text.ElideRight
                }
            }
            RowLayout {
                id: logTools
                Layout.alignment: Qt.AlignRight
                spacing: Ui.sp(8)
                AppButton {
                    Layout.leftMargin: Ui.sp(8)
                    iconName: "folder-open"
                    text: qsTr("Open folder")
                    secondary: true
                    onClicked: App.logList.openFolder()
                }
                AppButton {
                    id: copyButton
                    iconName: "copy"
                    text: qsTr("Copy")
                    secondary: true
                    enabled: App.logView.count > 0
                    onClicked: logPage.copyShown()
                    Tip { visible: copyButton.hovered; text: qsTr("Copy the shown entries with app and system details") }
                }
                AppButton {
                    iconName: "x"
                    text: qsTr("Clear")
                    secondary: true
                    enabled: logPage.total > 0
                    onClicked: logPage.clearLogs()
                }
            }
        }

        Flow {
            width: parent.width
            spacing: Ui.sp(8)

            Row {
                // the wider gap stays on the strip's row when the chips wrap to the next
                rightPadding: Ui.sp(8)
                Segmented {
                    id: levels
                    height: Ui.controlHeight
                    parts: logPage.steps.map(step => ({ key: String(step.level), label: step.label, count: logPage.levelCounts[step.level] || 0 }))
                    current: String(App.logView.minLevel)
                    longestCount: "0000"
                    onPicked: key => logPage.setLevel(Number(key))
                    HoverHandler { id: levelHover }
                    Tip { visible: levelHover.hovered; text: qsTr("This level and above") }
                }
            }

            Chip {
                height: levels.height
                interactive: true
                checked: App.logView.areas.length === 0 && App.logView.hiddenAreas.length === 0
                label: qsTr("All areas")
                onClicked: logPage.showAllAreas()
            }
            Repeater {
                model: JSON.parse(logPage.areaNames)
                delegate: Chip {
                    id: areaChip
                    required property string modelData
                    required property int index
                    readonly property int count: logPage.areaCounts[index]?.count ?? 0
                    readonly property bool picked: App.logView.areas.indexOf(modelData) >= 0
                    readonly property bool hiddenArea: App.logView.hiddenAreas.indexOf(modelData) >= 0
                    // every area keeps its place and its width, so lines coming in wrap nothing anew
                    width: implicitWidth + Math.max(0, Math.ceil(chipFont.advanceWidth(logPage.number(9999))
                                                                 - chipFont.advanceWidth(logPage.number(count))))
                    opacity: picked || hiddenArea || count > 0 ? 1 : 0.42
                    height: levels.height
                    interactive: true
                    checked: picked
                    iconName: hiddenArea ? "eye-off" : ""
                    label: logPage.areaLabel(modelData) + "  " + logPage.number(count)
                    Accessible.name: hiddenArea ? qsTr("%1, hidden").arg(logPage.areaLabel(modelData))
                                                : logPage.areaLabel(modelData)
                    onClicked: logPage.toggleArea(modelData)
                    readonly property string tip: hiddenArea ? qsTr("Hidden") : count === 0 && !picked ? qsTr("Nothing at this level")
                                                  : logPage.areaTips[modelData] || ""
                    Loader {
                        active: areaChip.hovered && areaChip.tip !== ""
                        sourceComponent: AppToolTip { parent: areaChip; text: areaChip.tip; visible: true }
                    }
                }
            }
        }
    }

    // the size a chip writes in when it is as high as the strip beside it
    FontMetrics { id: chipFont; font.family: Ui.fontFamily; font.pixelSize: Ui.tp(Ui.controlHeight > Ui.tp(34) ? Theme.bodySize : Theme.captionSize) }
    FontMetrics { id: rowMetrics; font.family: Ui.fontFamily; font.pixelSize: Ui.tp(Theme.metadataSize) }
    readonly property int timeWidth: { void rowMetrics.font; return Math.ceil(rowMetrics.advanceWidth("00:00:00")) + Ui.sp(12) }
    readonly property int markWidth: Ui.sp(22)
    readonly property int areaWidth: {
        void rowMetrics.font
        let widest = 0
        for (const entry of logPage.areaCounts)
            widest = Math.max(widest, rowMetrics.advanceWidth(areaLabel(entry.area)))
        return Math.min(Ui.sp(140), Math.ceil(widest * 1.1)) + Ui.sp(14)
    }

    CrossFade { id: fade; of: logList }

    Item {
        id: logCard
        anchors { left: parent.left; right: parent.right; top: topBar.bottom; bottom: parent.bottom; margins: Ui.pageMargin; topMargin: Ui.sp(12); bottomMargin: 0 }
        Rectangle { width: parent.width; height: 1; color: Theme.border }

        ListView {
            id: logList
            anchors { fill: parent; topMargin: 1 }
            topMargin: Ui.sp(4)
            bottomMargin: Ui.sp(16) + Ui.miniRoom
            model: App.logView
            clip: true
            reuseItems: true
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Log entries")

            ScrollBar.vertical: AppScrollBar {
                parent: logList.parent
                anchors { top: logList.top; left: logList.right; bottom: logList.bottom; leftMargin: Ui.sp(6) }
            }

            property bool follow: true
            property bool endQueued: false
            function toEnd() {
                endQueued = false
                follow = true
                positionViewAtEnd()
                // which leaves out the room below the last line, and the end is past it
                if (contentHeight + bottomMargin > height) contentY = originY + contentHeight + bottomMargin - height
            }
            // a filter row more above it, or one less, leaves the newest line in sight
            property real stood: 0
            onHeightChanged: {
                if (!endQueued && contentY + stood >= originY + contentHeight + bottomMargin - 1) {
                    endQueued = true
                    Qt.callLater(toEnd)
                }
                stood = height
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
                // with Shift the end away from the anchor moves
                const from = logPage.selFirst === logPage.anchorRow ? logPage.selLast : logPage.selFirst
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                    const step = event.key === Qt.Key_Up ? -1 : 1
                    logPage.select(logPage.anchorRow < 0 ? (step < 0 ? last : 0) : Math.max(0, Math.min(last, from + step)), shift)
                } else if (event.key === Qt.Key_Home) {
                    logPage.select(0, shift)
                } else if (event.key === Qt.Key_End) {
                    if (shift) logPage.select(logList.count - 1, true)
                    else { logPage.clearSelection(); logList.toEnd() }
                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                    const page = Math.max(1, Math.floor(logList.height / Ui.sp(26)))
                    const base = logPage.anchorRow >= 0 ? from : logList.indexAt(0, logList.contentY)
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
                    color: row.selected ? Theme.accentSoft : rowHover.hovered ? Theme.surfaceAlt : "transparent"
                }
                Text {
                    id: timeText
                    x: 8
                    y: Ui.sp(4)
                    text: row.time
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.metadataSize)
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
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                    horizontalAlignment: Text.AlignHCenter
                }
                Text {
                    id: areaText
                    x: timeText.x + logPage.timeWidth + logPage.markWidth
                    y: timeText.y
                    width: logPage.areaWidth
                    text: logPage.areaLabel(row.area)
                    color: Theme.textSecondary
                    font.pixelSize: Ui.tp(Theme.metadataSize)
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
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
                Text {
                    id: repeatsText
                    anchors { right: parent.right; rightMargin: 8 }
                    y: timeText.y
                    visible: row.repeats > 1
                    text: "×" + logPage.number(row.repeats)
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.metadataSize)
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
                        logPage.select(row.index, rowTap.point.modifiers & Qt.ShiftModifier, false)
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: {
                        logList.forceActiveFocus()
                        if (!row.selected) logPage.select(row.index, false, false)
                        logPage.openRowMenu(row.index)
                    }
                }
            }
        }
    }

    Later {
        id: rowMenu
        anchors.fill: parent
        AppMenu {
            id: entryMenu
            // read once, as lines arriving while the menu is open move the rows under it
            property var entry: ({})
            readonly property string link: logPage.linkIn(entry.message)
            Action {
                icon.name: "copy"
                text: logPage.selLast > logPage.selFirst ? qsTr("Copy %1 entries").arg(logPage.selLast - logPage.selFirst + 1) : qsTr("Copy")
                onTriggered: logPage.copySelected()
            }
            Action {
                icon.name: "copy"
                text: qsTr("Copy message")
                onTriggered: App.copyToClipboard(entryMenu.entry.message)
            }
            Action {
                property bool shown: entryMenu.link !== ""
                icon.name: "link"
                text: qsTr("Copy link")
                onTriggered: App.copyToClipboard(entryMenu.link)
            }
            Action {
                property bool shown: entryMenu.link !== ""
                icon.name: "external-link"
                text: qsTr("Open in browser")
                onTriggered: Qt.openUrlExternally(entryMenu.link)
            }
            Action {
                icon.name: "search"
                text: qsTr("Only %1").arg(logPage.areaLabel(entryMenu.entry.area))
                onTriggered: logPage.showOnly(entryMenu.entry.area)
            }
            Action {
                icon.name: "eye-off"
                text: qsTr("Hide %1").arg(logPage.areaLabel(entryMenu.entry.area))
                onTriggered: logPage.hideArea(entryMenu.entry.area)
            }
        }
    }

    EmptyState {
        anchors.fill: logCard
        visible: App.logView.count === 0
        icon: logPage.total > 0 ? "search" : "file"
        title: logPage.total > 0 ? qsTr("No entries match") : qsTr("No log entries")
        hint: logPage.total > 0 ? qsTr("Clear the search, or show more levels and areas.") : ""
        actionText: logPage.total > 0 ? qsTr("Reset filters") : ""
        onActionTriggered: logPage.resetFilters()
    }

    IconButton {
        size: "large"
        anchors { right: logCard.right; bottom: logCard.bottom; margins: Ui.sp(16) }
        readonly property bool away: !logList.atYEnd && logList.count > 0
        visible: opacity > 0.01
        opacity: away ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(140) } }
        variant: "accent"
        iconName: "arrow-down-to-line"
        tip: qsTr("Jump to latest")
        onClicked: {
            logPage.clearSelection()
            logList.toEnd()
        }
    }
}
