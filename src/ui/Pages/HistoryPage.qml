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
        App.library.historyView.kind = String(App.settings.value("history/kind", ""))
    }

    function focusContent() {
        if (statsShown) statsView.forceActiveFocus()
        else historyList.forceActiveFocus()
    }
    function showStats(shown) {
        statsShown = shown
        if (shown) clearSelection()
        Qt.callLater(focusContent)
    }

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

    function removeLinks(links) {
        const rows = App.library.removeFromHistory(links)
        if (rows.length === 0) return
        Ui.offerUndo(rows.length === 1 ? qsTr("Removed “%1” from History.").arg(rows[0].title)
                                       : qsTr("Removed %1 shows from History.").arg(rows.length),
                     () => App.library.restoreRows("history", rows))
    }
    function removeSelected() {
        removeLinks(selection)
        clearSelection()
    }
    // a filtered view clears only what it shows
    readonly property bool filtered: historyList.count !== App.library.historyModel.count
    function clearAll() {
        clearSelection()
        if (filtered) return removeLinks(App.library.historyView.links())
        const rows = App.library.clearHistory()
        if (rows.length > 0) Ui.offerUndo(qsTr("History cleared."), () => App.library.restoreRows("history", rows))
    }
    function setHideFinished(hide) {
        App.library.historyView.hideFinished = hide
        App.settings.setValue("history/hideFinished", hide)
    }
    function setKind(kind) {
        App.library.historyView.kind = kind
        App.settings.setValue("history/kind", kind)
    }

    // r is a row of the history: its delegate, or rowAt for the keys
    function hasDetails(provider) { return provider !== "" && App.providers.has(provider) }
    function isMissing(r) { return r.provider !== "" && !App.providers.has(r.provider) }
    function isWatched(r) { return r.watchState === "next" || r.watchState === "caughtUp" || r.watchState === "finished" }
    function playLabelOf(r) {
        if (isMissing(r)) return ""
        switch (r.watchState) {
        case "notStarted": return qsTr("Play")
        case "resume": return qsTr("Resume")
        case "next": return qsTr("Next episode")
        case "finished": return qsTr("Rewatch")
        }
        return ""
    }
    // a titled episode goes by its label and day, a numbered one by its number
    function episodeLineOf(r) {
        return [r.titled ? r.episodeTitle.trim()
                : r.episode < 0 ? qsTr("Not started")
                : r.total > 0 && r.total >= r.episode ? qsTr("Episode %1 of %2").arg(r.episode).arg(r.total)
                : qsTr("Episode %1").arg(r.episode),
                r.titled ? (r.aired > 0 ? Ui.airDay(r.aired) : "") : r.episodeTitle.trim()]
            .filter(part => part.length > 0).join(" · ")
    }
    function stateLineOf(r) {
        if (isMissing(r)) return qsTr("%1 is not available").arg(r.provider)
        switch (r.watchState) {
        case "finished": return qsTr("All watched")
        case "caughtUp": return qsTr("All caught up")
        case "next": return qsTr("Watched")
        case "resume": return r.duration > 0 ? qsTr("%1 left").arg(Ui.spanText(Math.max(60, (1 - r.episodeProgress) * r.duration)))
                                             : qsTr("%1% watched").arg(Math.round(r.episodeProgress * 100))
        }
        return ""
    }
    // a show with a site opens Details; a folder or a pasted video has none, so a click plays it on
    function activateRow(r) {
        if (selecting) toggleSelected(r.link)
        else if (hasDetails(r.provider)) App.openShowInfo(r.link, r.provider, r.title)
        else playRow(r)
    }
    function playRow(r) {
        if (playLabelOf(r) === "") return
        clearSelection()
        App.resumeFromHistory(r.link, r.watchState === "finished")
    }
    function openRowMenu(r, at, fallback) {
        rowMenu.row = { link: r.link, title: r.title, provider: r.provider, watchState: r.watchState }
        if (at) rowMenu.popup(at, 0, at.height + 4)
        else rowMenu.popup(fallback, Ui.sp(60), fallback.height / 2)
    }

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
        function onModelReset() { historyPage.clearSelection() }
        function onFilterTextChanged() { historyPage.clearSelection() }
        function onHideFinishedChanged() { historyPage.clearSelection() }
        function onKindChanged() { historyPage.clearSelection() }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        PageHeader {
            title: qsTr("History")
            subtitle: historyPage.statsShown || historyList.count === 0 ? ""
                    : historyList.count === App.library.historyModel.count
                    ? (historyList.count === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(historyList.count))
                    : qsTr("%1 of %2").arg(historyList.count).arg(App.library.historyModel.count)
            leading: Segmented {
                parts: [{ key: "shows", label: qsTr("Shows"), icon: "history" },
                        { key: "stats", label: qsTr("Stats"), icon: "chart-column" }]
                current: historyPage.statsShown ? "stats" : "shows"
                onPicked: key => historyPage.showStats(key === "stats")
            }

            AppTextField {
                id: searchField
                visible: !historyPage.statsShown && App.library.historyModel.count > 0
                Layout.preferredWidth: Ui.sp(240)
                placeholderText: qsTr("Search history")
                showClearButton: true
                text: App.library.historyView.filterText
                onTextChanged: {
                    App.library.historyView.filterText = text
                    historyList.currentIndex = -1
                    historyList.keyboardActive = false
                }
                Keys.onDownPressed: {
                    historyList.forceActiveFocus()
                    historyList.step(1)
                }
            }
            AppComboBox {
                visible: !historyPage.statsShown && App.library.historyModel.count > 0
                fontSize: Theme.compactSize
                readonly property var kinds: ["", "show", "video", "local"]
                model: [qsTr("All types"), qsTr("Shows"), qsTr("Videos"), qsTr("Local files")]
                currentIndex: Math.max(0, kinds.indexOf(App.library.historyView.kind))
                onActivated: index => historyPage.setKind(kinds[index])
            }
            Chip {
                visible: !historyPage.statsShown && App.library.historyModel.count > 0
                // as tall as the combo and the search beside it
                Layout.preferredHeight: Ui.controlHeight
                interactive: true
                checkable: true
                checked: App.library.historyView.hideFinished
                label: qsTr("Hide finished")
                onClicked: historyPage.setHideFinished(!App.library.historyView.hideFinished)
            }
            IconButton {
                visible: !historyPage.statsShown && App.library.historyModel.count > 0
                enabled: historyList.count > 0
                size: "large"
                iconName: "list-checks"
                active: historyPage.selecting
                tip: historyPage.selecting ? qsTr("Stop selecting") : qsTr("Select")
                onClicked: historyPage.selecting ? historyPage.clearSelection() : (historyPage.selecting = true)
            }
            IconButton {
                id: moreButton
                size: "large"
                iconName: "ellipsis"
                tip: qsTr("More actions")
                onClicked: (historyPage.statsShown ? statsMenu : pageMenu).toggleFrom(moreButton, 0, moreButton.height + 4)
            }
        }

        StatsView {
            id: statsView
            visible: historyPage.statsShown
            Layout.fillWidth: true
            Layout.fillHeight: true
        }

        EmptyState {
            visible: !historyPage.statsShown && historyList.count === 0
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 48
            readonly property bool filtered: searchField.text.trim() !== "" || App.library.historyModel.count > 0
            icon: filtered ? "search" : "history"
            title: searchField.text.trim() !== "" ? qsTr("No results for “%1”").arg(searchField.text.trim())
                 : !filtered ? qsTr("No history yet")
                 : App.library.historyView.hideFinished ? qsTr("No unfinished shows")
                 : ({ show: qsTr("No shows"), video: qsTr("No videos"), local: qsTr("No local files") })[App.library.historyView.kind] ?? ""
            hint: filtered ? "" : qsTr("Episodes you play appear here.")
            actionText: filtered ? qsTr("Show all") : ""
            onActionTriggered: {
                searchField.text = ""
                historyPage.setHideFinished(false)
                historyPage.setKind("")
            }
        }

        ListView {
            id: historyList
            visible: !historyPage.statsShown
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            boundsBehavior: Flickable.StopAtBounds
            // room to scroll the last row out from under the selection bar
            bottomMargin: historyPage.selecting ? selectionBar.height + 14 : 0
            focus: true
            model: App.library.historyView
            reuseItems: true
            Accessible.role: Accessible.List
            Accessible.name: qsTr("History")

            property bool keyboardActive: false
            currentIndex: -1
            keyNavigationEnabled: false

            function step(delta) { moveTo(currentIndex < 0 ? (delta > 0 ? 0 : count - 1) : currentIndex + delta) }
            function moveTo(row) {
                if (count <= 0) return
                keyboardActive = true
                currentIndex = Math.max(0, Math.min(count - 1, row))
                positionViewAtIndex(currentIndex, ListView.Contain)
            }


            ScrollBar.vertical: AppScrollBar {}

            section.property: "day"
            section.criteria: ViewSection.FullString
            section.delegate: Text {
                required property string section
                width: historyList.width
                topPadding: Ui.sp(10)
                bottomPadding: Ui.sp(2)
                text: historyPage.dayLabel(section)
                color: Theme.textSecondary
                font.pixelSize: Ui.sp(Theme.compactSize)
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }

            Keys.onPressed: event => {
                const ctrl = event.modifiers & Qt.ControlModifier
                const shift = event.modifiers & Qt.ShiftModifier
                const page = Math.max(1, Math.floor(height / Ui.sp(96)))
                const row = currentIndex >= 0 ? App.library.historyView.rowAt(currentIndex) : null
                if (event.key === Qt.Key_Down) historyList.step(1)
                else if (event.key === Qt.Key_Up && currentIndex <= 0 && searchField.visible) searchField.forceActiveFocus()
                else if (event.key === Qt.Key_Up) historyList.step(-1)
                else if (event.key === Qt.Key_PageDown) historyList.step(page)
                else if (event.key === Qt.Key_PageUp) historyList.step(-page)
                else if (event.key === Qt.Key_Home) historyList.moveTo(0)
                else if (event.key === Qt.Key_End) historyList.moveTo(count - 1)
                else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && row && !event.isAutoRepeat)
                    shift ? historyPage.playRow(row) : historyPage.activateRow(row)
                else if (event.key === Qt.Key_Space && row && !event.isAutoRepeat) historyPage.toggleSelected(row.link)
                else if (event.key === Qt.Key_Delete && !event.isAutoRepeat && historyPage.selection.length > 0) historyPage.removeSelected()
                else if (event.key === Qt.Key_Delete && !event.isAutoRepeat && row) historyPage.removeLinks([row.link])
                else if (Ui.isMenuKey(event) && row) historyPage.openRowMenu(row, null, historyList.itemAtIndex(currentIndex))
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
                required property int total
                required property string provider
                required property string episodeTitle
                required property real playedAt
                required property bool titled
                required property real aired
                required property real episodeProgress
                required property real duration
                required property string watchState
                required property int libraryType

                width: ListView.view.width - Ui.sp(Theme.scrollbarGutter)
                height: Math.max(84, Ui.sp(88))

                readonly property bool selected: historyPage.selection.indexOf(link) >= 0
                readonly property bool keyed: historyList.keyboardActive && historyList.currentIndex === index
                readonly property bool missing: historyPage.isMissing(row)
                readonly property bool watched: historyPage.isWatched(row)
                readonly property string playLabel: historyPage.playLabelOf(row)
                readonly property string episodeLine: historyPage.episodeLineOf(row)
                readonly property string stateLine: historyPage.stateLineOf(row)

                Accessible.role: Accessible.ListItem
                Accessible.name: title + ", " + episodeLine + (stateLine !== "" ? ", " + stateLine : "")
                Accessible.selected: selected

                Rectangle {
                    id: card
                    anchors.fill: parent
                    radius: 12
                    color: row.selected ? Theme.accentMuted : cardHover.hovered ? Theme.surfaceRaised : Theme.surface
                    border.color: row.selected || row.keyed ? Theme.accent : cardHover.hovered ? Theme.borderStrong : Theme.border
                    border.width: row.keyed ? 2 : 1
                    Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
                }

                HoverHandler { id: cardHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    id: cardTap
                    onTapped: {
                        historyList.forceActiveFocus()
                        historyList.keyboardActive = false
                        const modifiers = cardTap.point.modifiers
                        historyList.currentIndex = row.index
                        if (modifiers & Qt.ShiftModifier) historyPage.selectTo(row.link)
                        else if (modifiers & Qt.ControlModifier) historyPage.toggleSelected(row.link)
                        else historyPage.activateRow(row)
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: historyPage.openRowMenu(row, null, card)
                }

                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 10; topMargin: 8; bottomMargin: 8 }
                    spacing: 12

                    AppCheckBox {
                        visible: historyPage.selecting
                        checked: row.selected
                        Accessible.name: qsTr("Select %1").arg(row.title)
                        onToggled: historyPage.toggleSelected(row.link)
                    }

                    CoverTile {
                        Layout.preferredWidth: Ui.sp(50)
                        Layout.preferredHeight: Ui.sp(70)
                        source: row.cover
                        opacity: row.missing ? 0.5 : 1
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Ui.sp(4)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: row.title
                                color: row.missing ? Theme.textSecondary : Theme.textPrimary
                                font.pixelSize: Ui.sp(Theme.bodySize)
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                Layout.maximumWidth: Math.ceil(implicitWidth)
                                Layout.fillWidth: true
                            }
                            // a library show names its list
                            Chip {
                                visible: row.libraryType >= 0
                                compact: true
                                tint: Theme.libraryTypeColor(Math.max(0, row.libraryType))
                                label: Ui.libraryTypeNames[row.libraryType] ?? ""
                            }
                            Item { Layout.fillWidth: true }
                        }
                        Text {
                            text: row.episodeLine
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            color: Theme.textSecondary
                            font.pixelSize: Ui.sp(Theme.compactSize)
                        }
                        // here, the time keeps its place with or without a play button
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            visible: row.stateLine !== "" || row.playedAt > 0
                            Rectangle {
                                visible: !row.missing && row.watchState !== "notStarted"
                                Layout.preferredWidth: Ui.sp(120)
                                Layout.preferredHeight: 4
                                radius: 2
                                color: Theme.surfaceAlt
                                Rectangle {
                                    width: parent.width * (row.watched ? 1 : Math.max(0, Math.min(1, row.episodeProgress)))
                                    height: parent.height
                                    radius: 2
                                    color: row.watched ? Theme.success : Theme.accent
                                }
                            }
                            Text {
                                text: row.stateLine
                                visible: text !== ""
                                color: row.missing ? Theme.textDanger : Theme.textMuted
                                font.pixelSize: Ui.sp(Theme.captionSize)
                                elide: Text.ElideRight
                                // the layout rounds widths down to whole pixels, which would cut the last letter
                                Layout.maximumWidth: Math.ceil(implicitWidth)
                                Layout.fillWidth: true
                            }
                            Text {
                                id: playedText
                                visible: row.playedAt > 0
                                text: (row.stateLine !== "" ? "· " : "")
                                      + new Date(row.playedAt * 1000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                                color: Theme.textMuted
                                font.pixelSize: Ui.sp(Theme.captionSize)
                                font.features: { "tnum": 1 }
                                HoverHandler { id: playedHover }
                                Loader {
                                    active: playedHover.hovered
                                    sourceComponent: AppToolTip {
                                        parent: playedText
                                        text: qsTr("Played %1").arg(new Date(row.playedAt * 1000).toLocaleString(Qt.locale(), Locale.LongFormat))
                                        visible: true
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }

                    AppButton {
                        visible: row.playLabel !== ""
                        compact: true
                        text: row.playLabel
                        onClicked: historyPage.playRow(row)
                    }
                    IconButton {
                        iconName: "trash-2"
                        destructive: true
                        tip: qsTr("Remove from History")
                        accessibleName: qsTr("Remove %1 from History").arg(row.title)
                        onClicked: historyPage.removeLinks([row.link])
                    }
                    IconButton {
                        id: rowMore
                        iconName: "ellipsis"
                        tip: qsTr("More actions")
                        accessibleName: qsTr("More actions for %1").arg(row.title)
                        onClicked: historyPage.openRowMenu(row, rowMore, card)
                    }
                }
            }
        }
    }

    Card {
        id: selectionBar
        visible: historyPage.selecting && !historyPage.statsShown
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 14 }
        width: Math.min(selectionRow.implicitWidth + 16, parent.width - 48)
        height: Ui.toolbarHeight

        RowLayout {
            id: selectionRow
            anchors { fill: parent; margins: 6 }
            spacing: 6

            Text {
                text: historyPage.selection.length === 0 ? qsTr("Pick shows") : qsTr("%1 selected").arg(historyPage.selection.length)
                font.pixelSize: Ui.sp(Theme.compactSize)
                color: Theme.textPrimary
                verticalAlignment: Qt.AlignVCenter
                Layout.fillHeight: true
                Layout.leftMargin: 8
                Layout.rightMargin: 4
            }
            AppButton {
                text: qsTr("Select all")
                compact: true
                secondary: true
                Layout.fillHeight: true
                onClicked: historyPage.selectAll()
            }
            AppButton {
                text: qsTr("Remove")
                compact: true
                secondary: true
                enabled: historyPage.selection.length > 0
                contentItemTextColor: Theme.textDanger
                Layout.fillHeight: true
                onClicked: historyPage.removeSelected()
            }
            IconButton {
                iconName: "x"
                tip: qsTr("Clear selection")
                Layout.fillHeight: true
                onClicked: historyPage.clearSelection()
            }
        }
    }

    AppMenu {
        id: rowMenu
        modal: true
        // read when the menu opens, so a row that moves under it does not change what it acts on
        property var row: ({ link: "", title: "", provider: "" })
        readonly property string playLabel: historyPage.playLabelOf(row)

        Action {
            property bool shown: rowMenu.playLabel !== ""
            icon.name: "play"
            text: rowMenu.playLabel
            onTriggered: historyPage.playRow(rowMenu.row)
        }
        Action {
            property bool shown: historyPage.hasDetails(rowMenu.row.provider)
            icon.name: "details"
            text: qsTr("Details")
            onTriggered: App.openShowInfo(rowMenu.row.link, rowMenu.row.provider, rowMenu.row.title)
        }
        Action {
            property bool shown: !historyPage.isMissing(rowMenu.row)
            icon.name: rowMenu.row.provider === "" ? "folder" : "link"
            text: rowMenu.row.provider === "" ? qsTr("Copy path") : qsTr("Copy link")
            onTriggered: App.copyToClipboard(rowMenu.row.link)
        }
        Action {
            icon.name: "copy"
            text: qsTr("Copy title")
            onTriggered: App.copyToClipboard(rowMenu.row.title)
        }
        Action {
            icon.name: "globe"
            text: qsTr("Search the web")
            onTriggered: Ui.searchWeb(rowMenu.row.title)
        }
        Action {
            property bool destructive: true
            icon.name: "trash-2"
            text: qsTr("Remove from History")
            onTriggered: historyPage.removeLinks([rowMenu.row.link])
        }
    }

    AppMenu {
        id: pageMenu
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

    AppMenu {
        id: statsMenu
        modal: true
        Action {
            property bool destructive: true
            icon.name: "trash-2"
            text: qsTr("Clear stats")
            onTriggered: statsView.clearStats()
        }
    }
}
