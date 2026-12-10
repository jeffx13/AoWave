pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: historyPage
    focus: true

    property bool statsShown: false
    property var selection: []
    property string anchorLink: ""
    // the Select button turns this on with nothing picked yet; a plain click then picks
    property bool selecting: false

    onVisibleChanged: if (visible) historyPage.focusContent()
    onActiveFocusChanged: if (activeFocus) historyPage.focusContent()
    Component.onCompleted: {
        App.library.historyView.hideFinished = String(App.settings.value("history/hideFinished", false)) === "true"
        settle()
    }
    readonly property Measures.OfHistory cut: Theme.look.history
    // one show per line with its full name, or as many side by side as the theme has
    readonly property bool lines: App.settings.historyLines
    onLinesChanged: Qt.callLater(settle)
    onCutChanged: settle()
    // where each row stands within its day
    property var places: []
    property string firstDay: ""
    // how many rows a day has, where a theme draws the days
    property var sizes: ({})
    // the rows on screen stay where they are as others come, go or move above them
    property var onScreen: null
    // from the top of the list's window to that of the line a row stands in
    function lineOf(cell) { return cell.y - (cell["column"] === 0 ? 0 : historyList.rowHeight) - historyList.contentY }
    function remember() {
        if (onScreen !== null || historyList.contentY <= historyList.originY + 1) return
        onScreen = []
        for (const cell of historyList.contentItem.children) {
            const y = cell["link"] !== undefined && cell.visible ? lineOf(cell) : -1
            if (y >= room.starts && y < historyList.height) onScreen.push({ link: cell["link"], y })
        }
        Qt.callLater(keepPlace)
    }
    function keepPlace() {
        const was = onScreen, by = []
        onScreen = null
        historyList.forceLayout()
        for (const { link, y } of was) {
            const cell = historyList.itemAtIndex(rowOf(link))
            if (cell) by.push(lineOf(cell) - y)
        }
        // the median move, so a row that moved by itself does not count
        by.sort((a, b) => a - b)
        if (by.length > 0) historyList.contentY += by[Math.floor(by.length / 2)]
    }
    function settle() {
        places = App.library.historyView.places()
        // the list itself counts its rows only after this
        firstDay = places.length > 0 ? App.library.historyView.rowAt(0).day ?? "" : ""
        const found = {}
        for (let first = 0, i = 1; (cut.columns > 0 || cut.days) && i <= places.length; ++i) {
            if (i < places.length && places[i] !== 0) continue
            found[App.library.historyView.rowAt(first).day] = i - first
            first = i
        }
        sizes = found
    }

    function focusContent() {
        if (statsShown) buildStats().forceActiveFocus()
        else historyList.forceActiveFocus()
    }
    // the figures are built as the pointer comes to their switch, over several frames
    function aheadStats() {
        if (statsView.active) return
        statsView.asynchronous = true
        statsView.active = true
    }
    function buildStats(): var {
        statsView.asynchronous = false
        return statsView.made()
    }
    function showStats(shown) {
        if (shown === statsShown) return
        if (shown) buildStats()
        pageFade.turn(() => {
            const from = banner.view, head = banner.height - banner.kept
            const at = from.contentY - from.originY + banner.held
            banner.held = 0
            statsShown = shown
            if (shown) clearSelection()
            // while the switch is in sight it stands still
            const to = banner.view, kept = to.contentY - to.originY
            to.contentY = to.originY + (at < head && kept < head ? at : kept)
            Qt.callLater(focusContent)
        })
    }
    function refilter(kind, hide, change) {
        rowsFade.turn(() => {
            banner.hold(searchField.text !== "" || kind !== "" || hide ? "filtered" : "")
            change()
        })
    }

    readonly property real playWide: Math.max(...[qsTr("Play"), qsTr("Resume"), qsTr("Next episode"), qsTr("Rewatch")].map(text => playFont.advanceWidth(text))) + Ui.sp(58)
    FontMetrics { id: playFont; font.pixelSize: Ui.tp(Theme.buttonSize) }
    // the widest clock time, so the columns of all rows line up
    readonly property real timeWide: { void timeFont.font.pixelSize; return Math.ceil(Math.max(...[0, 12].map(
        add => timeFont.advanceWidth(Ui.clockText(new Date(2000, 0, 1, 10 + add, 0)))))) + 2 }
    FontMetrics { id: timeFont; font.pixelSize: Ui.tp(Theme.metadataSize) }

    function linkAt(row) { return App.library.historyView.linkAt(row) }
    function rowOf(link) {
        for (let i = 0; i < historyList.count; ++i)
            if (linkAt(i) === link) return i
        return -1
    }
    function clearSelection() {
        selection = []
        anchorLink = ""
        selecting = false
    }
    function toggleSelected(link) {
        selection = selection.indexOf(link) >= 0 ? selection.filter(picked => picked !== link) : selection.concat([link])
        anchorLink = link
        selecting = true
    }
    function selectTo(link) {
        const from = rowOf(anchorLink), to = rowOf(link)
        if (from < 0 || to < 0) return toggleSelected(link)
        const picked = selection.slice()
        for (let i = Math.min(from, to); i <= Math.max(from, to); ++i)
            if (picked.indexOf(linkAt(i)) < 0) picked.push(linkAt(i))
        selection = picked
        selecting = true
    }
    function selectAll() {
        const links = []
        for (let i = 0; i < historyList.count; ++i) links.push(linkAt(i))
        selection = links
        anchorLink = links.length > 0 ? links[links.length - 1] : ""
        selecting = true
    }

    function remove(links) { Ui.removeFromHistory(links, Ui.cardsOf(historyList, links).map(row => row.face)) }
    function removeSelected() {
        const links = selection
        clearSelection()
        remove(links)
    }
    // a filtered view clears only what it shows
    readonly property bool filtered: historyList.count !== App.library.historyModel.count
    function clearAll() {
        clearSelection()
        if (filtered) return remove(App.library.historyView.links())
        const rows = App.library.clearHistory()
        if (rows.length > 0) Ui.offerUndo(qsTr("History cleared."), () => App.library.restoreRows("history", rows))
    }
    function setHideFinished(hide) {
        App.library.historyView.hideFinished = hide
        App.settings.setValue("history/hideFinished", hide)
    }

    // r is a row of History, its delegate or rowAt for the keys
    function isWatched(r) { return r.watchState === "next" || r.watchState === "caughtUp" || r.watchState === "finished" }
    // a show with a site opens Details; a folder or a pasted video has none, so a click plays it on
    function activateRow(r) {
        if (selecting) toggleSelected(r.link)
        else if (Ui.hasDetails(r.provider)) App.openShowInfo(r.link, r.provider, r.title)
        else playRow(r)
    }
    // of the picked rows, else of this one; only a site's show has a list to mark
    function markRowsWatched(link) {
        const links = (selection.length > 0 ? selection : [link])
            .filter(one => Ui.hasDetails(App.library.historyView.rowAt(rowOf(one)).provider))
        clearSelection()
        if (links.length > 0) App.markWatched(links)
    }
    function playRow(r) {
        if (Ui.playLabel(r) !== "") clearSelection()
        Ui.playHistory(r)
    }
    function openRowMenu(r, at, fallback) {
        const menu = rowMenu.made()
        menu.row = { link: r.link, title: r.title, provider: r.provider, kind: r.kind, watchState: r.watchState }
        if (at) menu.popup(at, 0, at.height + 4)
        else menu.popup(fallback, Ui.sp(60), fallback.height / 2)
    }

    function numberOf(day) { return Math.round(Date.parse(day) / 86400000) }
    function dayLabel(day) {
        const date = new Date(day + "T00:00:00")
        const today = new Date(Ui.now)
        today.setHours(0, 0, 0, 0)
        const back = Math.round((today - date) / 86400000)
        if (back === 0) return qsTr("Today")
        if (back === 1) return qsTr("Yesterday")
        if (back > 1 && back < 7) return Qt.locale().dayName(date.getDay(), Locale.LongFormat)
        return Ui.dateText(date, date.getFullYear() === today.getFullYear() ? "dayLong" : "dayLongYear")
    }

    Connections {
        target: App.library.historyModel
        function onCountChanged() { if (App.library.historyModel.count === 0) searchField.text = "" }
    }
    Connections {
        target: App.library.historyView
        function onRowsAboutToBeInserted() { historyPage.remember() }
        function onRowsAboutToBeRemoved() { historyPage.remember() }
        function onRowsAboutToBeMoved() { historyPage.remember() }
        function onLayoutAboutToBeChanged() { historyPage.remember() }
        function onModelReset() { historyPage.clearSelection(); historyPage.settle() }
        function onRowsInserted() { historyPage.settle() }
        function onRowsRemoved() {
            historyPage.settle()
            if (historyPage.selection.length > 0)
                historyPage.selection = historyPage.selection.filter(link => historyPage.rowOf(link) >= 0)
        }
        function onRowsMoved() { historyPage.settle() }
        function onLayoutChanged() { historyPage.settle() }
        function onDataChanged() { historyPage.settle() }
        function onFilterTextChanged() { historyPage.clearSelection() }
        function onHideFinishedChanged() { historyPage.clearSelection() }
        function onKindChanged() { historyPage.clearSelection() }
    }

    PageTop {
        id: banner
        scene: historyPage.statsShown ? "statistics" : "history"
        title: qsTr("History")
        view: historyPage.statsShown && statsView.kept ? statsView.kept.view : historyList
        tall: Ui.sp(historyPage.cut.tall)
        PageTitle { text: banner.title }
        Segmented {
            onPainting: true
            x: historyPage.cut.under ? Ui.sp(Theme.look.pageTop.left) : parent.width - width - Ui.sp(historyPage.cut.side)
            anchors { bottom: parent.bottom; bottomMargin: Ui.sp(historyPage.cut.under ? -6 : historyPage.cut.foot) }
            parts: [{ key: "shows", label: qsTr("Shows"), icon: "history" }, { key: "stats", label: qsTr("Statistics"), icon: "chart" }]
            current: historyPage.statsShown ? "stats" : "shows"
            onPicked: key => historyPage.showStats(key === "stats")
            HoverHandler { onHoveredChanged: if (hovered) historyPage.aheadStats() }
        }
    }

    CrossFade { id: pageFade; of: body }

    Item {
        id: body
        anchors.fill: parent

        Later {
            id: statsView
            anchors.fill: parent
            visible: historyPage.statsShown
            StatsView {
                id: figures
                anchors.fill: parent
                pageTop: banner
                onMenuAsked: at => statsMenu.made().toggleFrom(at, 0, at.height + Ui.sp(4))
            }
        }

        Item {
            id: tools
            // not read from visible, so a page hidden under a new one keeps its layout
            readonly property bool shown: !historyPage.statsShown && App.library.historyModel.count > 0
            visible: shown
            anchors { left: parent.left; right: parent.right; leftMargin: Ui.pageMargin; rightMargin: Ui.pageMargin }
            y: banner.below + Ui.sp(14)
            z: 4
            height: shown ? toolbar.height : 0
            // the rows that lie behind the tools are out of the pointer's reach
            MouseArea { anchors { fill: parent; margins: -Ui.sp(14) } acceptedButtons: Qt.AllButtons; hoverEnabled: true }

            GridLayout {
                id: toolbar
                width: parent.width
                columns: filterRow.implicitWidth + columnSpacing + viewRow.implicitWidth <= width ? 2 : 1
                columnSpacing: Ui.sp(16)
                rowSpacing: Ui.sp(8)

                RowLayout {
                    id: filterRow
                    Layout.fillWidth: true
                    spacing: Ui.sp(8)
                    AppTextField {
                        id: searchField
                        Layout.fillWidth: true
                        Layout.minimumWidth: Ui.sp(150)
                        Layout.preferredWidth: Ui.sp(210)
                        Layout.maximumWidth: Ui.sp(320)
                        iconName: "search"
                        placeholderText: qsTr("Search history")
                        showClearButton: true
                        text: App.library.historyView.filterText
                        onTextChanged: {
                            banner.hold(text !== "" || App.library.historyView.kind !== "" || App.library.historyView.hideFinished ? "filtered" : "")
                            App.library.historyView.filterText = text
                            historyList.currentIndex = -1
                            historyList.keyboardActive = false
                        }
                        onAccepted: if (text !== "" && historyList.count > 0) historyPage.activateRow(App.library.historyView.rowAt(0))
                        Keys.onDownPressed: {
                            historyList.forceActiveFocus()
                            historyList.step(1)
                        }
                    }
                    AppComboBox {
                        readonly property var kinds: ["", "show", "video", "local"]
                        model: [qsTr("All types"), qsTr("Shows"), qsTr("Videos"), qsTr("Local files")]
                        currentIndex: Math.max(0, kinds.indexOf(App.library.historyView.kind))
                        set: currentIndex > 0
                        onActivated: index => {
                            const kind = kinds[index]
                            historyPage.refilter(kind, App.library.historyView.hideFinished, () => App.library.historyView.kind = kind)
                        }
                    }
                    Chip {
                        Layout.preferredHeight: Ui.controlHeight
                        interactive: true
                        checkable: true
                        checked: App.library.historyView.hideFinished
                        label: qsTr("Hide finished")
                        onClicked: {
                            const hide = !App.library.historyView.hideFinished
                            historyPage.refilter(App.library.historyView.kind, hide, () => historyPage.setHideFinished(hide))
                        }
                    }
                }
                RowLayout {
                    id: viewRow
                    Layout.alignment: Qt.AlignRight
                    spacing: Ui.sp(8)
                    Text {
                        Layout.rightMargin: Ui.sp(8)
                        text: historyList.count !== App.library.historyModel.count
                              ? qsTr("%1 of %2").arg(historyList.count).arg(App.library.historyModel.count)
                              : historyList.count === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(historyList.count)
                        color: Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.metadataSize)
                    }
                    IconButton {
                        size: "large"
                        iconName: historyPage.lines ? "columns-2" : "list"
                        tip: historyPage.lines ? qsTr("Side by side") : qsTr("One show per line")
                        onClicked: rowsFade.turn(() => App.settings.historyLines = !App.settings.historyLines)
                    }
                    AppButton {
                        id: selectButton
                        // one width whether it says Select or Cancel
                        Layout.preferredWidth: implicitWidth + Math.ceil(Math.max(selectWords.advanceWidth, cancelWords.advanceWidth))
                                               - Math.ceil((historyPage.selecting ? cancelWords : selectWords).advanceWidth)
                        Layout.preferredHeight: Ui.controlHeight
                        TextMetrics { id: selectWords; font: selectButton.font; text: qsTr("Select") }
                        TextMetrics { id: cancelWords; font: selectButton.font; text: qsTr("Cancel") }
                        enabled: historyList.count > 0
                        flat: true
                        iconName: "list-checks"
                        text: historyPage.selecting ? qsTr("Cancel") : qsTr("Select")
                        onClicked: historyPage.selecting ? historyPage.clearSelection() : historyPage.selecting = true
                    }
                    IconButton {
                        id: moreButton
                        size: "large"
                        iconName: "ellipsis"
                        tip: qsTr("More actions")
                        onClicked: pageMenu.made().toggleFrom(moreButton, 0, moreButton.height + Ui.sp(4))
                    }
                }
            }
        }

        PageRoom {
            id: room
            visible: !historyPage.statsShown
            starts: tools.y + tools.height + Ui.sp(2)
            view: historyList
        }

        CrossFade { id: rowsFade; of: room }

        PageKeys { id: keys; flick: historyList; covered: room.starts }

        ListView {
            id: historyList
            parent: room.still
            // side by side, only a line's first row has height, the others none
            readonly property int columns: historyPage.lines ? 1 : historyPage.cut.columns > 0 ? Math.max(1, Math.min(historyPage.cut.columns, Math.floor(width / Ui.sp(historyPage.cut.least))))
                                           : width > Ui.sp(900) ? 2 : 1
            readonly property real gap: Ui.sp(historyPage.cut.gap)
            readonly property real indent: Ui.sp(historyPage.cut.indent)
            readonly property real rowHeight: Ui.sp(historyPage.lines ? 128 : historyPage.cut.row)
            readonly property real rowWidth: (width - indent - gap * (columns - 1)) / columns
            readonly property bool cramped: rowWidth < Ui.sp(590)
            x: Ui.pageMargin
            width: historyPage.width - 2 * Ui.pageMargin
            height: historyPage.height
            displayMarginEnd: columns > 1 ? rowHeight : 0
            // far enough ahead that rows are built between steps rather than within one
            cacheBuffer: 8 * rowHeight
            bottomMargin: Ui.miniRoom
            boundsBehavior: Flickable.StopAtBounds
            header: Item { width: 1; height: banner.room + Ui.sp(14 + historyPage.cut.above) + tools.height }
            footer: Item { width: 1; height: Ui.sp(20) + selectionBar.room }
            focus: true
            model: App.library.historyView
            reuseItems: true
            Accessible.role: Accessible.List
            Accessible.name: qsTr("History")

            // holds the top while the head resizes; contentYChanged is too late, originY may move first
            property real topWas: 0
            onOriginYChanged: {
                if (contentY <= topWas + 1) contentY = originY
                topWas = originY
            }

            property bool keyboardActive: false
            currentIndex: -1
            keyNavigationEnabled: false

            function columnOf(row) { return (historyPage.places[row] ?? 0) % columns }
            // how many stand in a row's line
            function beside(row) {
                const first = row - columnOf(row)
                let all = 1
                while (all < columns && first + all < historyPage.places.length && columnOf(first + all) !== 0) ++all
                return all
            }
            function step(delta) { moveTo(currentIndex < 0 ? (delta > 0 ? 0 : count - 1) : currentIndex + delta) }
            function stepLine(by) {
                if (currentIndex < 0) return step(by)
                const column = columnOf(currentIndex)
                let first = currentIndex - column
                if (by > 0) do ++first; while (first < count && columnOf(first) !== 0)
                else if (first > 0) first -= 1 + columnOf(first - 1)
                if (first >= count || first < 0) return
                let row = first
                while (row < first + column && row + 1 < count && columnOf(row + 1) !== 0) ++row
                moveTo(row)
            }
            function moveTo(row) {
                if (count <= 0) return
                keyboardActive = true
                currentIndex = Math.max(0, Math.min(count - 1, row))
                if (!itemAtIndex(currentIndex)) positionViewAtIndex(currentIndex, ListView.Center)
                const face = faceAt(currentIndex)
                if (face) keys.keepInView(face)
            }
            function faceAt(row) { return faceOf(itemAtIndex(row)) }
            function faceOf(cell: var): Item { return cell ? cell.face : null }

            ScrollBar.vertical: AppScrollBar {
                parent: historyPage
                visible: historyList.count > 0 && !historyPage.statsShown
                x: historyPage.width - width - Ui.sp(6)
                y: Ui.barHeight
                height: historyPage.height - y
            }

            section.property: "day"
            section.criteria: ViewSection.FullString
            section.delegate: Item {
                id: dayHead
                required property string section
                readonly property bool first: section === historyPage.firstDay
                width: historyList.width
                height: Ui.sp(historyPage.cut.day || (historyPage.lines ? 52 : 0))
                readonly property string text: historyPage.dayLabel(section)
                readonly property int number: historyPage.numberOf(section)
                readonly property int lines: Math.ceil((historyPage.sizes[section] ?? 1) / historyList.columns)
                Loader {
                    active: !dayLook.active
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Ui.sp(6) }
                    sourceComponent: Heading { text: dayHead.text }
                }
                // a theme that writes the days beside its panels has no place for them in a line
                Loader { id: dayLook; anchors.fill: parent; active: historyPage.cut.days && !(historyPage.lines && historyPage.cut.columns > 0); sourceComponent: Skinned { part: "Day"; control: dayHead } }
            }
            Loader {
                parent: historyList.contentItem
                z: -1
                active: historyPage.cut.indent > 0 && historyList.count > 0
                y: historyList.originY + (historyList.headerItem?.height ?? 0)
                width: historyList.indent
                height: Math.max(0, historyList.contentHeight - (historyList.headerItem?.height ?? 0) - (historyList.footerItem?.height ?? 0))
                sourceComponent: Skinned { id: past; part: "Past"; control: past }
            }

            Keys.onPressed: event => {
                const ctrl = event.modifiers & Qt.ControlModifier
                const shift = event.modifiers & Qt.ShiftModifier
                const page = Math.max(1, Math.floor((height - room.starts) / rowHeight))
                const row = currentIndex >= 0 ? App.library.historyView.rowAt(currentIndex) : null
                const pages = by => { for (let i = 0; i < page; ++i) historyList.stepLine(by) }
                if (App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers)) === "toggleWatched" && row) {
                    if (!event.isAutoRepeat) historyPage.markRowsWatched(row.link)
                }
                else if (event.key === Qt.Key_Down) historyList.stepLine(1)
                else if (event.key === Qt.Key_Up && currentIndex <= 0 && tools.visible) searchField.forceActiveFocus()
                else if (event.key === Qt.Key_Up) historyList.stepLine(-1)
                else if (event.key === Qt.Key_Right) historyList.step(1)
                else if (event.key === Qt.Key_Left) historyList.step(-1)
                else if (event.key === Qt.Key_PageDown) pages(1)
                else if (event.key === Qt.Key_PageUp) pages(-1)
                else if (event.key === Qt.Key_Home) historyList.moveTo(0)
                else if (event.key === Qt.Key_End) historyList.moveTo(count - 1)
                else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && row && !event.isAutoRepeat)
                    shift ? historyPage.playRow(row) : historyPage.activateRow(row)
                else if (event.key === Qt.Key_Space && row && !event.isAutoRepeat) historyPage.toggleSelected(row.link)
                else if (event.key === Qt.Key_Delete && !event.isAutoRepeat && historyPage.selection.length > 0) historyPage.removeSelected()
                else if (event.key === Qt.Key_Delete && !event.isAutoRepeat && row) historyPage.remove([row.link])
                else if (Ui.isMenuKey(event) && row) historyPage.openRowMenu(row, null, historyList.faceAt(currentIndex))
                else if (ctrl && event.key === Qt.Key_A) historyPage.selectAll()
                else if (event.key === Qt.Key_Escape && historyPage.selecting) historyPage.clearSelection()
                else if (event.key === Qt.Key_Slash || (ctrl && event.key === Qt.Key_F)) searchField.forceActiveFocus()
                else if (event.key !== Qt.Key_Delete && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter
                         && event.key !== Qt.Key_Space) return
                event.accepted = true
            }

            delegate: Item {
                id: row
                required property int index
                required property string link
                required property string title
                required property string cover
                required property real episode
                required property int season
                required property int total
                required property string provider
                required property string episodeTitle
                required property real playedAt
                required property bool titled
                required property real aired
                required property real episodeProgress
                required property real duration
                required property string watchState
                required property string kind
                required property int libraryType
                required property string day
                required property string still

                // a theme with columns of its own draws the whole row, over the width of its line
                readonly property bool drawn: historyPage.cut.columns > 0 && !historyPage.lines
                readonly property int beside: historyList.beside(index)
                readonly property int line: Math.floor((historyPage.places[index] ?? 0) / historyList.columns)
                readonly property bool first: index === 0
                readonly property bool selecting: historyPage.selecting
                readonly property Item face: (drawn ? whole.skin?.room ?? whole : plain.item as Item) ?? row
                readonly property int column: historyList.columnOf(index)
                width: historyList.width
                height: column === 0 ? historyList.rowHeight : 0
                opacity: Ui.returning.includes(link) ? 0 : 1

                readonly property bool selected: historyPage.selection.indexOf(link) >= 0
                readonly property bool keyed: historyList.keyboardActive && historyList.currentIndex === index && historyList.activeFocus
                readonly property bool watched: historyPage.isWatched(row)
                readonly property string playLabel: Ui.playLabel(row)

                Accessible.role: Accessible.ListItem
                Accessible.name: [title, Ui.episodeLine(row), Ui.stateLine(row)].filter(part => part !== "").join(", ")
                Accessible.selected: selected

                function take(mouse) {
                    historyList.forceActiveFocus()
                    historyList.keyboardActive = false
                    if (mouse.button === Qt.RightButton) return historyPage.openRowMenu(row, null, face)
                    if (mouse.button === Qt.MiddleButton) return App.queueCard(link, row.provider, row.title, row.cover)
                    historyList.currentIndex = index
                    if (mouse.modifiers & Qt.ShiftModifier) historyPage.selectTo(link)
                    else if (mouse.modifiers & Qt.ControlModifier) historyPage.toggleSelected(link)
                    else historyPage.activateRow(row)
                }
                function play() { historyPage.playRow(row) }
                function remove() { historyPage.remove([link]) }
                function openMenu(at) { historyPage.openRowMenu(row, at, face) }

                Skinned {
                    id: whole
                    active: row.drawn
                    y: row.column === 0 ? 0 : -historyList.rowHeight
                    width: row.width
                    height: Ui.sp(historyPage.cut.face)
                    part: "PastRow"
                    control: row
                }
                Loader {
                    id: plain
                    active: !row.drawn
                    x: historyList.indent + row.column * (historyList.rowWidth + historyList.gap)
                    y: row.column === 0 ? Ui.sp(4) : Ui.sp(4) - historyList.rowHeight
                    width: historyList.rowWidth
                    height: Ui.sp(historyPage.lines ? 118 : historyPage.cut.face)
                    sourceComponent: ShowRow {
                        id: back
                        Place.slip: historyPage.cut.slip
                        wide: historyPage.lines
                        readonly property bool roomy: wide && width > Ui.sp(860)
                        readonly property bool tight: width < Ui.sp(660)
                        facts: roomy ? Ui.episodeParts(row).concat(Ui.stateLine(row)).filter(part => part !== "") : []
                        title: row.title
                        cover: row.cover
                        libraryType: row.libraryType
                        missing: Ui.siteGone(row)
                        line: roomy ? "" : [Ui.episodeLine(row), Ui.stateLine(row)].filter(part => part !== "").join(" · ")
                        progress: missing || row.watchState === "notStarted" ? -1 : row.watched ? 1 : row.episodeProgress
                        stub: row.titled || row.episode < 0 ? ({ video: "play", local: "file" })[row.kind] ?? "video" : String(row.episode)
                        sheet: historyPage.numberOf(row.day)
                        seen: row.watched
                        whole: row.watched && row.total > 0 && row.episode >= row.total
                        selecting: historyPage.selecting
                        selected: row.selected
                        keyed: row.keyed
                        onTicked: historyPage.toggleSelected(row.link)
                        onClicked: mouse => row.take(mouse)

                        Text {
                            id: playedText
                            visible: !back.tight
                            Layout.rightMargin: Ui.sp(10)
                            Layout.preferredWidth: historyPage.timeWide
                            horizontalAlignment: Text.AlignRight
                            text: row.playedAt > 0 ? Ui.clockText(new Date(row.playedAt * 1000)) : ""
                            color: back.pal.sub
                            font.pixelSize: Ui.tp(Theme.metadataSize)
                            HoverHandler { id: playedHover }
                            Loader {
                                active: playedHover.hovered && row.playedAt > 0
                                sourceComponent: AppToolTip {
                                    parent: playedText
                                    text: qsTr("Played %1").arg(new Date(row.playedAt * 1000).toLocaleString(Qt.locale(), Locale.LongFormat))
                                    visible: true
                                }
                            }
                        }
                        AppButton {
                            visible: row.playLabel !== ""
                            focusPolicy: Qt.NoFocus
                            // on a line of days only the newest day calls
                            secondary: row.watchState !== "resume" || (historyPage.cut.days && row.day !== historyPage.firstDay)
                            iconName: row.watchState === "next" ? "skip-forward" : "play"
                            text: row.playLabel
                            wordless: historyList.cramped
                            // one width in every row, so the bars beside them end together
                            Layout.minimumWidth: historyList.cramped ? Ui.sp(52) : Math.max(Ui.sp(historyPage.cut.button), historyPage.playWide)
                            onClicked: {
                                back.taken()
                                row.play()
                            }
                        }
                        Item {
                            visible: row.playLabel === ""
                            Layout.preferredWidth: historyList.cramped ? Ui.sp(52) : Math.max(Ui.sp(historyPage.cut.button), historyPage.playWide)
                        }
                        IconButton {
                            focusPolicy: Qt.NoFocus
                            iconName: "trash-2"
                            destructive: true
                            tip: qsTr("Remove from History")
                            accessibleName: qsTr("Remove %1 from History").arg(row.title)
                            onClicked: row.remove()
                        }
                        IconButton {
                            id: rowMore
                            focusPolicy: Qt.NoFocus
                            iconName: "ellipsis"
                            tip: qsTr("More actions")
                            accessibleName: qsTr("More actions for %1").arg(row.title)
                            onClicked: row.openMenu(rowMore)
                        }
                    }
                }
            }
        }

        EmptyState {
            parent: room.still
            // over the empty list, which would take the clicks
            z: 1
            y: tools.shown ? tools.y + tools.height + Ui.sp(14) : Math.max(banner.height, room.starts)
            width: historyPage.width
            height: historyPage.height - y
            visible: !historyPage.statsShown && historyList.count === 0
            readonly property bool filtered: App.library.historyModel.count > 0
            scene: filtered ? "found" : "history"
            title: searchField.text.trim() !== "" && filtered ? qsTr("No results for “%1”").arg(searchField.text.trim())
                 : !filtered ? App.settings.keepHistory ? qsTr("No history yet") : qsTr("History is off")
                 : App.library.historyView.hideFinished ? qsTr("No unfinished shows")
                 : ({ show: qsTr("No shows"), video: qsTr("No videos"), local: qsTr("No local files") })[App.library.historyView.kind] ?? ""
            hint: filtered || !App.settings.keepHistory ? "" : qsTr("Episodes you play appear here.")
            actionText: filtered ? qsTr("Show all") : App.settings.keepHistory ? "" : qsTr("Turn on")
            onActionTriggered: {
                if (!filtered) { App.settings.keepHistory = true; return }
                rowsFade.turn(() => {
                    searchField.text = ""
                    historyPage.setHideFinished(false)
                    App.library.historyView.kind = ""
                    banner.hold("")
                })
            }
        }

        SelectionBar {
            id: selectionBar
            visible: historyPage.selecting && !historyPage.statsShown
            tools: tools
            count: historyPage.selection.length
            hint: qsTr("Pick shows")
            onDropped: historyPage.clearSelection()
            AppButton {
                flat: true
                iconName: "list-checks"
                text: qsTr("Select all")
                onClicked: historyPage.selectAll()
            }
            Item { Layout.fillWidth: true }
            AppButton {
                flat: Theme.look.selection.flat
                destructive: flat
                compact: true
                fontSize: Theme.bodySize
                enabled: historyPage.selection.length > 0
                iconName: "trash-2"
                text: qsTr("Remove")
                onClicked: historyPage.removeSelected()
            }
        }
    }

    Later {
        id: rowMenu
        anchors.fill: parent
        HistoryMenu {
            id: rowActions
            remove: link => historyPage.remove([link])
            onPlayed: historyPage.clearSelection()
        }
    }

    Later {
        id: pageMenu
        anchors.fill: parent
        AppMenu {
            id: pageActions
            modal: true

            AppMenu {
                id: limitMenu
                title: qsTr("History keeps")
                iconName: "history"
                Instantiator {
                    model: Ui.historyLimits
                    delegate: Action {
                        required property int modelData
                        icon.name: App.library.historyLimit === modelData ? "check" : ""
                        text: Ui.historyLimitText(modelData)
                    }
                    onObjectAdded: (i, obj) => {
                        obj.triggered.connect(() => Ui.setHistoryLimit(obj.modelData))
                        limitMenu.insertAction(i, obj)
                    }
                    onObjectRemoved: (i, obj) => limitMenu.removeAction(obj)
                }
            }
            Action {
                property bool destructive: true
                property bool shown: historyList.count > 0
                icon.name: "trash-2"
                text: historyPage.filtered ? qsTr("Remove %1 shown").arg(historyList.count) : qsTr("Clear history")
                onTriggered: historyPage.clearAll()
            }
        }
    }

    Later {
        id: statsMenu
        anchors.fill: parent
        AppMenu {
            id: statsActions
            modal: true
            Action {
                property bool destructive: true
                icon.name: "trash-2"
                text: qsTr("Clear stats")
                onTriggered: statsView.kept.clearStats()
            }
        }
    }
}
