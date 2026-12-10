pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: explorerPage
    focus: true
    // a Tab stop of its own, so Tab goes on to the search bar and Shift+Tab comes back to the grid
    activeFocusOnTab: true

    property string mode: "browse"  // a sort, "search", or "uploader" for an uploader's videos
    property string searchedFor: ""
    property string uploaderName: ""
    property string modeBeforeUploader: "browse"
    readonly property var sortOption: App.providers.sorts.find(option => option.value === App.providers.sort) ?? null
    // what the cards show beside a cover: the sorted figure, else a video's plays
    readonly property string figure: mode === "browse" && sortOption ? (sortOption.figure ?? "") : ""
    readonly property var sortKeys: ({ latest: "sortLatest", popular: "sortPopular", rated: "sortRated", added: "sortAdded" })

    component ToolbarButton: AppButton {
        fontSize: Theme.bodySize
        radius: 10
        Layout.fillHeight: true
        leftPadding: 16
        rightPadding: 16
    }

    component ToolbarComboBox: AppComboBox {
        fontSize: Theme.bodySize
        Layout.fillHeight: true
    }

    // remember: false for a search the app makes, which stays out of the search history
    function search(remember = true) {
        let q = searchTextField.text.trim()
        if (q.length > 0 && remember) {
            historyPopup.release(q)
            App.settings.prependToHistory("search/history", q)
        }
        historyPopup.close()
        explorerPage.forceActiveFocus()
        searchedFor = q
        if (q.length > 0) { mode = "search"; App.search(q, Ui.explorerFilters) }
        else browse("")
    }
    // the user's own Search, where the search on screen asked again fetches anew
    function submit() {
        const q = searchTextField.text.trim()
        if (q.length === 0 || mode !== "search" || q !== searchedFor) { search(); return }
        historyPopup.close()
        explorerPage.forceActiveFocus()
        App.explorer.reload()
    }
    // "" browses the sort last picked on this site and type; the sort on screen picked again fetches anew
    function browse(sort) {
        explorerPage.forceActiveFocus()
        if (mode === "browse" && sort !== "" && sort === App.providers.sort) { App.explorer.reload(); return }
        mode = "browse"
        App.browse(sort, Ui.explorerFilters)
    }
    function browseSort(sort) {
        if (App.providers.sorts.some(option => option.value === sort)) browse(sort)
    }
    function applyPendingSearch() {
        const query = Ui.pendingSearch
        if (query === "") return
        Ui.pendingSearch = ""
        searchTextField.text = query
        search(false)
    }
    // at: the card, when a key opened the menu
    function openCardMenu(index, title, at) {
        const link = App.explorer.linkAt(index)
        contextMenu.index = index
        contextMenu.libraryType = App.library.libraryTypeOf(link)
        contextMenu.link = link
        contextMenu.showTitle = title
        contextMenu.pageUrl = App.showUrl(index, false)
        if (at) contextMenu.popup(at, at.width / 2, at.height / 2)
        else contextMenu.popup()
    }
    function rerun() {
        if (mode === "uploader") mode = modeBeforeUploader
        if (mode === "search" && searchTextField.text.trim().length > 0) search(false)
        else browse("")
    }
    function showUploader(id, name) {
        explorerPage.forceActiveFocus()
        if (mode !== "uploader") modeBeforeUploader = mode
        uploaderName = name
        mode = "uploader"
        App.browse("", { uploader: id, uploaderName: name })
    }

    // the site's filters that apply where Explore is: the sort browsed, or a search the site filters
    readonly property var groups: App.providers.filterGroups.filter(group => {
        if (mode === "uploader") return false
        // a group for one of another group's choices, as Popular's Issue is for its Weekly picks
        if (group.when && Object.keys(group.when).some(key => (Ui.explorerFilters[key] ?? "") !== group.when[key]))
            return false
        if (group.sorts) return group.sorts.includes(mode === "search" ? "search" : App.providers.sort)
        return mode !== "search" || App.providers.filtersSearch
    })
    readonly property bool filtered: groups.some(group => (Ui.explorerFilters[group.key] ?? "") !== "")
    readonly property bool filtersIgnored: mode === "search" && !App.providers.filtersSearch
                                           && Object.keys(Ui.explorerFilters).length > 0

    // a set value in words: a choice's label, a minimum or a day range
    function valueLabel(group, value) {
        const option = (group.options ?? []).find(option => option.value === value)
        if (group.kind === "min") return "≥ " + (option ? option.label : App.explorer.viewsText(Number(value)))
        if (option) return option.label
        if (group.kind === "range") {
            const ends = value.split(",")
            return (ends[0] || "…") + " – " + (ends[1] || "…")
        }
        return value
    }
    function setFilter(key, value) {
        const next = Object.assign({}, Ui.explorerFilters)
        if (value) next[key] = value
        else delete next[key]
        // a choice the group depended on is gone, and its value with it
        for (const group of App.providers.filterGroups)
            if (group.when && group.when[key] !== undefined && group.when[key] !== value) delete next[group.key]
        applyFilters(next)
    }
    function applyFilters(filters) {
        Ui.setExplorerFilters(filters)
        if (mode === "uploader") return
        // a filter refines the search on screen, not text typed since
        if (mode === "search" && searchedFor !== "") App.search(searchedFor, filters)
        else browse("")
    }
    function focusFilters() {
        const first = filterRepeater.count > 0 ? filterRepeater.itemAt(0) : null
        if (first) first.forceActiveFocus(Qt.TabFocusReason)
    }
    function applyPendingGenre() {
        const pending = Ui.pendingGenre
        if (!pending) return
        const index = App.providers.indexOf(pending.provider)
        if (index >= 0 && index !== App.providers.currentIndex) { App.providers.currentIndex = index; return }
        if (index >= 0 && !App.providers.filterGroupsReady) return
        Ui.pendingGenre = null
        if (pending.uploader) {
            if (index >= 0) showUploader(pending.uploader, pending.uploaderName)
            return
        }
        const option = index >= 0 ? Ui.genreOption(App.providers.filterGroups, pending.genre) : null
        if (!option) {
            searchTextField.text = pending.genre
            search(false)
            return
        }
        if (mode !== "browse") mode = "browse"
        setFilter("genre", Ui.explorerFilters.genre === option.value ? "" : option.value)
    }
    // later: a provider switch clears the filters in a handler that runs after
    Connections {
        target: Ui
        function onPendingGenreChanged() { Qt.callLater(explorerPage.applyPendingGenre) }
        function onPendingSearchChanged() { explorerPage.applyPendingSearch() }
    }
    Connections {
        target: App.providers
        function onFilterGroupsChanged() { Qt.callLater(explorerPage.applyPendingGenre) }
    }
    // one count for every card, so a library change re-reads each card's type once
    property int libraryRevision: 0
    Connections {
        target: App.library
        function onLibraryChanged() { explorerPage.libraryRevision++ }
        function onModelReset() { explorerPage.libraryRevision++ }
    }
    Component.onCompleted: {
        Qt.callLater(applyPendingGenre)
        Qt.callLater(applyPendingSearch)
    }

    HoverHandler {
        cursorShape: Qt.ArrowCursor
    }

    Component.onDestruction: {
        Ui.lastSearch = searchTextField.text
        Ui.explorerLastContentY = gridView.contentY
    }

    AppPopup {
        id: historyPopup
        parent: Overlay.overlay
        modal: false
        padding: 6
        margins: 0

        property var stored: []
        property var pendingRemoval: []
        property bool filtering: false
        readonly property string typed: searchTextField.text.trim().toLowerCase()
        readonly property var historyItems: stored.filter(item => !pendingRemoval.includes(item)
                                                          && (!filtering || (item.toLowerCase().includes(typed)
                                                                             && item.toLowerCase() !== typed)))

        function reload() { stored = App.settings.history("search/history") }
        function sync() {
            historyList.currentIndex = -1
            if (!searchTextField.activeFocus || historyItems.length === 0) {
                close()
                return
            }
            const p = searchTextField.mapToItem(Overlay.overlay, 0, searchTextField.height)
            x = p.x
            y = p.y + 4
            width = searchTextField.width
            open()
        }
        function step(delta) {
            if (!visible) return
            historyList.currentIndex = Math.max(-1, Math.min(historyItems.length - 1, historyList.currentIndex + delta))
            historyList.positionViewAtIndex(Math.max(0, historyList.currentIndex), ListView.Contain)
        }
        function pick(query) {
            searchTextField.text = query
            close()
            explorerPage.search()
        }
        function release(query) { pendingRemoval = pendingRemoval.filter(item => item !== query) }
        function removeEntry(query) {
            App.settings.removeFromHistory("search/history", query)
            reload()
            searchTextField.forceActiveFocus()
            if (historyItems.length === 0) close()
        }
        function clearAll() {
            const all = stored.slice()
            pendingRemoval = all
            close()
            Ui.offerUndo(qsTr("Search history cleared."), () => { pendingRemoval = [] },
                         () => {
                             for (const item of all)
                                 if (pendingRemoval.includes(item)) App.settings.removeFromHistory("search/history", item)
                             // a later clear waits on its own toast
                             pendingRemoval = pendingRemoval.filter(item => !all.includes(item))
                             reload()
                         })
        }

        contentItem: Column {
            spacing: 0

            ListView {
                id: historyList
                model: historyPopup.historyItems
                width: parent.width
                height: implicitHeight
                implicitHeight: Math.min(count * (rowHeight + spacing), 320)
                readonly property int rowHeight: Ui.controlHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                currentIndex: -1

                delegate: Rectangle {
                    id: historyRow
                    required property string modelData
                    width: historyList.width
                    height: historyList.rowHeight
                    radius: 8
                    color: rowHover.hovered || historyRow.ListView.isCurrentItem ? Theme.hoverFill : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.dur(80) } }

                    HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: historyPopup.pick(historyRow.modelData) }

                    AppIcon {
                        id: histIcon
                        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        name: "search"
                        size: 16
                        color: Theme.textMuted
                    }
                    Text {
                        anchors {
                            left: histIcon.right; leftMargin: 10
                            right: histClear.left; rightMargin: 8
                            verticalCenter: parent.verticalCenter
                        }
                        text: historyRow.modelData
                        color: Theme.textSecondary
                        font.pixelSize: Ui.sp(Theme.compactSize)
                        elide: Text.ElideRight
                    }
                    IconButton {
                        id: histClear
                        size: "small"
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        iconName: "x"
                        destructive: true
                        tip: qsTr("Remove")
                        onClicked: historyPopup.removeEntry(historyRow.modelData)
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: Theme.border
                visible: historyPopup.historyItems.length > 0
            }

            AbstractButton {
                id: clearAllBtn
                width: parent.width
                height: historyList.rowHeight
                focusPolicy: Qt.NoFocus

                background: Rectangle {
                    radius: 8
                    color: clearAllBtn.hovered ? Theme.hoverFill : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.dur(80) } }
                }

                contentItem: Text {
                    text: qsTr("Clear history")
                    color: clearAllBtn.hovered ? Theme.textDanger : Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.metadataSize)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    Behavior on color { ColorAnimation { duration: Theme.dur(80) } }
                }

                onClicked: historyPopup.clearAll()
            }
        }
    }

    Card {
        id: searchBarCard
        height: Ui.toolbarHeight
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            topMargin: 10
            leftMargin: 8
            rightMargin: 8
        }

        RowLayout {
            anchors {
                fill: parent
                margins: 6
            }
            spacing: 6

            AppTextField {
                id: searchTextField
                color: Theme.textPrimary
                placeholderText: qsTr("Search %1").arg(providerComboBox.currentText)
                placeholderTextColor: Theme.textMuted
                text: Ui.lastSearch
                fontSize: Theme.bodySize
                showClearButton: true
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: 5
                Layout.minimumWidth: Ui.sp(120)
                onAccepted: {
                    if (historyPopup.visible && historyList.currentIndex >= 0)
                        historyPopup.pick(historyPopup.historyItems[historyList.currentIndex])
                    else
                        explorerPage.submit()
                }
                onTextEdited: {
                    historyPopup.filtering = true
                    historyPopup.sync()
                }
                Keys.onDownPressed: historyPopup.step(1)
                Keys.onUpPressed: historyPopup.step(-1)
                onActiveFocusChanged: {
                    if (activeFocus) {
                        historyPopup.filtering = false
                        historyPopup.reload()
                        historyPopup.sync()
                    } else {
                        // deferred: a click on the popup blurs the field
                        Qt.callLater(function() {
                            if (!searchTextField.activeFocus) historyPopup.close()
                        })
                    }
                }
            }

            ToolbarButton {
                text: qsTr("Search")
                backgroundDefaultColor: explorerPage.mode === "search" ? Theme.accent : Theme.surfaceAlt
                Accessible.checkable: true
                Accessible.checked: explorerPage.mode === "search"
                onClicked: explorerPage.submit()
            }

            ToolbarButton {
                id: sortButton
                visible: App.providers.sorts.length > 0
                text: explorerPage.sortOption ? explorerPage.sortOption.label : qsTr("Sort")
                rightPadding: 38
                backgroundDefaultColor: explorerPage.mode === "browse" ? Theme.accent : Theme.surfaceAlt
                Accessible.name: qsTr("Sort: %1").arg(explorerPage.sortOption ? explorerPage.sortOption.label : "")
                Accessible.checkable: true
                Accessible.checked: explorerPage.mode === "browse"
                onClicked: sortMenu.toggleFrom(sortButton, 0, sortButton.height + 4)
                AppToolTip { visible: sortButton.hovered && !sortMenu.visible; text: Ui.tipWithKey(qsTr("Sort"), "sortMenu") }
                AppIcon {
                    anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                    name: "chevron-down"
                    size: 14
                    color: sortButton.contentItemTextColor
                }

                AppMenu {
                    id: sortMenu
                    Instantiator {
                        model: App.providers.sorts
                        delegate: Action {
                            id: sortAction
                            required property var modelData
                            text: sortAction.modelData.label
                            icon.name: explorerPage.mode === "browse" && sortAction.modelData.value === App.providers.sort ? "check" : ""
                            property string hint: Ui.keyFor(explorerPage.sortKeys[sortAction.modelData.value] ?? "")
                        }
                        onObjectAdded: (i, obj) => {
                            obj.triggered.connect(() => explorerPage.browse(obj.modelData.value))
                            sortMenu.insertAction(i, obj)
                        }
                        onObjectRemoved: (i, obj) => sortMenu.removeAction(obj)
                    }
                }
            }

            ToolbarComboBox {
                id: providerComboBox
                textRole: "text"
                model: App.providers
                currentIndex: App.providers.currentIndex
                onActivated: (index) => { App.providers.currentIndex = index; explorerPage.rerun() }
            }

            ToolbarComboBox {
                model: App.providers.showTypes
                currentIndex: App.providers.currentTypeIndex
                currentIndexColor: Qt.alpha(Theme.accent, 0.25)
                // its widest type, so "Documentaries" is never cut
                Layout.minimumWidth: implicitWidth
                onActivated: (index) => { App.providers.currentTypeIndex = index; explorerPage.rerun() }
            }
        }
    }

    Flow {
        id: filterRow
        visible: filterRepeater.count > 0 || explorerPage.mode === "uploader" || explorerPage.filtersIgnored
        height: visible ? implicitHeight : 0
        anchors { top: searchBarCard.bottom; left: parent.left; right: parent.right
                  topMargin: visible ? 8 : 0; leftMargin: 14; rightMargin: 14 }
        spacing: 8

        Chip {
            id: uploaderChip
            visible: explorerPage.mode === "uploader"
            height: Ui.sp(34)
            label: qsTr("Videos by %1").arg(explorerPage.uploaderName)
            interactive: true
            checked: true
            removable: true
            onClicked: explorerPage.rerun()
            onRemoved: explorerPage.rerun()
        }

        Repeater {
            id: filterRepeater
            model: explorerPage.groups
            delegate: Chip {
                id: filterChip
                required property var modelData
                required property int index
                readonly property string key: modelData.key
                readonly property string kind: modelData.kind ?? ""
                readonly property string value: Ui.explorerFilters[key] ?? ""
                readonly property var options: modelData.options ?? []
                readonly property string caption: value ? Ui.labelled(modelData.label, explorerPage.valueLabel(modelData, value))
                                                        : modelData.label
                // the label sits in its own row so the chevron or clear icon can trail it
                implicitWidth: chipRow.implicitWidth + Ui.sp(22)
                height: Ui.sp(34)
                interactive: true
                checked: value !== ""
                onClicked: optionsPopup.toggle()

                Keys.onDeletePressed: if (filterChip.value) explorerPage.setFilter(filterChip.key, "")
                Keys.onPressed: (event) => {
                    if (event.key !== Qt.Key_Backspace || !filterChip.value) return
                    event.accepted = true
                    explorerPage.setFilter(filterChip.key, "")
                }
                Accessible.name: caption
                Accessible.onPressAction: optionsPopup.toggle()
                AppToolTip {
                    visible: filterChip.index === 0 && filterChip.hovered && !optionsPopup.visible
                    text: Ui.tipWithKey(qsTr("Filters"), "filters")
                }

                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: filterChip.caption
                        color: filterChip.ink
                        font.pixelSize: Ui.sp(Theme.metadataSize)
                        font.weight: Font.Medium
                    }
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: filterChip.value ? "x" : "chevron-down"
                        size: 14
                        color: filterChip.ink
                    }
                }

                MouseArea {
                    visible: filterChip.value !== ""
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                    width: 30
                    cursorShape: Qt.PointingHandCursor
                    onClicked: explorerPage.setFilter(filterChip.key, "")
                }

                AppPopup {
                    id: optionsPopup
                    toggledByParent: true
                    focus: true
                    y: filterChip.height + 6
                    readonly property real widest: Math.min(560, explorerPage.width - 32)
                    // options that fit on one line get a popup their size; a typed minimum or range needs the room
                    width: filterChip.kind === "min" || filterChip.kind === "range" || optionFlow.natural <= 0 ? widest
                           : Math.min(widest, Math.max(Ui.sp(200), optionFlow.natural + 2 * padding + 1))
                    margins: Ui.sp(8)
                    padding: 10
                    readonly property string typed: optionSearch.text.trim().toLowerCase()
                    function pick(value) {
                        close()
                        explorerPage.setFilter(filterChip.key, value)
                    }
                    onAboutToShow: {
                        optionSearch.text = ""
                        const ends = filterChip.kind === "range" && filterChip.value.includes(",") ? filterChip.value.split(",") : ["", ""]
                        fromField.date = ends[0]
                        toField.date = ends[1]
                        typedMinimum.text = ""
                    }

                    contentItem: ColumnLayout {
                        spacing: 8

                        AppTextField {
                            id: optionSearch
                            visible: filterChip.options.length > 24
                            Layout.fillWidth: true
                            placeholderText: qsTr("Search")
                            showClearButton: true
                        }

                        Flickable {
                            id: optionScroll
                            readonly property real tallest: 340
                            Layout.fillWidth: true
                            implicitHeight: Math.min(optionFlow.implicitHeight, tallest)
                            contentHeight: optionFlow.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: AppScrollBar {}

                            // each full row stretched edge to edge, the last one as it falls: ragged rows left gaps
                            Flow {
                                id: optionFlow
                                width: parent.width - gutter
                                spacing: 6
                                // the chips in one line, what each full row's chips grow by, and room for the scroll bar
                                property real natural: 0
                                property var extras: []
                                property real gutter: 0
                                function rowsIn(widths, room) {
                                    const grown = widths.map(() => 0)
                                    let start = 0
                                    let used = 0
                                    let rows = widths.length > 0 ? 1 : 0
                                    for (let i = 0; i < widths.length; ++i) {
                                        if (i > start && used + spacing + widths[i] > room) {
                                            const each = Math.floor((room - used) / (i - start))
                                            for (let j = start; j < i; ++j) grown[j] = each
                                            start = i
                                            used = widths[i]
                                            ++rows
                                        } else {
                                            used += (i > start ? spacing : 0) + widths[i]
                                        }
                                    }
                                    return { grown: grown, rows: rows }
                                }
                                // from the chips' sizes alone, so the scroll bar's room is right before the first layout
                                function justify() {
                                    // closed, it keeps the size it had, so it opens at that size
                                    if (!optionsPopup.visible) return
                                    const widths = []
                                    let chipHeight = 0
                                    for (let i = 0; i < optionRepeater.count; ++i) {
                                        const item = optionRepeater.itemAt(i)
                                        widths.push(item ? item.implicitWidth : 0)
                                        chipHeight = Math.max(chipHeight, item ? item.implicitHeight : 0)
                                    }
                                    let fit = rowsIn(widths, parent.width)
                                    const scrolls = fit.rows * (chipHeight + spacing) - spacing > optionScroll.tallest
                                    if (scrolls) fit = rowsIn(widths, parent.width - 12)
                                    natural = widths.reduce((sum, w) => sum + w, 0) + spacing * Math.max(0, widths.length - 1)
                                    gutter = scrolls ? 12 : 0
                                    extras = fit.grown
                                }
                                onWidthChanged: Qt.callLater(justify)
                                Repeater {
                                    id: optionRepeater
                                    // built while open: a list of issues runs to hundreds
                                    model: !optionsPopup.visible ? []
                                         : [{ value: "", label: filterChip.modelData.none ?? qsTr("Any") }].concat(
                                               filterChip.options.filter(option => optionsPopup.typed === ""
                                                   || String(option.label).toLowerCase().includes(optionsPopup.typed)))
                                    onItemAdded: Qt.callLater(optionFlow.justify)
                                    onItemRemoved: Qt.callLater(optionFlow.justify)
                                    delegate: Chip {
                                        id: optionPill
                                        required property var modelData
                                        required property int index
                                        width: implicitWidth + (optionFlow.extras[index] ?? 0)
                                        // its label row is measured a layout pass after it is made
                                        onImplicitWidthChanged: Qt.callLater(optionFlow.justify)
                                        label: modelData.label
                                        interactive: true
                                        checked: modelData.value === filterChip.value
                                        checkable: true
                                        onClicked: optionsPopup.pick(optionPill.modelData.value)
                                    }
                                }
                            }
                        }

                        // a minimum typed as the site writes it: 1.5万, 300k, 2m, 1亿
                        RowLayout {
                            visible: filterChip.kind === "min"
                            Layout.fillWidth: true
                            AppTextField {
                                id: typedMinimum
                                Layout.fillWidth: true
                                placeholderText: qsTr("At least, as 1.5万, 300k or 2m")
                                onAccepted: {
                                    const count = App.explorer.parseCount(text)
                                    if (count > 0) optionsPopup.pick(String(count))
                                }
                            }
                            AppButton {
                                text: qsTr("Apply")
                                compact: true
                                enabled: App.explorer.parseCount(typedMinimum.text) > 0
                                onClicked: optionsPopup.pick(String(App.explorer.parseCount(typedMinimum.text)))
                            }
                        }

                        RowLayout {
                            visible: filterChip.kind === "range"
                            Layout.fillWidth: true
                            DateField { id: fromField; Layout.fillWidth: true; placeholderText: qsTr("From"); onEdited: (value) => fromField.date = value }
                            Text { text: "–"; color: Theme.textMuted; font.pixelSize: Ui.sp(Theme.bodySize) }
                            DateField { id: toField; Layout.fillWidth: true; placeholderText: qsTr("To"); onEdited: (value) => toField.date = value }
                            AppButton {
                                text: qsTr("Apply")
                                compact: true
                                readonly property bool whole: /^(\d{4}-\d{2}-\d{2})?$/.test(fromField.date) && /^(\d{4}-\d{2}-\d{2})?$/.test(toField.date)
                                enabled: whole && fromField.valid && toField.valid && (fromField.date !== "" || toField.date !== "")
                                onClicked: optionsPopup.pick(fromField.date + "," + toField.date)
                            }
                        }
                    }
                }
            }
        }

        AppButton {
            id: resetButton
            visible: explorerPage.filtered
            height: Ui.sp(34)
            text: qsTr("Reset")
            secondary: true
            compact: true
            onClicked: explorerPage.applyFilters({})
            AppToolTip { visible: resetButton.hovered; text: Ui.tipWithKey(qsTr("Reset filters"), "resetFilters") }
        }

        Text {
            visible: App.explorer.hidden > 0
            height: Ui.sp(34)
            verticalAlignment: Text.AlignVCenter
            text: qsTr("%1 hidden by filters").arg(App.explorer.hidden)
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.compactSize)
        }

        Text {
            id: ignoredNotice
            visible: explorerPage.filtersIgnored
            height: Ui.sp(34)
            width: Math.min(implicitWidth, filterRow.width)
            verticalAlignment: Text.AlignVCenter
            text: qsTr("On %1, filters apply to browsing only.").arg(providerComboBox.currentText)
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.compactSize)
            elide: Text.ElideRight
        }
    }

    MediaGridView {
        id: gridView
        model: App.explorer
        focus: false
        anchors {
            top: filterRow.bottom
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            rightMargin: Ui.sp(Theme.scrollbarGutter)
            topMargin: 6
        }
        imageAspectRatio: App.explorer.listAspect > 0 ? App.explorer.listAspect : Ui.coverAspect
        subtitles: App.explorer.listSubtitles
        Component.onCompleted: contentY = Ui.explorerLastContentY
        visible: !skeletonGrid.visible

        footer: Item {
            id: gridFooter
            readonly property bool failedMore: App.explorer.moreFailure !== ""
            readonly property bool paused: App.explorer.filterPaused && App.explorer.count > 0 && !App.explorer.isLoading
            readonly property bool ended: App.explorer.count > 0 && !App.explorer.isLoading
                                          && !App.explorer.hasMore && !failedMore
            width: gridView.width
            height: App.explorer.isLoadingMore ? gridView.cellHeight : failedMore || paused || ended ? Ui.sp(64) : 0
            // the last row's empty places, filled from where its cards stop
            readonly property int filled: App.explorer.count % gridView.columns

            Row {
                visible: App.explorer.isLoadingMore && gridFooter.filled > 0
                x: gridFooter.filled * gridView.cellWidth
                y: -gridView.cellHeight
                Repeater {
                    model: Math.max(0, gridView.columns - gridFooter.filled)
                    SkeletonCard {
                        width: gridView.cellWidth
                        height: gridView.cellHeight
                        aspectRatio: gridView.imageAspectRatio
                    }
                }
            }
            Row {
                visible: App.explorer.isLoadingMore
                Repeater {
                    model: gridView.columns
                    SkeletonCard {
                        width: gridView.cellWidth
                        height: gridView.cellHeight
                        aspectRatio: gridView.imageAspectRatio
                    }
                }
            }
            Row {
                anchors.centerIn: parent
                visible: gridFooter.failedMore
                spacing: Ui.sp(12)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: App.explorer.cancelled ? qsTr("Cancelled")
                                                 : qsTr("Could not load more from %1.").arg(providerComboBox.displayText)
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.bodySize)
                }
                AppButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Retry")
                    secondary: true
                    onClicked: App.explorer.retryMore()
                }
            }
            // the app's own filters left nothing of the last 10 pages, so more waits to be asked for
            Row {
                anchors.centerIn: parent
                visible: gridFooter.paused
                spacing: Ui.sp(12)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Filters hid the last 10 pages.")
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.bodySize)
                }
                AppButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Look further")
                    secondary: true
                    onClicked: App.explorer.retryMore()
                }
            }
            Text {
                anchors.centerIn: parent
                visible: gridFooter.ended
                text: qsTr("End of results")
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.compactSize)
            }
        }

        readonly property real fetchThreshold: height * 1.0

        function tryFetchMore() {
            if (!App.explorer.canFetchMore()) return
            if (gridView.height <= 0) return
            const window = gridView.Window.window
            if (!window || window.visibility === Window.Hidden || window.visibility === Window.Minimized) return

            let distanceFromBottom = contentHeight - (contentY + height)
            if (contentHeight <= height || distanceFromBottom < fetchThreshold) {
                App.explorer.fetchMore()
            }
        }

        // later, since a fetch begun inside the footer's own resize would resize it again
        onContentYChanged: Qt.callLater(tryFetchMore)
        onContentHeightChanged: Qt.callLater(tryFetchMore)
        onHeightChanged: Qt.callLater(tryFetchMore)

        Connections {
            target: App.explorer
            function onIsLoadingChanged() {
                if (!App.explorer.isLoading) {
                    fetchDebounce.restart()
                }
            }
        }

        Timer {
            id: fetchDebounce
            interval: 50
            repeat: false
            onTriggered: gridView.tryFetchMore()
        }

        ScrollBar.vertical: AppScrollBar {
            parent: gridView.parent
            visible: gridView.visible
            anchors { top: gridView.top; left: gridView.right; bottom: gridView.bottom
                      leftMargin: (Ui.sp(Theme.scrollbarGutter) - width) / 2 }
            width: 6
            barOpacity: 0.4
        }

        delegate: ShowItem {
            id: showTile
            required property string title
            required property string link
            required property string cover
            required property string latestTxt
            required property string subtitle
            required property string views
            required property string uploaded
            required property string uploaderId
            required property string score
            required property string figure
            required property int index

            showTitle: title
            showCover: cover
            badgeText: latestTxt
            byline: subtitle
            bylineLink: uploaderId !== ""
            figureText: explorerPage.figure === "score" ? score : explorerPage.figure === "text" ? figure : views
            figureIcon: explorerPage.figure === "score" ? "star" : explorerPage.figure === "text" ? "" : "play"
            uploadedText: uploaded
            width: gridView.cellWidth
            height: gridView.cellHeight
            aspectRatio: gridView.imageAspectRatio

            libraryType: explorerPage.libraryRevision >= 0 ? App.library.libraryTypeOf(showTile.link) : -1

            onImageClicked: (mouse) => {
                explorerPage.forceActiveFocus()
                if (mouse.button === Qt.LeftButton) {
                    App.loadShow(index, false)
                } else if (mouse.button === Qt.RightButton) {
                    explorerPage.openCardMenu(index, title, null)
                } else if (mouse.button === Qt.MiddleButton) {
                    App.appendToPlaylists(index, false, false)
                }
            }

            onBylineClicked: explorerPage.showUploader(uploaderId, subtitle)
            onPlayClicked: {
                explorerPage.forceActiveFocus()
                App.appendToPlaylists(index, false, true)
            }
            onAddClicked: {
                explorerPage.forceActiveFocus()
                addMenu.index = index
                addMenu.link = link
                addMenu.currentType = App.library.libraryTypeOf(link)
                addMenu.popup()
            }
        }

        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1.0; duration: Theme.dur(160) }
            NumberAnimation { property: "y"; from: ViewTransition.destination.y + 8; duration: Theme.dur(160); easing.type: Easing.OutCubic }
        }

        displaced: Transition {
            NumberAnimation { properties: "x,y"; duration: Theme.dur(200); easing.type: Easing.OutCubic }
            NumberAnimation { property: "opacity"; to: 1.0; duration: Theme.dur(160) }
        }
    }

    GridView {
        id: skeletonGrid
        anchors.fill: gridView
        visible: App.explorer.isLoading && !App.explorer.isLoadingMore
        interactive: false
        cellWidth: gridView.cellWidth
        cellHeight: gridView.cellHeight
        model: visible && height > 0 ? gridView.columns * Math.ceil(height / cellHeight) : 0
        delegate: SkeletonCard {
            width: skeletonGrid.cellWidth
            height: skeletonGrid.cellHeight
            aspectRatio: gridView.imageAspectRatio
        }
    }

    AppButton {
        anchors { horizontalCenter: skeletonGrid.horizontalCenter; bottom: skeletonGrid.bottom; bottomMargin: Ui.sp(24) }
        visible: skeletonGrid.visible && slowLoad.slow
        text: qsTr("Cancel")
        onClicked: App.explorer.cancel()
    }
    Timer {
        id: slowLoad
        property bool slow: false
        interval: 4000
        running: skeletonGrid.visible
        onTriggered: slow = true
    }
    // a single-shot timer stops once it fires, so the flag clears with the skeleton, not the timer
    Connections {
        target: skeletonGrid
        function onVisibleChanged() { if (!skeletonGrid.visible) slowLoad.slow = false }
    }

    EmptyState {
        anchors.centerIn: gridView
        visible: App.explorer.ran && !App.explorer.isLoading && gridView.count === 0
        readonly property bool failed: App.explorer.failure !== ""
        readonly property bool paused: App.explorer.filterPaused
        readonly property bool cancelled: App.explorer.cancelled
        readonly property string provider: providerComboBox.displayText
        icon: failed ? "server" : cancelled ? "x" : "search"
        title: failed ? qsTr("Could not load results from %1").arg(provider)
             : cancelled ? qsTr("Cancelled")
             : paused ? qsTr("Filters hid all %1 results so far").arg(App.explorer.hidden)
             : explorerPage.mode === "search" && explorerPage.searchedFor !== ""
               ? qsTr("No results for “%1” on %2").arg(explorerPage.searchedFor).arg(provider)
               : explorerPage.filtered ? qsTr("No results for these filters on %1").arg(provider)
               : qsTr("No results on %1").arg(provider)
        hint: failed ? App.explorer.failure : cancelled ? "" : paused ? qsTr("Look further reads 10 more pages.")
            : explorerPage.mode === "search" ? qsTr("Try other words, or another provider.") : ""
        // the site's advice to sign in comes with the way there
        readonly property bool signIn: failed
            && App.explorer.failure === qsTr("Sign in to Bilibili to see this uploader's videos.")
        actionText: signIn ? qsTr("Sign in") : failed || cancelled ? qsTr("Try again") : paused ? qsTr("Look further")
                  : explorerPage.filtered ? qsTr("Reset filters") : qsTr("Try again")
        onActionTriggered: signIn ? Ui.root.openSettings("accounts", qsTr("Bilibili"))
                         : failed || cancelled ? App.explorer.reload() : paused ? App.explorer.retryMore()
                         : explorerPage.filtered ? explorerPage.applyFilters({}) : App.explorer.reload()
    }

    AppMenu {
        id: contextMenu
        modal: true
        property int index
        property int libraryType
        property string link
        property string showTitle: ""
        property string pageUrl: ""

        Action {
            icon.name: "play"
            text: qsTr("Play")
            onTriggered: App.appendToPlaylists(contextMenu.index, false, true)
        }

        Action {
            icon.name: "list-plus"
            text: qsTr("Queue")
            onTriggered: App.appendToPlaylists(contextMenu.index, false, false)
        }

        LibraryTypeMenu {
            currentType: contextMenu.libraryType
            onPicked: (type) => Ui.addToLibrary(contextMenu.index, type)
        }

        SearchOnMenu {
            showTitle: contextMenu.showTitle
            ownProvider: providerComboBox.currentText
        }

        Action {
            icon.name: "copy"
            text: qsTr("Copy title")
            onTriggered: App.copyToClipboard(contextMenu.showTitle)
        }
        Action {
            icon.name: "globe"
            text: qsTr("Search the web")
            onTriggered: Ui.searchWeb(contextMenu.showTitle)
        }

        Action {
            property bool shown: contextMenu.pageUrl !== ""
            icon.name: "external-link"
            text: qsTr("Open on site")
            onTriggered: Qt.openUrlExternally(contextMenu.pageUrl)
        }
        Action {
            property bool shown: contextMenu.pageUrl !== ""
            icon.name: "link"
            text: qsTr("Copy link")
            onTriggered: App.copyToClipboard(contextMenu.pageUrl)
        }

        TextMenu.Separator { shown: contextMenu.libraryType !== -1 }

        Action {
            property bool shown: contextMenu.libraryType !== -1
            property bool destructive: true
            icon.name: "trash-2"
            text: qsTr("Remove from library")
            onTriggered: Ui.removeFromLibrary([contextMenu.link])
        }
    }

    LibraryTypeMenu {
        id: addMenu
        modal: true
        property int index
        property string link
        onPicked: (type) => Ui.addToLibrary(addMenu.index, type)

        TextMenu.Separator { shown: addMenu.currentType !== -1 }

        Action {
            property bool shown: addMenu.currentType !== -1
            property bool destructive: true
            icon.name: "trash-2"
            text: qsTr("Remove from library")
            onTriggered: Ui.removeFromLibrary([addMenu.link])
        }
    }

    TapHandler {
        onTapped: explorerPage.forceActiveFocus()
    }

    Keys.onPressed: event => {
        const action = App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers), "explore")
        event.accepted = true
        switch (action) {
        case "reload": App.explorer.reload(); return
        case "sortLatest": explorerPage.browseSort("latest"); return
        case "sortPopular": explorerPage.browseSort("popular"); return
        case "sortRated": explorerPage.browseSort("rated"); return
        case "sortAdded": explorerPage.browseSort("added"); return
        case "sortMenu": if (sortButton.visible) sortMenu.toggleFrom(sortButton, 0, sortButton.height + 4); return
        case "filters": explorerPage.focusFilters(); return
        case "resetFilters": if (explorerPage.filtered) explorerPage.applyFilters({}); return
        }
        event.accepted = false
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)) {
            providerComboBox.popup.close()
            App.providers.cycle(event.key === Qt.Key_PageDown ? 1 : -1)
            explorerPage.rerun()
            event.accepted = true
        } else if (Ui.isMenuKey(event) && gridView.currentItem && !searchTextField.activeFocus) {
            explorerPage.openCardMenu(gridView.currentIndex, (gridView.currentItem as ShowItem).showTitle, gridView.currentItem)
            event.accepted = true
        } else if (!(event.modifiers & Qt.ControlModifier)) {
            switch (event.key) {
                case Qt.Key_Escape:
                case Qt.Key_Alt:
                if (!explorerPage.activeFocus) explorerPage.forceActiveFocus()
                break

                case Qt.Key_Enter:
                case Qt.Key_Return:
                if (gridView.currentIndex >= 0 && !searchTextField.activeFocus) {
                    App.loadShow(gridView.currentIndex, false)
                    event.accepted = true
                } else {
                    submit()
                }
                break

                case Qt.Key_Slash:
                searchTextField.forceActiveFocus()
                event.accepted = true
                break

                case Qt.Key_Left:
                case Qt.Key_Right:
                if (searchTextField.activeFocus) break
                // fall through
                case Qt.Key_Up:
                case Qt.Key_Down:
                gridView.moveCursor(event.key)
                event.accepted = true
                break
            }
        }
    }
}
