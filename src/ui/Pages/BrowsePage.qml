pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: browsePage
    focus: true

    property string mode: "browse"  // a sort, "search", or "uploader" for an uploader's videos
    property string searchedFor: ""
    property string uploaderName: ""
    // the lists left for a search or an uploader's videos, whose rows App.results keeps, for Back
    property var trail: []
    Binding { target: Ui; property: "browseInside"; value: browsePage.mode !== "browse" }
    readonly property var sortOption: App.providers.sorts.find(option => option.value === App.providers.sort) ?? null
    readonly property string figure: mode === "browse" && sortOption ? (sortOption.figure ?? "") : ""
    // as Library has it for the arrow at the foot, so that posters are the same size on both pages
    readonly property real side: Math.max(Ui.pageMargin, scrollNav.width + Ui.sp(16))
    readonly property var sortKeys: ({ latest: "sortLatest", popular: "sortPopular", rated: "sortRated", added: "sortAdded" })

    // covers a control with nothing to offer, stopping presses and keeping the arrow
    component Shut: MouseArea {
        readonly property alias hovered: over.hovered
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        // blocking, or the hand cursor below would show and the shut control would light up
        HoverHandler { id: over; blocking: true; cursorShape: Qt.ArrowCursor }
    }
    // one size whatever the site, type or list on screen, so nothing beside it moves
    component ToolbarComboBox: AppComboBox {
        id: box
        // why it offers nothing now, "" while it does
        property string why: ""
        readonly property bool shut: why !== ""
        framed: true
        opacity: shut ? 0.42 : enabled ? 1 : 0.55
        focusPolicy: shut || settled ? Qt.NoFocus : Qt.TabFocus
        Layout.fillHeight: true
        // gives way in the smallest window
        Layout.fillWidth: true
        Layout.minimumWidth: leastWidth
        Layout.maximumWidth: Math.ceil(implicitWidth)
        Accessible.description: why
        Shut { id: lid; visible: box.shut }
        Tip { visible: box.shut && lid.hovered; text: box.why }
    }

    // the type and filters of the list on screen, taken before another site brings its own
    property var held: null
    function hold() { held = { type: App.providers.currentTypeIndex, filters: Ui.browseFilters } }
    function putAside(away = false) {
        fade.settle()
        const was = held ?? { type: App.providers.currentTypeIndex, filters: Ui.browseFilters }
        held = null
        App.results.putAside()
        trail = trail.concat({ mode, searchedFor, uploaderName, site: App.results.site, type: was.type,
                               filters: was.filters, away, scroll: gridView.contentY - gridView.originY })
    }
    function goBack() {
        fade.settle()
        const step = trail[trail.length - 1]
        const at = step ? App.providers.indexOf(step.site) : -1
        held = null
        searchTextField.text = step && step.mode === "search" ? step.searchedFor : ""
        if (at < 0) { browse(""); return }
        fade.turn(() => {
            trail = trail.slice(0, -1)
            App.providers.currentIndex = at
            if (App.providers.currentTypeIndex !== step.type) App.providers.currentTypeIndex = step.type
            Ui.setBrowseFilters(step.filters)
            mode = step.mode
            searchedFor = step.searchedFor
            uploaderName = step.uploaderName
            App.results.takeBack()
            gridView.forceLayout()
            gridView.contentY = gridView.originY + step.scroll
        })
    }
    // remember false for a search the app makes, kept out of the search history
    function search(remember = true) {
        const q = searchTextField.text.trim()
        historyPopup.kept?.close()
        if (q === "") { leave(); return }
        if (remember) App.settings.prependToHistory("search/history", q)
        seek(q)
    }
    // clean searches without the browsing filters, which come back with the list
    function seek(words, clean = false) {
        fade.settle()
        if (mode === "browse") putAside(clean)
        else if (mode === "uploader" && trail.length > 1) {
            trail = trail.slice(0, 1)
            App.results.dropAside(1)
        }
        held = null
        if (clean) Ui.setBrowseFilters({})
        mode = "search"
        searchedFor = words
        fade.turn(() => App.search(words, Ui.browseFilters))
    }
    // ends a search or uploader view in place, to browse the site now on screen
    function leave() {
        fade.settle()
        if (trail.length > 0 && trail[trail.length - 1].site === App.providers.currentName) goBack()
        else browse("")
    }
    // the user's Search, which fetches anew when it asks again for what is on screen
    function submit() {
        const q = searchTextField.text.trim()
        historyPopup.kept?.close()
        browsePage.forceActiveFocus()
        if (q.length > 0 && mode === "search" && q === searchedFor) App.results.reload()
        else search()
    }
    // "" is the sort last picked for this site and type; picking the shown one refetches
    function browse(sort) {
        fade.settle()
        if (mode === "browse" && sort !== "" && sort === App.providers.sort) { App.results.reload(); return }
        const base = trail[0]
        if (base?.away && base.site === App.providers.currentName && base.type === App.providers.currentTypeIndex
                && Object.keys(Ui.browseFilters).length === 0)
            Ui.setBrowseFilters(base.filters)
        trail = []
        held = null
        App.results.dropAside()
        // the words of a search that ends, not ones being typed
        if (mode !== "browse") searchTextField.text = ""
        mode = "browse"
        fade.turn(() => App.browse(sort, Ui.browseFilters))
    }
    function browseSort(sort) {
        if (App.providers.sorts.some(option => option.value === sort)) browse(sort)
    }
    function applyPendingSearch() {
        const query = Ui.pendingSearch
        if (query === "") return
        Ui.pendingSearch = ""
        searchTextField.text = query
        if (Ui.pendingTyped) App.settings.prependToHistory("search/history", query)
        seek(query, true)
    }
    // at is the card when a key opened the menu
    function openCardMenu(index, card, at) {
        const link = App.results.linkAt(index), menu = contextMenu.made()
        menu.card = card
        menu.index = index
        menu.libraryType = App.library.libraryTypeOf(link)
        menu.link = link
        menu.showTitle = card.showTitle
        menu.pageUrl = App.showUrl(index, false)
        if (at) menu.popup(at, at.width / 2, at.height / 2)
        else menu.popup()
    }
    // an uploader belongs to its site, so on another the search before it runs again
    function rerun() {
        if (mode === "search" || (mode === "uploader" && trail.some(step => step.mode === "search"))) seek(searchedFor)
        else browse("")
    }
    // a site switched off in Settings leaves its list to the next one
    function followSite() {
        // a list not yet asked for still names the old site
        if (!fade.waiting && !["", App.providers.currentName].includes(App.results.site) && !Ui.pendingGenre && !Ui.switching) rerun()
    }
    function showUploader(id, name) {
        if (mode !== "uploader") putAside()
        held = null
        uploaderName = name
        mode = "uploader"
        fade.turn(() => App.browse("", { uploader: id, uploaderName: name }))
    }

    function applies(group) {
        if (mode === "uploader") return false
        // ties a group to another's choice, as Popular's Issue is to Weekly picks
        if (group.when && Object.keys(group.when).some(key => (Ui.browseFilters[key] ?? "") !== group.when[key]))
            return false
        if (group.sorts) return group.sorts.includes(mode === "search" ? "search" : App.providers.sort)
        return mode !== "search" || App.providers.filtersSearch
    }
    function why(group) {
        if (mode === "uploader") return qsTr("An uploader's videos take no filters.")
        if (mode === "search" && !(group.sorts ? group.sorts.includes("search") : App.providers.filtersSearch))
            return qsTr("A search on %1 does not use this.").arg(providerComboBox.currentText)
        if (group.sorts && mode !== "search" && !group.sorts.includes(App.providers.sort)) {
            const sort = App.providers.sorts.find(option => option.value === group.sorts[0])
            return sort ? qsTr("Only when sorted by %1.").arg(sort.label) : qsTr("Only a search uses this.")
        }
        const key = Object.keys(group.when ?? {})[0]
        const owner = App.providers.filterGroups.find(other => other.key === key)
        return owner ? qsTr("Only with %1.").arg(Ui.labelled(owner.label, valueLabel(owner, group.when[key]))) : ""
    }
    // one button per name, shared by same-named groups, so buttons do not come and go
    readonly property var filterNames: App.providers.filterGroups.map(group => group.label)
                                           .filter((name, at, all) => all.indexOf(name) === at)
    readonly property string firstFilter: filterNames.find(name => App.providers.filterGroups.some(
                                              group => group.label === name && applies(group))) ?? ""
    readonly property var groups: App.providers.filterGroups.filter(applies)
    readonly property bool filtered: groups.some(group => (Ui.browseFilters[group.key] ?? "") !== "")
    readonly property bool filtersIgnored: mode === "search" && !App.providers.filtersSearch
                                           && Object.keys(Ui.browseFilters).length > 0

    function valueLabel(group, value) {
        const option = (group.options ?? []).find(option => option.value === value)
        if (group.kind === "min") return "≥ " + (option ? option.label : App.results.viewsText(Number(value)))
        if (option) return option.label
        if (group.kind === "range") {
            const ends = value.split(",")
            return (ends[0] || "…") + " – " + (ends[1] || "…")
        }
        return value
    }
    function setFilter(key, value) {
        const next = Object.assign({}, Ui.browseFilters)
        if (value) next[key] = value
        else delete next[key]
        for (const group of App.providers.filterGroups)
            if (group.when && group.when[key] !== undefined && group.when[key] !== value) delete next[group.key]
        applyFilters(next)
    }
    function applyFilters(filters) {
        Ui.setBrowseFilters(filters)
        if (mode === "uploader") return
        // a filter refines the search on screen, not text typed since
        if (mode === "search" && searchedFor !== "") {
            fade.settle()
            fade.turn(() => App.search(searchedFor, filters))
        }
        else browse("")
    }
    function focusFilters() {
        const first = filterRepeater.itemAt(filterNames.indexOf(firstFilter))
        if (first) first.forceActiveFocus(Qt.TabFocusReason)
    }
    function applyPendingGenre() {
        const pending = Ui.pendingGenre
        if (!pending) return
        const index = App.providers.indexOf(pending.provider)
        if (index >= 0 && index !== App.providers.currentIndex) {
            hold()
            App.providers.currentIndex = index
            return
        }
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
        if (mode !== "browse") {
            trail = []
            App.results.dropAside()
            mode = "browse"
            searchTextField.text = ""
        }
        setFilter("genre", pending.toggles && Ui.browseFilters.genre === option.value ? "" : option.value)
    }
    function knownShape() {
        const type = App.providers.currentName + "/" + App.providers.currentTypeIndex
        return CoverShelf.shapes[type + "/" + (mode === "browse" ? App.providers.sort : mode)]
               ?? CoverShelf.shapes[type] ?? Ui.coverAspect
    }
    Connections {
        target: App.results
        function onCountChanged() {
            if (App.results.count === 0 || App.results.site !== App.providers.currentName) return
            const type = App.providers.currentName + "/" + App.providers.currentTypeIndex
            const shape = App.results.listAspect > 0 ? App.results.listAspect : Ui.coverAspect
            CoverShelf.shapes[type + "/" + (browsePage.mode === "browse" ? App.providers.sort : browsePage.mode)] = shape
            CoverShelf.shapes[type] = shape
        }
    }
    // later, since a provider switch clears the filters in a handler that runs after
    Connections {
        target: Ui
        // before the other site is chosen, whose filters come with it
        function onSwitchingChanged() { if (Ui.switching) browsePage.hold() }
        function onPendingGenreChanged() { Qt.callLater(browsePage.applyPendingGenre) }
        function onPendingSearchChanged() { browsePage.applyPendingSearch() }
    }
    Connections {
        target: App.providers
        function onFilterGroupsChanged() { Qt.callLater(browsePage.applyPendingGenre) }
        function onCurrentIndexChanged() { Qt.callLater(browsePage.followSite) }
    }
    // one count for every card, so a library change re-reads each card's type once
    property int libraryRevision: 0
    Connections {
        target: App.library
        function onLibraryChanged() { browsePage.libraryRevision++ }
        function onModelReset() { browsePage.libraryRevision++ }
    }
    Component.onCompleted: {
        App.results.dropAside()
        Qt.callLater(applyPendingGenre)
        Qt.callLater(applyPendingSearch)
    }

    HoverHandler {
        cursorShape: Qt.ArrowCursor
    }

    Later {
        id: historyPopup
        AppPopup {
            id: past
            // a press in the field leaves it open
            parent: searchTextField
            toggledByParent: true
            y: searchTextField.height + 4
            width: searchTextField.width
            padding: 6

            property var stored: []
            property bool filtering: false
            readonly property string typed: searchTextField.text.trim().toLowerCase()
            readonly property var historyItems: stored.filter(item => !filtering || (item.toLowerCase().includes(typed)
                                                                                     && item.toLowerCase() !== typed))

            function reload() { stored = App.settings.history("search/history") }
            function sync() {
                historyList.currentIndex = -1
                clearAllBtn.keyed = false
                if (!searchTextField.activeFocus || historyItems.length === 0) {
                    close()
                    return
                }
                open()
            }
            function offer() {
                filtering = false
                reload()
                sync()
            }
            function step(delta) {
                if (!visible) return offer()
                // Clear history is the row after the last search
                const at = (clearAllBtn.keyed ? historyItems.length : historyList.currentIndex) + delta
                clearAllBtn.keyed = at >= historyItems.length
                historyList.currentIndex = clearAllBtn.keyed ? -1 : Math.max(-1, at)
                if (historyList.currentIndex >= 0) historyList.positionViewAtIndex(historyList.currentIndex, ListView.Contain)
            }
            function pick(query) {
                searchTextField.text = query
                browsePage.submit()
            }
            function removeEntry(query) {
                const at = historyList.currentIndex
                App.settings.removeFromHistory("search/history", query)
                reload()
                historyList.currentIndex = Math.min(at, historyItems.length - 1)
                searchTextField.forceActiveFocus()
                if (historyItems.length === 0) close()
            }
            // Enter on the row the arrows marked
            function take() {
                if (visible && clearAllBtn.keyed) clearAll()
                else if (visible && historyList.currentIndex >= 0) pick(historyItems[historyList.currentIndex])
                else return false
                return true
            }
            function dropCurrent() {
                if (!visible || historyList.currentIndex < 0) return false
                removeEntry(historyItems[historyList.currentIndex])
                return true
            }
            function clearAll() {
                close()
                Ui.offerStored(qsTr("Search history cleared."), App.stored.drop("searches"))
            }

            contentItem: Column {
                spacing: 0

                ListView {
                    id: historyList
                    model: past.historyItems
                    width: parent.width
                    height: implicitHeight
                    // keeps Clear history in view under large text in a short window
                    implicitHeight: Math.min(count * (rowHeight + spacing), Ui.sp(280), browsePage.height - 3 * Ui.controlHeight)
                    readonly property int rowHeight: Ui.controlHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    currentIndex: -1
                    ScrollBar.vertical: AppScrollBar { id: historyBar }

                    delegate: ListRow {
                        id: historyRow
                        required property string modelData
                        width: historyList.width - (historyBar.size < 1 ? Ui.sp(Theme.scrollbarGutter) : 0)
                        height: historyList.rowHeight
                        hovered: rowHover.hovered || ListView.isCurrentItem

                        HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: past.pick(historyRow.modelData) }

                        AppIcon {
                            id: histIcon
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            name: "search"
                            size: Ui.sp(14)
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
                            font.pixelSize: Ui.tp(Theme.bodySize)
                            elide: Text.ElideRight
                        }
                        IconButton {
                            id: histClear
                            size: "small"
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            iconName: "x"
                            destructive: true
                            tip: qsTr("Remove")
                            onClicked: past.removeEntry(historyRow.modelData)
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.border
                    visible: past.historyItems.length > 0
                }

                AbstractButton {
                    id: clearAllBtn
                    property bool keyed: false
                    width: parent.width
                    height: historyList.rowHeight
                    focusPolicy: Qt.NoFocus
                    HoverHandler { cursorShape: Qt.PointingHandCursor }

                    background: Rectangle {
                        radius: 8
                        color: clearAllBtn.hovered || clearAllBtn.keyed ? Theme.hoverFill : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.dur(80) } }
                    }

                    contentItem: Text {
                        text: qsTr("Clear history")
                        color: clearAllBtn.hovered || clearAllBtn.keyed ? Theme.textDanger : Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.metadataSize)
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        Behavior on color { ColorAnimation { duration: Theme.dur(80) } }
                    }

                    onClicked: past.clearAll()
                }
            }
        }
    }

    PageTop {
        id: strip
        scene: "browse"
        title: qsTr("Browse")
        view: gridView
        slim: !App.settings.continueStrip || resume.rows.length === 0
        tall: Ui.sp(slim ? Theme.look.pageTop.slim : Theme.look.pageTop.browse)
        ContinueStrip { id: resume; visible: !strip.slim; anchors.fill: parent; onReached: gridView.positionViewAtBeginning() }
    }

    Item {
        id: tools
        anchors { left: parent.left; right: parent.right; leftMargin: Ui.pageMargin; rightMargin: browsePage.side }
        y: strip.below + Ui.sp(14)
        z: 4
        height: toolbar.height + Ui.sp(8) + filterRow.height
        // the cards that lie behind the tools are out of the pointer's reach
        MouseArea { anchors { fill: parent; margins: -Ui.sp(14); rightMargin: -browsePage.side } acceptedButtons: Qt.AllButtons; hoverEnabled: true }

        GridLayout {
            id: toolbar
            width: tools.width
            columns: searchRow.implicitWidth + columnSpacing + siteRow.implicitWidth <= width ? 2 : 1
            columnSpacing: Ui.sp(16)
            rowSpacing: Ui.sp(8)

            RowLayout {
                id: searchRow
                Layout.fillWidth: true
                Layout.preferredHeight: Ui.controlHeight
                spacing: Ui.sp(8)

                AppTextField {
                    id: searchTextField
                    iconName: "search"
                    placeholderText: qsTr("Search %1").arg(providerComboBox.currentText)
                    text: Ui.lastSearch
                    showClearButton: true
                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    Layout.preferredWidth: Ui.sp(150)
                    Layout.minimumWidth: Ui.sp(120)
                    Layout.maximumWidth: Ui.sp(520)
                    onAccepted: if (!historyPopup.kept?.take()) browsePage.submit()
                    onTextEdited: {
                        const popup = historyPopup.made()
                        popup.filtering = true
                        popup.sync()
                    }
                    // the ✕ ends the search, where emptying it by hand waits for Search
                    onCleared: if (browsePage.mode === "search") browsePage.leave()
                    Keys.onDownPressed: historyPopup.made().step(1)
                    Keys.onUpPressed: historyPopup.made().step(-1)
                    Keys.onDeletePressed: event => event.accepted = historyPopup.kept?.dropCurrent() === true
                    onActiveFocusChanged: {
                        if (activeFocus) {
                            historyPopup.made().offer()
                        } else {
                            // later, as a click on the popup blurs the field
                            Qt.callLater(function() {
                                if (!searchTextField.activeFocus) historyPopup.kept?.close()
                            })
                        }
                    }
                }

                AppButton {
                    text: qsTr("Search")
                    Accessible.checkable: true
                    Accessible.checked: browsePage.mode === "search"
                    onClicked: browsePage.submit()
                }
                Item { Layout.fillWidth: true; Layout.preferredWidth: 0; Layout.leftMargin: -searchRow.spacing }
            }

            RowLayout {
                id: siteRow
                Layout.preferredHeight: Ui.controlHeight
                Layout.alignment: Qt.AlignRight
                spacing: Ui.sp(8)

                IconButton {
                    id: sizeButton
                    size: "large"
                    iconName: "layout-grid"
                    filled: sizePopup.up
                    tip: qsTr("Poster size")
                    onClicked: sizePopup.made().toggle()

                    Later {
                        id: sizePopup
                        anchors.fill: parent
                        AppPopup {
                            id: sizeCard
                            toggledByParent: true
                            focus: true
                            x: sizeButton.width - width
                            y: sizeButton.height + Ui.sp(6) + Ui.hang
                            margins: Ui.sp(8)
                            padding: Ui.sp(14)
                            contentItem: PosterSize {}
                        }
                    }
                }

                ToolbarComboBox {
                    id: sortComboBox
                    readonly property var sorts: App.providers.sorts
                    textRole: "label"
                    model: sorts
                    currentIndex: browsePage.mode === "browse" ? sorts.findIndex(option => option.value === App.providers.sort) : -1
                    why: browsePage.mode === "browse" ? "" : qsTr("Only a browsed list can be sorted.")
                    placeholderText: qsTr("Sort")
                    alsoFits: App.providers.allSorts
                    keyHint: index => Ui.keyFor(browsePage.sortKeys[sorts[index].value] ?? "")
                    onActivated: index => browsePage.browse(sorts[index].value)
                    Accessible.description: shut ? why : qsTr("Sort")
                    Tip { visible: sortComboBox.hovered && !sortComboBox.down && !sortComboBox.shut; text: Ui.tipWithKey(qsTr("Sort"), "sortMenu") }
                }

                ToolbarComboBox {
                    id: providerComboBox
                    textRole: "text"
                    model: App.providers
                    currentIndex: App.providers.currentIndex
                    pictureOf: index => App.providers.logo(textAt(index))
                    onActivated: (index) => { App.providers.currentIndex = index; browsePage.rerun() }

                    // how the site has answered lately, read again as Browse shows, loads or changes site
                    readonly property bool failing: {
                        void App.results.isLoading
                        void browsePage.visible
                        return App.providers.health(currentText).failing === true
                    }
                    Accessible.description: failing ? failingTip.text : ""
                    Rectangle {
                        anchors { right: parent.right; top: parent.top; margins: -Ui.sp(4) }
                        visible: providerComboBox.failing
                        width: Ui.sp(11)
                        height: width
                        radius: width / 2
                        color: Theme.pal.primary
                        border { width: 1.5; color: Theme.pal.card }
                    }
                    Tip {
                        id: failingTip
                        visible: providerComboBox.failing && providerComboBox.hovered && !providerComboBox.popup.visible
                        text: qsTr("Most recent requests to %1 failed").arg(providerComboBox.currentText)
                    }
                }

                ToolbarComboBox {
                    model: App.providers.showTypes
                    currentIndex: App.providers.currentTypeIndex
                    alsoFits: App.providers.allTypes
                    why: browsePage.mode === "search" && !App.providers.filtersSearch && count > 1
                         ? qsTr("A search on %1 covers every type.").arg(providerComboBox.currentText) : ""
                    onActivated: index => {
                        App.providers.currentTypeIndex = index
                        browsePage.rerun()
                    }
                }
            }
        }

        Item {
            id: filterRow
            // its usual height until another site's filters are here
            property real kept: Ui.controlHeight
            y: toolbar.height + Ui.sp(8)
            width: tools.width
            height: App.providers.filterGroupsReady ? Math.max(Ui.controlHeight, filterFlow.implicitHeight) : kept
            onHeightChanged: kept = height

            Flow {
                id: filterFlow
                width: parent.width
                spacing: Ui.sp(8)
                enabled: !aside.covers
                opacity: App.providers.filterGroupsReady && !aside.covers ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }

                Repeater {
                    id: filterRepeater
                    // all of them, so a choice that brings or takes others leaves the keys with its own chip
                    model: browsePage.filterNames
                    delegate: Chip {
                        id: filterChip
                        required property int index
                        required property string modelData
                        readonly property var group: {
                            const same = App.providers.filterGroups.filter(group => group.label === modelData)
                            return same.find(group => browsePage.applies(group))
                                   ?? same.find(group => (Ui.browseFilters[group.key] ?? "") !== "")
                                   ?? same[0] ?? ({ key: "", label: modelData })
                        }
                        readonly property bool applies: browsePage.applies(group)
                        readonly property string key: group.key
                        readonly property string kind: group.kind ?? ""
                        readonly property string value: Ui.browseFilters[key] ?? ""
                        readonly property var options: group.options ?? []
                        label: value ? browsePage.valueLabel(group, value) : modelData
                        readonly property real longest: {
                            void words.font
                            const texts = kind === "range" ? ["0000-00-00 – 0000-00-00"] : options.map(option => browsePage.valueLabel(group, option.value))
                            return Math.min(Ui.sp(kind === "range" ? 200 : 124), Math.max(0, ...texts.map(text => words.advanceWidth(text))))
                        }
                        spread: true
                        width: Math.ceil(Math.max(longest, words.advanceWidth(modelData))) + 1 + around
                        trailing: value ? "x" : "chevron-down"
                        height: Ui.controlHeight
                        interactive: true
                        activeFocusOnTab: applies
                        opacity: applies ? 1 : 0.42
                        checked: value !== ""
                        held: optionsPopup.up
                        filed: index
                        onClicked: if (applies) optionsPopup.made().toggle()
                        onTrailed: if (value) browsePage.setFilter(key, ""); else optionsPopup.made().toggle()

                        Keys.onDeletePressed: if (filterChip.applies && filterChip.value) browsePage.setFilter(filterChip.key, "")
                        Keys.onPressed: (event) => {
                            if (event.key !== Qt.Key_Backspace || !filterChip.applies || !filterChip.value) return
                            event.accepted = true
                            browsePage.setFilter(filterChip.key, "")
                        }
                        Accessible.name: value ? Ui.labelled(modelData, browsePage.valueLabel(group, value)) : modelData
                        Accessible.description: applies ? "" : browsePage.why(group)
                        Accessible.onPressAction: if (applies) optionsPopup.made().toggle()
                        Shut { id: lid; visible: !filterChip.applies }
                        FontMetrics {
                            id: words
                            font { family: Ui.fontFamily; pixelSize: Ui.tp(filterChip.height > Ui.tp(34) ? Theme.bodySize : Theme.captionSize) }
                        }
                        Tip {
                            visible: (filterChip.hovered || lid.hovered) && !optionsPopup.up && text !== ""
                            text: !filterChip.applies ? browsePage.why(filterChip.group)
                                  : filterChip.value ? Ui.labelled(filterChip.modelData, browsePage.valueLabel(filterChip.group, filterChip.value))
                                  : filterChip.modelData === browsePage.firstFilter ? Ui.tipWithKey(qsTr("Filters"), "filters") : ""
                        }

                        Later {
                            id: optionsPopup
                            anchors.fill: parent
                            AppPopup {
                                id: optionsCard
                                toggledByParent: true
                                focus: true
                                y: filterChip.height + Ui.sp(6) + Ui.hang
                                readonly property real widest: Math.min(560, browsePage.width - 32)
                                // options that fit on one line get a popup their size; a typed minimum or range needs the room
                                width: filterChip.kind === "min" || filterChip.kind === "range" || optionFlow.natural <= 0 ? widest
                                       : Math.min(widest, Math.max(Ui.sp(200), optionFlow.natural + 2 * padding + 1))
                                margins: Ui.sp(8)
                                padding: Ui.sp(14)
                                // the same threshold as AppComboBox's searchable
                                readonly property bool searches: filterChip.options.length > 12
                                readonly property string typed: optionSearch.text.trim().toLowerCase()
                                readonly property var found: {
                                    const place = option => String(option.label).toLowerCase().indexOf(typed)
                                    return typed === "" ? filterChip.options
                                         : filterChip.options.filter(option => place(option) === 0)
                                                             .concat(filterChip.options.filter(option => place(option) > 0))
                                }
                                function pick(value) {
                                    close()
                                    browsePage.setFilter(filterChip.key, value)
                                }
                                onAboutToShow: {
                                    optionSearch.text = ""
                                    const ends = filterChip.kind === "range" && filterChip.value.includes(",") ? filterChip.value.split(",") : ["", ""]
                                    fromField.date = ends[0]
                                    toField.date = ends[1]
                                    typedMinimum.text = ""
                                    optionSearch.focus = searches
                                    typedMinimum.focus = filterChip.kind === "min"
                                }

                                contentItem: ColumnLayout {
                                    spacing: 8
                                    focus: true
                                    Keys.onPressed: event => {
                                        const arrow = [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].includes(event.key)
                                        event.accepted = arrow && filterChip.kind !== "range" && optionFlow.walk(event.key)
                                    }

                                    AppTextField {
                                        id: optionSearch
                                        visible: optionsCard.searches
                                        Layout.fillWidth: true
                                        placeholderText: qsTr("Search")
                                        showClearButton: true
                                        onAccepted: if (optionsCard.typed !== "" && optionsCard.found.length > 0) optionsCard.pick(optionsCard.found[0].value)
                                        Keys.onEscapePressed: optionsCard.close()
                                        Keys.onDownPressed: optionFlow.walk(Qt.Key_Down)
                                    }

                                    Flickable {
                                        id: optionScroll
                                        readonly property real tallest: 340
                                        Layout.fillWidth: true
                                        // keeps the height of all the choices while typed text narrows them
                                        implicitHeight: Math.min(optionFlow.tall || optionFlow.implicitHeight, tallest)
                                        contentHeight: optionFlow.implicitHeight
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        ScrollBar.vertical: AppScrollBar {}

                                        Flow {
                                            id: optionFlow
                                            width: parent.width - gutter
                                            spacing: 6
                                            // the chips in one line, what each full row's chips grow by, and room for the scroll bar
                                            property real natural: 0
                                            property real tall: 0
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
                                                if (!optionsCard.visible) return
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
                                                if (optionsCard.typed === "") {
                                                    natural = widths.reduce((sum, w) => sum + w, 0) + spacing * Math.max(0, widths.length - 1)
                                                    tall = fit.rows * (chipHeight + spacing) - spacing
                                                }
                                                gutter = scrolls ? 12 : 0
                                                extras = fit.grown
                                            }
                                            onWidthChanged: Qt.callLater(justify)
                                            function walk(key) {
                                                const all = Array.from({ length: optionRepeater.count }, (none, i) => optionRepeater.itemAt(i))
                                                const at = all.findIndex(item => item.activeFocus), here = all[at]
                                                let next = null
                                                if (!here) next = optionsCard.typed !== "" ? all[1] : all.find(item => (item as Chip).checked) ?? all[0]
                                                else if (key === Qt.Key_Left || key === Qt.Key_Right) next = all[at + (key === Qt.Key_Left ? -1 : 1)]
                                                else {
                                                    const down = key === Qt.Key_Down, middle = item => item.x + item.width / 2
                                                    const beyond = all.filter(item => down ? item.y > here.y + 1 : item.y < here.y - 1)
                                                    const row = down ? Math.min(...beyond.map(item => item.y)) : Math.max(...beyond.map(item => item.y))
                                                    next = beyond.filter(item => Math.abs(item.y - row) < 1)
                                                                 .sort((a, b) => Math.abs(middle(a) - middle(here)) - Math.abs(middle(b) - middle(here)))[0]
                                                    if (!next && !down && optionsCard.searches) next = optionSearch
                                                }
                                                if (!next) return here !== undefined
                                                next.forceActiveFocus(Qt.TabFocusReason)
                                                if (next !== optionSearch)
                                                    optionScroll.contentY = Math.max(0, Math.min(optionScroll.contentHeight - optionScroll.height,
                                                        Math.max(next.y + next.height + spacing - optionScroll.height, Math.min(optionScroll.contentY, next.y - spacing))))
                                                return true
                                            }
                                            Repeater {
                                                id: optionRepeater
                                                // built only while open, as a list of issues runs to hundreds
                                                model: !optionsCard.visible ? []
                                                     : [{ value: "", label: filterChip.group.none ?? qsTr("Any") }].concat(optionsCard.found)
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
                                                    use: "option"
                                                    onClicked: optionsCard.pick(optionPill.modelData.value)
                                                    // what Enter picks
                                                    FocusRing { shown: optionPill.index === 1 && optionsCard.typed !== ""; outset: -2; radius: height / 2 }
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        visible: filterChip.kind === "min"
                                        Layout.fillWidth: true
                                        AppTextField {
                                            id: typedMinimum
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("At least, as 1.5万, 300k or 2m")
                                            Keys.onEscapePressed: optionsCard.close()
                                            onAccepted: {
                                                const count = App.results.parseCount(text)
                                                if (count > 0) optionsCard.pick(String(count))
                                            }
                                        }
                                        AppButton {
                                            text: qsTr("Apply")
                                            compact: true
                                            enabled: App.results.parseCount(typedMinimum.text) > 0
                                            onClicked: optionsCard.pick(String(App.results.parseCount(typedMinimum.text)))
                                        }
                                    }

                                    RowLayout {
                                        visible: filterChip.kind === "range"
                                        Layout.fillWidth: true
                                        DateField { id: fromField; Layout.fillWidth: true; placeholderText: qsTr("From"); onEdited: (value) => fromField.date = value }
                                        Text { text: "–"; color: Theme.textMuted; font.pixelSize: Ui.tp(Theme.bodySize) }
                                        DateField { id: toField; Layout.fillWidth: true; placeholderText: qsTr("To"); onEdited: (value) => toField.date = value }
                                        AppButton {
                                            text: qsTr("Apply")
                                            compact: true
                                            readonly property bool whole: /^(\d{4}-\d{2}-\d{2})?$/.test(fromField.date) && /^(\d{4}-\d{2}-\d{2})?$/.test(toField.date)
                                            enabled: whole && fromField.valid && toField.valid && (fromField.date !== "" || toField.date !== "")
                                            onClicked: optionsCard.pick(fromField.date + "," + toField.date)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                AppButton {
                    id: resetButton
                    visible: browsePage.filterNames.length > 0
                    height: Ui.controlHeight
                    text: qsTr("Reset")
                    iconName: "x"
                    flat: true
                    opacity: browsePage.filtered ? 1 : 0.42
                    focusPolicy: browsePage.filtered ? Qt.TabFocus : Qt.NoFocus
                    onClicked: {
                        if (!browsePage.filtered) return
                        browsePage.applyFilters({})
                        browsePage.forceActiveFocus()
                    }
                    Shut { visible: !browsePage.filtered }
                    Tip {
                        visible: resetButton.hovered
                        text: browsePage.filtersIgnored ? qsTr("A search on %1 does not use this.").arg(providerComboBox.currentText)
                              : !browsePage.filtered ? qsTr("No filters are set.")
                              : [Ui.tipWithKey(qsTr("Reset filters"), "resetFilters"), hiddenText.visible || App.results.hidden === 0 ? "" : hiddenText.text]
                                    .filter(part => part).join(" · ")
                    }
                }
            }

            Item {
                id: aside
                readonly property real after: resetButton.visible ? resetButton.x + resetButton.width + filterFlow.spacing : 0
                readonly property bool fits: filterFlow.width - after >= (browsePage.mode === "uploader" ? uploaderChip.implicitWidth : Ui.sp(160))
                readonly property bool covers: browsePage.mode === "uploader" && !fits
                x: fits ? after : 0
                y: fits ? resetButton.y : 0
                width: filterRow.width - x
                height: Ui.controlHeight

                Chip {
                    id: uploaderChip
                    visible: browsePage.mode === "uploader"
                    height: Ui.controlHeight
                    label: qsTr("Videos by %1").arg(browsePage.uploaderName)
                    interactive: true
                    checked: true
                    removable: true
                    onClicked: browsePage.goBack()
                    onRemoved: browsePage.goBack()
                }

                Text {
                    id: hiddenText
                    visible: browsePage.mode !== "uploader" && aside.fits && App.results.hidden > 0
                    width: parent.width
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("%1 hidden by filters").arg(App.results.hidden)
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                    elide: Text.ElideRight
                }
            }
        }
    }


    PageRoom {
        id: room
        starts: tools.y + tools.height + Ui.sp(2)
        view: gridView
    }

    Item {
        id: lists
        parent: room.still
        anchors.fill: parent

        GridView {
            id: skeletonGrid
            readonly property bool loading: App.results.isLoading && !App.results.isLoadingMore
            // until the results have faded in over it
            property bool there: false
            onLoadingChanged: {
                if (!loading) { reveal.restart(); return }
                reveal.stop()
                there = true
                slowLoad.slow = false
            }
            Component.onCompleted: there = loading
            x: gridView.x
            y: strip.height + Ui.sp(32) + tools.height
            width: gridView.width
            height: lists.height - y
            visible: there
            opacity: loading ? 1 : 1 - gridView.opacity
            interactive: false
            cellWidth: gridView.cellWidth
            cellHeight: gridView.cellHeight
            model: there && height > 0 ? gridView.columns * Math.ceil(height / cellHeight) : 0
            delegate: SkeletonCard {
                required property int index
                place: index
                across: index % gridView.columns
                width: gridView.tileWidth
                height: skeletonGrid.cellHeight
                aspectRatio: gridView.imageAspectRatio
            }
        }
        NumberAnimation {
            id: reveal
            target: gridView
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.dur(180)
            onFinished: skeletonGrid.there = false
        }

        MediaGridView {
            id: gridView
            covered: strip.kept + Ui.sp(16) + tools.height
            model: App.results
            focus: false
            x: Ui.pageMargin
            width: browsePage.width - Ui.pageMargin - browsePage.side + gap
            height: browsePage.height
            // room for the painted top and tools, and for a card's hover lift below them
            header: Item { width: 1; height: strip.height + Ui.sp(14) + tools.height + Ui.sp(18) }
            // a list on its way has the last one's rows still
            imageAspectRatio: skeletonGrid.loading || App.results.count === 0 ? browsePage.knownShape()
                              : App.results.listAspect > 0 ? App.results.listAspect : Ui.coverAspect
            pulled: sizePopup.up
            Component.onCompleted: positionViewAtBeginning()
            visible: !skeletonGrid.loading

            footer: Item {
                id: gridFooter
                readonly property bool failedMore: App.results.moreFailure !== ""
                readonly property bool paused: App.results.filterPaused && App.results.count > 0 && !App.results.isLoading
                readonly property bool ended: App.results.count > 0 && !App.results.isLoading
                                              && !App.results.hasMore && !failedMore
                width: gridView.width
                height: App.results.isLoadingMore ? gridView.cellHeight : failedMore || paused ? Ui.sp(64) : ended ? Ui.sp(38) : 0
                readonly property int filled: App.results.count % gridView.columns

                Row {
                    visible: App.results.isLoadingMore && gridFooter.filled > 0
                    x: gridFooter.filled * gridView.cellWidth
                    y: -gridView.cellHeight
                    spacing: gridView.gap
                    Repeater {
                        model: App.results.isLoadingMore ? Math.max(0, gridView.columns - gridFooter.filled) : 0
                        SkeletonCard {
                            required property int index
                            place: gridFooter.filled + index
                            width: gridView.tileWidth
                            height: gridView.cellHeight
                            aspectRatio: gridView.imageAspectRatio
                        }
                    }
                }
                Row {
                    visible: App.results.isLoadingMore
                    spacing: gridView.gap
                    Repeater {
                        model: App.results.isLoadingMore ? gridView.columns : 0
                        SkeletonCard {
                            required property int index
                            place: index
                            width: gridView.tileWidth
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
                        text: App.results.cancelled ? qsTr("Cancelled")
                                                     : qsTr("Could not load more from %1.").arg(providerComboBox.displayText)
                        color: Theme.textSecondary
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                    AppButton {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Retry")
                        secondary: true
                        onClicked: App.results.retryMore()
                    }
                }
                Row {
                    anchors.centerIn: parent
                    visible: gridFooter.paused
                    spacing: Ui.sp(12)
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Filters hid the last 10 pages.")
                        color: Theme.textSecondary
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                    AppButton {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Look further")
                        secondary: true
                        onClicked: App.results.retryMore()
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: gridFooter.ended
                    text: qsTr("End of results")
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                }
            }

            readonly property real fetchThreshold: height * 1.0

            function tryFetchMore() {
                if (!App.results.canFetchMore()) return
                if (gridView.height <= 0) return
                const window = gridView.Window.window
                if (!window || window.visibility === Window.Hidden || window.visibility === Window.Minimized) return

                let distanceFromBottom = originY + contentHeight - (contentY + height)
                if (contentHeight <= height || distanceFromBottom < fetchThreshold) {
                    App.results.fetchMore()
                }
            }

            // later, since a fetch begun inside the footer's own resize would resize it again
            onContentYChanged: Qt.callLater(tryFetchMore)
            onContentHeightChanged: Qt.callLater(tryFetchMore)
            onHeightChanged: Qt.callLater(tryFetchMore)

            Connections {
                target: App.results
                function onIsLoadingChanged() {
                    if (!App.results.isLoading) fetchDebounce.restart()
                    // the loading cards stand where a list begins
                    else if (!App.results.isLoadingMore) gridView.positionViewAtBeginning()
                }
            }

            Timer {
                id: fetchDebounce
                interval: 50
                repeat: false
                onTriggered: gridView.tryFetchMore()
            }

            ScrollBar.vertical: AppScrollBar {
                parent: browsePage
                visible: gridView.visible
                x: browsePage.width - width - Ui.sp(6)
                y: Ui.barHeight
                // over the tools, whose ground takes the pointer, and under the painted top
                z: 4.5
                height: browsePage.height - y
            }

            delegate: ShowItem {
                id: showTile
                required property string title
                required link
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
                readonly property bool plays: views !== "" && browsePage.figure !== "score"
                figureText: browsePage.figure === "text" ? figure : plays ? views : score
                figureIcon: browsePage.figure === "text" ? "" : plays ? "play" : "star"
                uploadedText: uploaded
                width: gridView.tileWidth
                height: gridView.cellHeight
                aspectRatio: gridView.imageAspectRatio
                keyed: GridView.isCurrentItem && browsePage.activeFocus

                libraryType: browsePage.libraryRevision >= 0 ? App.library.libraryTypeOf(showTile.link) : -1

                onImageClicked: (mouse) => {
                    browsePage.forceActiveFocus()
                    if (mouse.button === Qt.LeftButton) {
                        App.loadShow(index, false)
                    } else if (mouse.button === Qt.RightButton) {
                        browsePage.openCardMenu(index, showTile, null)
                    } else if (mouse.button === Qt.MiddleButton) {
                        App.appendToPlaylists(index, false, false)
                    }
                }

                onBylineClicked: browsePage.showUploader(uploaderId, subtitle)
                onPlayClicked: {
                    browsePage.forceActiveFocus()
                    App.appendToPlaylists(index, false, true)
                }
                onAddClicked: {
                    browsePage.forceActiveFocus()
                    const menu = addMenu.made()
                    menu.index = index
                    menu.openFor(link)
                }
            }
        }
    }
    CrossFade { id: fade; of: lists }

    ScrollNav {
        id: scrollNav
        view: gridView
        endless: true
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: Ui.sp(8); bottomMargin: Ui.sp(14) + Ui.miniRoom }
    }

    AppButton {
        anchors { horizontalCenter: room.horizontalCenter; bottom: room.bottom; bottomMargin: Ui.sp(24) }
        opacity: skeletonGrid.loading && slowLoad.slow ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
        text: qsTr("Cancel")
        onClicked: App.results.cancel()
    }
    Timer {
        id: slowLoad
        property bool slow: false
        interval: 4000
        running: skeletonGrid.loading
        onTriggered: slow = true
    }

    EmptyState {
        anchors.fill: room
        visible: App.results.ran && !App.results.isLoading && gridView.count === 0
        scene: "found"
        readonly property bool failed: App.results.failure !== ""
        readonly property bool paused: App.results.filterPaused
        readonly property bool cancelled: App.results.cancelled
        readonly property string provider: providerComboBox.displayText
        title: failed ? qsTr("Could not load results from %1").arg(provider)
             : cancelled ? qsTr("Cancelled")
             : paused ? qsTr("Filters hid all %1 results so far").arg(App.results.hidden)
             : browsePage.mode === "search" && browsePage.searchedFor !== ""
               ? qsTr("No results for “%1” on %2").arg(browsePage.searchedFor).arg(provider)
               : browsePage.filtered ? qsTr("No results for these filters on %1").arg(provider)
               : qsTr("No results on %1").arg(provider)
        hint: failed ? App.results.failure : cancelled ? "" : paused ? qsTr("Look further reads 10 more pages.")
            : browsePage.mode === "search" ? qsTr("Try other words, or another provider.") : ""
        readonly property bool signIn: App.results.wantsSignIn
        actionText: signIn ? qsTr("Sign in") : failed || cancelled ? qsTr("Try again") : paused ? qsTr("Look further")
                  : browsePage.filtered ? qsTr("Reset filters") : qsTr("Try again")
        actionIcon: signIn ? "user" : failed || cancelled || !paused && !browsePage.filtered ? "refresh-cw" : paused ? "arrow-down" : "x"
        readonly property int next: (providerComboBox.currentIndex + 1) % Math.max(1, providerComboBox.count)
        otherText: !cancelled && !paused && browsePage.mode === "search" && providerComboBox.count > 1 ? qsTr("Try %1").arg(providerComboBox.textAt(next)) : ""
        otherIcon: "arrow-right"
        onOtherTriggered: Ui.searchOn(next, browsePage.searchedFor)
        onActionTriggered: signIn ? Ui.root.openSettings("providers", provider)
                         : failed || cancelled ? App.results.reload() : paused ? App.results.retryMore()
                         : browsePage.filtered ? browsePage.applyFilters({}) : App.results.reload()
    }

    Later {
        id: contextMenu
        anchors.fill: parent
        CardMenu {
            id: cardMenu
            property int index
            property ShowItem card
            provider: providerComboBox.currentText
            uploader: card?.bylineLink ? card.byline : ""
            onPlayed: queued => App.appendToPlaylists(cardMenu.index, false, !queued)
            onListed: type => Ui.addToLibrary(cardMenu.index, type)
            onUploaderAsked: cardMenu.card.bylineClicked()
        }
    }

    Later {
        id: addMenu
        anchors.fill: parent
        ListMenu {
            id: addLists
            property int index
            onPicked: type => Ui.addToLibrary(addLists.index, type)
        }
    }

    // at the press, as the tap that ends it can open a filter's list, which takes the keys
    TapHandler {
        onPressedChanged: if (pressed) browsePage.forceActiveFocus()
    }

    Keys.onPressed: event => {
        const action = App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers), "browse")
        event.accepted = true
        switch (action) {
        case "reload": App.results.reload(); return
        case "sortLatest": browsePage.browseSort("latest"); return
        case "sortPopular": browsePage.browseSort("popular"); return
        case "sortRated": browsePage.browseSort("rated"); return
        case "sortAdded": browsePage.browseSort("added"); return
        case "sortMenu": if (!sortComboBox.shut) sortComboBox.show(); return
        case "filters": browsePage.focusFilters(); return
        case "resetFilters": if (browsePage.filtered) browsePage.applyFilters({}); return
        }
        event.accepted = false
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)) {
            providerComboBox.popup.close()
            App.providers.cycle(event.key === Qt.Key_PageDown ? 1 : -1)
            browsePage.rerun()
            event.accepted = true
        } else if (Ui.isMenuKey(event) && gridView.currentItem && !searchTextField.activeFocus) {
            browsePage.openCardMenu(gridView.currentIndex, gridView.currentItem as ShowItem, gridView.currentItem)
            event.accepted = true
        } else if (!(event.modifiers & Qt.ControlModifier)) {
            switch (event.key) {
                case Qt.Key_Escape:
                if (skeletonGrid.loading) {
                    App.results.cancel()
                    event.accepted = true
                    break
                }
                // fall through
                case Qt.Key_Alt:
                if (!browsePage.activeFocus) browsePage.forceActiveFocus()
                break

                case Qt.Key_Enter:
                case Qt.Key_Return:
                if (gridView.currentItem && !searchTextField.activeFocus) {
                    App.loadShow(gridView.currentIndex, false)
                    event.accepted = true
                } else if (!browsePage.activeFocus) {
                    submit()
                }
                break

                case Qt.Key_Slash:
                searchTextField.forceActiveFocus()
                event.accepted = true
                break

                case Qt.Key_Home:
                case Qt.Key_End:
                case Qt.Key_PageUp:
                case Qt.Key_PageDown:
                event.accepted = gridView.moveCursor(event.key)
                break

                case Qt.Key_Left:
                case Qt.Key_Right:
                if (searchTextField.activeFocus) break
                // fall through
                case Qt.Key_Up:
                case Qt.Key_Down:
                if (!browsePage.activeFocus) browsePage.forceActiveFocus(Qt.TabFocusReason)
                gridView.moveCursor(event.key)
                event.accepted = true
                break
            }
        }
    }
}
