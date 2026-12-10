pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: libraryPage

    component Part: Text { color: Theme.textMuted; font.pixelSize: Ui.tp(Theme.captionSize) }
    component Choices: Flow {
        id: choices
        property alias names: each.model
        property int current
        signal picked(int index)
        Layout.fillWidth: true
        Layout.bottomMargin: Ui.sp(6)
        spacing: Ui.sp(7)
        Repeater {
            id: each
            delegate: Chip {
                required property int index
                required property string modelData
                label: modelData
                interactive: true
                checkable: true
                checked: index === choices.current
                onClicked: choices.picked(index)
            }
        }
    }

    function dragIndex(source, propertyName) {
        if (!source)
            return -1;
        const value = source[propertyName];
        return typeof value === "number" ? value : -1;
    }
    function dragText(source, propertyName) { return source ? String(source[propertyName] ?? "") : ""; }
    function putBack(source) {
        if (source && typeof source["putBack"] === "function")
            source["putBack"]();
    }

    property var selection: []
    property string anchorLink: ""
    // the Select button turns this on with nothing picked yet; a plain click then picks
    property bool selecting: false
    // the arrow at the foot has a strip of its own beside the cards
    readonly property real side: Math.max(Ui.pageMargin, scrollNav.width + Ui.sp(16))
    readonly property bool badPattern: App.libraryModel.useRegex && !App.libraryModel.isValidPattern(App.libraryModel.titleFilter)

    // where each list was left, for the visit
    property var places: ({})

    function turnList(change) {
        fade.turn(() => {
            const grid = libraryGridView
            const at = grid.contentY - grid.originY + banner.held
            banner.held = 0
            if (!App.library.searchAllLists) places[App.library.libraryType] = at
            change()
            const head = banner.height - banner.kept + banner.trail
            const kept = places[App.library.libraryType] ?? Math.min(at, head)
            const settle = () => {
                // releases what a filter of the other list held scrolled away
                banner.held = 0
                grid.forceLayout()
                // while the tabs are in sight they stand still
                grid.contentY = grid.originY + (at < head && kept < head ? at : kept)
                grid.returnToBounds()
            }
            settle()
            // after whatever the change itself queued
            Qt.callLater(settle)
        })
    }

    function openList(type) {
        if (!App.library.searchAllLists && type === App.library.libraryType) return
        turnList(() => {
            // through the model, since writing the field would cut its binding
            App.libraryModel.titleFilter = ""
            App.library.libraryType = type
        })
    }

    function refilter(type, unwatched, change) {
        fade.turn(() => {
            banner.hold(App.libraryModel.titleFilter !== "" || type > 0 || unwatched ? "filtered" : "")
            change()
        })
    }

    function clearSelection() {
        selection = []
        anchorLink = ""
        selecting = false
    }

    function toggleSelected(link) {
        // the grid's cursor can sit past the end after the list shrinks
        if (!link) return
        const at = selection.indexOf(link)
        selection = at >= 0 ? selection.filter(picked => picked !== link) : selection.concat([link])
        anchorLink = link
        selecting = true
    }

    function selectTo(link) {
        const range = App.libraryModel.linksBetween(anchorLink, link)
        if (range.length === 0) return toggleSelected(link)
        selection = selection.concat(range.filter(picked => selection.indexOf(picked) < 0))
        selecting = true
    }

    function picked() { return App.libraryModel.inViewOrder(selection) }

    function selectAll() {
        const links = []
        for (let i = 0; i < libraryGridView.count; ++i) links.push(App.libraryModel.linkAt(i))
        selection = links
        anchorLink = links.length > 0 ? links[links.length - 1] : ""
        selecting = links.length > 0
    }

    // a move takes shows out of the list in view, so it offers Undo
    function offerMoveUndo(rows, type) {
        if (rows.length === 0) return
        const list = Ui.libraryTypeNames[type]
        Ui.offerUndo(rows.length === 1 ? qsTr("Moved “%1” to %2.").arg(rows[0].title).arg(list)
                                       : qsTr("Moved %1 shows to %2.").arg(rows.length).arg(list),
                     () => App.library.restoreRows("shows", rows))
    }

    function moveSelected(type) {
        const links = picked()
        // cleared first, or the selection is worked out anew for each show that leaves
        clearSelection()
        offerMoveUndo(App.library.changeLibraryType(links, type), type)
    }

    function queueSelected() {
        for (const link of picked()) App.appendToPlaylists(App.library.indexOf(link), true, false)
        clearSelection()
    }

    function each(act) {
        const links = picked()
        clearSelection()
        act(links)
    }

    function removeSelected(links) {
        const going = links ?? picked()
        clearSelection()
        Ui.removeFromLibrary(going, Ui.cardsOf(libraryGridView, going))
    }

    function moveCard(link, to) {
        const from = App.library.indexOf(link)
        if (from < 0 || to < 0 || from === to) return
        // keeps the scroll, as the grid would follow the moved card or its first row's cards
        const grid = libraryGridView
        const scrolled = grid.contentY - grid.originY
        const cursor = grid.currentIndex
        grid.currentIndex = -1
        App.library.move(link, to)
        grid.forceLayout()
        grid.currentIndex = cursor
        grid.contentY = grid.originY + scrolled
    }

    // shows with new episodes, re-read on showing as they mostly arrive on another page
    property var fresh: App.library.freshShows()
    onVisibleChanged: {
        if (!visible) return
        fresh = App.library.freshShows()
        looked()
    }
    Component.onCompleted: if (visible) looked()
    // what is new in the list on screen has been seen with it
    function looked() {
        if (Ui.newEpisodeLinks.length === 0 || App.library.searchAllLists) return
        const types = Ui.newEpisodeLinks.map(link => App.library.libraryTypeOf(link))
        Ui.newEpisodeLinks = Ui.newEpisodeLinks.filter((link, at) => types[at] >= 0 && types[at] !== App.library.libraryType)
    }

    function clearFilters() {
        App.libraryModel.titleFilter = ""
        App.libraryModel.typeFilter = 0
        App.libraryModel.hasUnwatchedEpisodesOnly = false
        App.libraryModel.useRegex = false
        App.libraryModel.caseSensitive = false
        banner.hold("")
    }

    Connections {
        target: App.libraryModel
        function onTypeFilterChanged() { libraryPage.clearSelection() }
        function onTitleFilterChanged() { libraryPage.clearSelection() }
        function onHasUnwatchedEpisodesOnlyChanged() { libraryPage.clearSelection() }
        function onModelReset() {
            libraryPage.clearSelection()
            // a reload drops a dragged card before its release would stop the scrolling
            autoScrollTimer.stop()
        }
        function onRowsRemoved() {
            libraryPage.selection = libraryPage.picked()
            stir.restart()
        }
        function onRowsInserted() { stir.restart() }
        function onRowsMoved() { stir.restart() }
    }
    Connections {
        target: App.library
        function onLibraryTypeChanged() {
            libraryPage.clearSelection()
            if (libraryPage.visible) libraryPage.looked()
        }
        function onSearchAllListsChanged() { if (libraryPage.visible) libraryPage.looked() }
        function onNotificationsChanged() { libraryPage.fresh = App.library.freshShows() }
        function onOngoingChanged() { libraryPage.fresh = App.library.freshShows() }
    }

    HoverHandler {
        cursorShape: Qt.ArrowCursor
    }

    Keys.onPressed: event => {
        const action = App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers));
        if (action === "reload" || (action === "toggleWatched" && !titleFilterTextField.activeFocus)) {
            const at = App.libraryModel.linkAt(libraryGridView.currentIndex);
            if (event.isAutoRepeat) {}
            else if (action === "reload") App.library.refreshAllUnwatched();
            else if (libraryPage.selection.length > 0) libraryPage.each(links => App.markWatched(links));
            else if (at) App.markWatched([at]);
            event.accepted = true;
            return;
        }
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
            if (!titleFilterTextField.activeFocus) {
                libraryPage.selectAll();
                event.accepted = true;
            }
            return;
        }
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)) {
            const step = event.key === Qt.Key_PageDown ? 1 : -1;
            libraryPage.turnList(() => {
                // through the model, since writing the field would cut its binding
                App.libraryModel.titleFilter = "";
                App.library.cycleDisplayLibraryType(step);
            });
            event.accepted = true;
            return;
        }
        if (Ui.isMenuKey(event) && libraryGridView.currentIndex >= 0 && !titleFilterTextField.activeFocus) {
            libraryGridView.menuKeyPressed(libraryGridView.currentIndex);
            event.accepted = true;
            return;
        }
        if (event.modifiers & Qt.ControlModifier) return;
        if (event.isAutoRepeat && [Qt.Key_Delete, Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key)
                && !titleFilterTextField.activeFocus) {
            event.accepted = true;
            return;
        }
        switch (event.key) {
        case Qt.Key_Delete:
            if (titleFilterTextField.activeFocus) break;
            if (libraryPage.selection.length > 0) {
                libraryPage.removeSelected();
                event.accepted = true;
            } else if (libraryGridView.currentIndex >= 0) {
                libraryPage.removeSelected([App.libraryModel.linkAt(libraryGridView.currentIndex)]);
                event.accepted = true;
            }
            break;
        case Qt.Key_Slash:
            titleFilterTextField.forceActiveFocus();
            event.accepted = true;
            break;
        case Qt.Key_Home:
        case Qt.Key_End:
        case Qt.Key_PageUp:
        case Qt.Key_PageDown:
            event.accepted = libraryGridView.moveCursor(event.key);
            break;
        case Qt.Key_Escape:
            if (!libraryPage.activeFocus) {
                libraryPage.forceActiveFocus();
                event.accepted = true;
            } else if (libraryPage.selecting) {
                libraryPage.clearSelection();
                event.accepted = true;
            }
            break;
        case Qt.Key_Space:
            if (libraryGridView.currentIndex >= 0) {
                libraryPage.toggleSelected(App.libraryModel.linkAt(libraryGridView.currentIndex));
                event.accepted = true;
            }
            break;
        case Qt.Key_Left:
        case Qt.Key_Right:
            if (titleFilterTextField.activeFocus) break;
            // fall through
        case Qt.Key_Up:
        case Qt.Key_Down:
            if (!titleFilterTextField.activeFocus) libraryPage.forceActiveFocus(Qt.TabFocusReason);
            libraryGridView.moveCursor(event.key);
            event.accepted = true;
            break;
        case Qt.Key_Enter:
        case Qt.Key_Return:
            if (libraryGridView.currentIndex >= 0) {
                App.loadShow(App.libraryModel.mapToAbsoluteIndex(libraryGridView.currentIndex), true);
                event.accepted = true;
            }
            break;
        }
    }

    PageTop {
        id: banner
        scene: "library"
        title: qsTr("Library")
        view: libraryGridView
        trail: lists.height + Ui.sp(Theme.look.pageTop.lists)
        barTitle: (App.library.searchAllLists ? qsTr("All lists") : Ui.libraryTypeNames[App.library.libraryType] ?? "") + "  " + libraryGridView.count
        Loader { anchors.fill: parent; active: Theme.look.pageTop.counted; sourceComponent: Item { PageTitle { text: banner.title } } }
    }

    Item {
        id: shelf
        readonly property real reach: Ui.sp(Theme.look.pageTop.lists)
        anchors { left: parent.left; right: parent.right }
        y: Math.max(banner.kept, banner.height - banner.gone + reach)
        z: 5.5
        height: Math.max(0, banner.below - y)
        clip: lists.y < 0
        visible: height > 0
        TabStrip {
            id: lists
            raised: true
            lead: Ui.sp(Theme.look.pageTop.listsLeft)
            y: banner.height + shelf.reach - banner.away - shelf.y
            width: parent.width
            // counted anew as the list on screen changes; a search looks through all of them
            parts: {
                void App.library.displayedCount
                const fresh = Ui.newEpisodeLinks.map(link => App.library.libraryTypeOf(link))
                return Ui.libraryTypeOrder.map(type => ({ key: String(type), label: Ui.libraryTypeNames[type], icon: Ui.libraryTypeIcons[type],
                                                          count: String(App.library.count(type)), longest: "999", fresh: fresh.filter(at => at === type).length }))
            }
            current: App.library.searchAllLists ? "" : String(App.library.libraryType)
            onPicked: key => libraryPage.openList(Number(key))
        }
    }

    Item {
        id: toolRow
        anchors { left: parent.left; right: parent.right; leftMargin: Ui.pageMargin; rightMargin: libraryPage.side }
        y: banner.below + Ui.sp(14)
        z: 4
        height: Ui.controlHeight
        // the cards that lie behind the tools are out of the pointer's reach
        MouseArea { anchors { fill: parent; margins: -Ui.sp(14); rightMargin: -libraryPage.side } acceptedButtons: Qt.AllButtons; hoverEnabled: true }
        readonly property real needed: Ui.sp(210) + chosen.implicitWidth + unwatchedChip.implicitWidth + viewWords.advanceWidth + selectWidth + 5 * Ui.controlHeight + Ui.sp(150)
        readonly property real selectWidth: Math.ceil(Math.max(selectWords.advanceWidth, cancelWords.advanceWidth))
        readonly property bool tight: width < needed
        TextMetrics { id: viewWords; font: selectButton.font; text: qsTr("View") }
        TextMetrics { id: selectWords; font: selectButton.font; text: qsTr("Select") }
        TextMetrics { id: cancelWords; font: selectButton.font; text: qsTr("Cancel") }

        RowLayout {
            anchors.fill: parent
            spacing: Ui.sp(8)

            AppTextField {
                id: titleFilterTextField
                Layout.fillWidth: true
                Layout.minimumWidth: Ui.sp(150)
                Layout.preferredWidth: Ui.sp(460)
                Layout.maximumWidth: Ui.sp(460)
                iconName: "search"
                showClearButton: true
                color: libraryPage.badPattern ? Theme.textDanger : Theme.textPrimary
                placeholderText: qsTr("Search all lists")
                text: App.libraryModel.titleFilter
                onTextChanged: {
                    const searching = text !== ""
                    if (App.libraryModel.titleFilter === text && App.library.searchAllLists === searching) return
                    banner.hold(searching || App.libraryModel.typeFilter > 0 || App.libraryModel.hasUnwatchedEpisodesOnly ? "filtered" : "")
                    App.library.searchAllLists = searching
                    App.libraryModel.titleFilter = text
                }
                onAccepted: {
                    const at = libraryGridView.currentIndex
                    if (at >= 0 || (text !== "" && libraryGridView.count > 0))
                        App.loadShow(App.libraryModel.mapToAbsoluteIndex(Math.max(0, at)), true)
                }
                switches: Repeater {
                    model: [{ label: ".*", tip: qsTr("Regular expression") }, { label: "Aa", tip: qsTr("Match case") }]
                    delegate: Chip {
                        id: toggle
                        required property var modelData
                        required property int index
                        height: Ui.sp(28)
                        width: Ui.sp(34)
                        label: modelData.label
                        interactive: true
                        checkable: true
                        checked: index === 0 ? App.libraryModel.useRegex : App.libraryModel.caseSensitive
                        Accessible.name: modelData.tip
                        onClicked: {
                            if (index === 0) App.libraryModel.useRegex = !checked
                            else App.libraryModel.caseSensitive = !checked
                        }
                        Tip { text: toggle.modelData.tip; visible: toggle.hovered || toggle.activeFocus }
                    }
                }
            }
            Chip {
                id: unwatchedChip
                Layout.preferredHeight: Ui.controlHeight
                label: qsTr("Unwatched")
                interactive: true
                checkable: true
                enabled: !App.library.searchAllLists
                checked: enabled && App.libraryModel.hasUnwatchedEpisodesOnly
                onClicked: {
                    const on = !checked
                    libraryPage.refilter(App.libraryModel.typeFilter, on, () => App.libraryModel.hasUnwatchedEpisodesOnly = on)
                }
                Tip { text: qsTr("Only shows with unwatched episodes"); visible: unwatchedChip.hovered }
            }
            AppButton {
                id: viewButton
                secondary: true
                iconName: "sliders-horizontal"
                text: qsTr("View")
                wordless: toolRow.tight
                tip: qsTr("Poster size, type, order, grid or rows")
                onClicked: viewCard.made().toggle()
                Rectangle {
                    visible: App.libraryModel.typeFilter > 0 && !App.library.searchAllLists
                    x: parent.width - width * 0.7
                    y: -width * 0.3
                    width: Ui.sp(11)
                    height: width
                    radius: width / 2
                    color: Theme.accent
                    border { width: 1.5; color: Theme.pal.paper }
                }

                Later {
                    id: viewCard
                    anchors.fill: parent
                    AppPopup {
                        id: viewing
                        toggledByParent: true
                        focus: true
                        y: viewButton.height + Ui.sp(6) + Ui.hang
                        width: Ui.sp(390)
                        margins: Ui.sp(8)
                        padding: Ui.sp(16)
                        contentItem: Flickable {
                            id: viewScroll
                            implicitHeight: Math.min(viewColumn.implicitHeight, viewing.tallest)
                            contentHeight: viewColumn.implicitHeight
                            clip: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: AppScrollBar {}
                            ColumnLayout {
                                id: viewColumn
                                width: viewScroll.width - (viewColumn.implicitHeight > viewing.tallest ? Ui.sp(Theme.scrollbarGutter) : 0)
                                spacing: Ui.sp(8)
                                Part { text: qsTr("Poster size") }
                                Item {
                                    Layout.fillWidth: true
                                    Layout.bottomMargin: Ui.sp(6)
                                    implicitHeight: posters.implicitHeight
                                    PosterSize {
                                        id: posters
                                        anchors.fill: parent
                                        enabled: !App.settings.libraryRows
                                        opacity: enabled ? 1 : 0.42
                                    }
                                    HoverHandler { id: postersHover; enabled: App.settings.libraryRows }
                                    Tip { visible: postersHover.hovered; text: qsTr("Rows have one size") }
                                }
                                Part { text: qsTr("Type") }
                                // a search looks through everything there is
                                Choices {
                                    enabled: !App.library.searchAllLists
                                    names: Ui.showTypeNames
                                    current: enabled ? App.libraryModel.typeFilter : 0
                                    onPicked: index => libraryPage.refilter(index, App.libraryModel.hasUnwatchedEpisodesOnly,
                                                                            () => App.libraryModel.typeFilter = index)
                                }
                                Part { text: qsTr("Order") }
                                Choices {
                                    names: [qsTr("My order"), qsTr("A-Z"), qsTr("Most unwatched"), qsTr("Recently watched")]
                                    current: App.libraryModel.sortMode
                                    onPicked: index => fade.turn(() => App.libraryModel.sortMode = index)
                                }
                                Part { text: qsTr("Show as") }
                                Segmented {
                                    parts: [{ key: "grid", label: qsTr("Grid"), icon: "layout-grid" }, { key: "rows", label: qsTr("Rows"), icon: "list" }]
                                    current: App.settings.libraryRows ? "rows" : "grid"
                                    onPicked: key => fade.turn(() => App.settings.libraryRows = key === "rows")
                                }
                            }
                        }
                    }
                }
            }
            Item { Layout.fillWidth: true; Layout.preferredWidth: 0; Layout.leftMargin: -Ui.sp(8) }
            Text {
                id: chosen
                visible: !toolRow.tight && text !== ""
                Layout.rightMargin: Ui.sp(8)
                text: App.library.searchAllLists ? (libraryGridView.count === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(libraryGridView.count))
                    : libraryGridView.count !== App.library.displayedCount ? qsTr("%1 of %2").arg(libraryGridView.count).arg(App.library.displayedCount) : ""
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
            IconButton {
                size: "large"
                iconName: "refresh-cw"
                busy: App.library.busy
                tip: Ui.tipWithKey(qsTr("Refresh unwatched counts"), "reload")
                onClicked: App.library.refreshAllUnwatched()
            }
            IconButton {
                size: "large"
                iconName: "dices"
                tip: qsTr("What shall I watch?")
                onClicked: Ui.pickTonight()
            }
            IconButton {
                id: scheduleButton
                size: "large"
                iconName: "calendar"
                tip: qsTr("Airing schedule")
                onClicked: schedulePopup.made().toggle()

                Later {
                    id: schedulePopup
                    anchors.fill: parent
                    AppPopup {
                        id: agenda
                        toggledByParent: true
                        focus: true
                        property var shows: []
                        x: scheduleButton.width - width
                        y: scheduleButton.height + Ui.sp(6) + Ui.hang
                        width: Ui.sp(380)
                        margins: Ui.sp(8)
                        padding: Ui.sp(14)
                        onAboutToShow: shows = App.library.airingSchedule()

                        function dayOf(at) {
                            const days = Ui.daysTo(at)
                            return days === 0 ? qsTr("Today") : days === 1 ? qsTr("Tomorrow") : Ui.dateText(at, "weekday")
                        }

                        contentItem: Flickable {
                            implicitHeight: Math.min(scheduleColumn.implicitHeight, Ui.sp(420), agenda.tallest)
                            contentHeight: scheduleColumn.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: AppScrollBar {}

                            Column {
                                id: scheduleColumn
                                width: parent.width
                                spacing: 2
                                readonly property real timeWidth: { void timeMetrics.font; return Math.ceil(Math.max(timeMetrics.advanceWidth(Ui.clockText(new Date(2000, 0, 1, 22, 0))), timeMetrics.advanceWidth(qsTr("Guess")))) }
                                FontMetrics { id: timeMetrics; font.pixelSize: Ui.tp(Theme.metadataSize) }

                                Text {
                                    visible: agenda.shows.length === 0
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    padding: 6
                                    text: qsTr("No shows scheduled. Shows in Watching appear after the next refresh, once their "
                                               + "next episode is known or can be guessed.")
                                    color: Theme.textMuted
                                    font.pixelSize: Ui.tp(Theme.bodySize)
                                }
                                Repeater {
                                    model: agenda.shows
                                    delegate: Column {
                                        id: scheduleEntry
                                        required property var modelData
                                        required property int index
                                        readonly property string day: agenda.dayOf(modelData.at)
                                        width: scheduleColumn.width

                                        Text {
                                            visible: scheduleEntry.index === 0
                                                     || agenda.dayOf(agenda.shows[scheduleEntry.index - 1].at) !== scheduleEntry.day
                                            text: scheduleEntry.day
                                            topPadding: scheduleEntry.index === 0 ? 2 : 10
                                            bottomPadding: 4
                                            leftPadding: 6
                                            color: Theme.textMuted
                                            font.pixelSize: Ui.tp(Theme.metadataSize)
                                        }
                                        ListRow {
                                            id: scheduleRow
                                            width: parent.width
                                            height: Ui.controlHeight
                                            hovered: scheduleHover.hovered
                                            keyed: activeFocus
                                            function open() {
                                                agenda.close()
                                                App.openShowInfo(scheduleEntry.modelData.link, scheduleEntry.modelData.provider,
                                                                 scheduleEntry.modelData.title)
                                            }
                                            activeFocusOnTab: true
                                            Keys.onSpacePressed: open()
                                            Keys.onReturnPressed: open()
                                            Keys.onEnterPressed: open()
                                            Accessible.role: Accessible.Button
                                            Accessible.name: scheduleEntry.modelData.title
                                            Accessible.onPressAction: open()
                                            HoverHandler { id: scheduleHover; cursorShape: Qt.PointingHandCursor }
                                            TapHandler { onTapped: scheduleRow.open() }
                                            RowLayout {
                                                anchors { fill: parent; leftMargin: 6; rightMargin: 8 }
                                                spacing: 10
                                                Text {
                                                    Layout.minimumWidth: scheduleColumn.timeWidth
                                                    text: scheduleEntry.modelData.guess ? qsTr("Guess") : Ui.clockText(scheduleEntry.modelData.at)
                                                    color: scheduleEntry.modelData.guess ? Theme.textMuted : Theme.textAccent
                                                    font.pixelSize: Ui.tp(Theme.metadataSize)
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: scheduleEntry.modelData.title
                                                    elide: Text.ElideRight
                                                    color: Theme.textPrimary
                                                    font.pixelSize: Ui.tp(Theme.bodySize)
                                                }
                                                Text {
                                                    // an episode number guessed from a count of rows is not shown
                                                    visible: !scheduleEntry.modelData.guess && scheduleEntry.modelData.episode > 0
                                                    text: qsTr("E%1").arg(scheduleEntry.modelData.episode)
                                                    color: Theme.textMuted
                                                    font.pixelSize: Ui.tp(Theme.metadataSize)
                                                }
                                            }
                                        }
                                    }
                                }
                                Text {
                                    visible: agenda.shows.some(show => show.guess)
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    leftPadding: 6
                                    topPadding: 8
                                    text: qsTr("A guess goes by the show's usual days or its announced date.")
                                    color: Theme.textMuted
                                    font.pixelSize: Ui.tp(Theme.captionSize)
                                }
                            }
                        }
                    }
                }
            }
            AppButton {
                id: selectButton
                Layout.leftMargin: Ui.sp(8)
                Layout.preferredHeight: Ui.controlHeight
                Layout.preferredWidth: wordless ? implicitWidth
                                       : implicitWidth + toolRow.selectWidth - Math.ceil((libraryPage.selecting ? cancelWords : selectWords).advanceWidth)
                enabled: libraryGridView.count > 0
                flat: true
                iconName: "list-checks"
                text: libraryPage.selecting ? qsTr("Cancel") : qsTr("Select")
                wordless: toolRow.tight
                onClicked: libraryPage.selecting ? libraryPage.clearSelection() : libraryPage.selecting = true
            }
        }
    }

    PageRoom {
        id: room
        starts: toolRow.y + toolRow.height + Ui.sp(2)
        view: libraryGridView
    }

    CrossFade { id: fade; of: room }

    Timer {
        id: autoScrollTimer
        interval: 16
        repeat: true
        property int direction: 0
        onTriggered: libraryGridView.contentY = Math.max(libraryGridView.originY,
                                                         Math.min(scrollNav.foot, libraryGridView.contentY + 8 * direction))
    }

    MediaGridView {
        id: libraryGridView
        parent: room.still
        covered: banner.kept + Ui.sp(16) + toolRow.height
        pulled: viewCard.up
        focusPolicy: Qt.NoFocus

        // at is the card when a key opened the menu
        signal contextMenuRequested(string link, int libraryType, string title, string provider, Item at)
        signal menuKeyPressed(int row)
        rows: App.settings.libraryRows

        x: Ui.pageMargin
        width: libraryPage.width - Ui.pageMargin - libraryPage.side + gap
        height: libraryPage.height
        // room for the painted top and tools, and for a card's hover lift below them
        header: Item { width: 1; height: banner.room + Ui.sp(14) + toolRow.height + Ui.sp(14) }
        footer: Item { width: 1; height: Math.max(Ui.sp(20), selectionBar.room) }

        Component.onCompleted: positionViewAtBeginning()

        ScrollKeeper { id: libraryPlace; target: App.libraryModel; view: libraryGridView }

        Connections {
            target: App.library
            function onLibraryTypeChanged() {
                libraryPlace.drop()
                libraryGridView.positionViewAtBeginning()
            }
        }

        onContextMenuRequested: (link, libraryType, title, provider, at) => {
            const menu = contextMenu.made();
            menu.links = libraryPage.selection.length > 1 && libraryPage.selection.includes(link) ? libraryPage.picked() : [link];
            menu.link = link;
            menu.libraryType = libraryType;
            menu.showTitle = title;
            menu.provider = provider;
            menu.pageUrl = App.showUrl(App.library.indexOf(link), true);
            if (at) menu.popup(at, at.width / 2, at.height / 2);
            else menu.popup();
        }

        // Qt also glides in every card of a first layout, from a place without the page head
        Timer { id: stir; interval: 500 }
        displaced: Transition {
            enabled: stir.running
            NumberAnimation {
                properties: "x,y"
                duration: Theme.dur(200)
                easing.type: Easing.OutCubic
            }
        }

        ScrollBar.vertical: AppScrollBar {
            parent: libraryPage
            visible: libraryGridView.count > 0
            x: libraryPage.width - width - Ui.sp(6)
            y: Ui.barHeight
            z: 4.5
            height: libraryPage.height - y - (scrollNav.visible ? scrollNav.height + Ui.sp(28) + Ui.miniRoom : 0)
        }

        model: DelegateModel {
            id: visualModel
            model: App.libraryModel

            delegate: DropArea {
                id: dropCell
                keys: ["app/library-card"]
                width: libraryGridView.cellWidth
                height: libraryGridView.cellHeight
                required property string title
                required property string cover
                required property int index
                required property int unwatchedEpisodes
                required property int totalEpisodes
                required property string provider
                required property int libraryType
                required property string link

                opacity: Ui.returning.includes(link) ? 0 : 1
                property int visualIndex: DelegateModel.itemsIndex
                readonly property bool selected: libraryPage.selection.indexOf(dropCell.link) >= 0
                readonly property bool keyed: GridView.isCurrentItem && (libraryPage.activeFocus || titleFilterTextField.activeFocus)
                readonly property real watchedShare: totalEpisodes > 0 && unwatchedEpisodes >= 0 ? 1 - unwatchedEpisodes / totalEpisodes : -1

                function activate(mouse) {
                    const at = App.libraryModel.mapToAbsoluteIndex(dropCell.index);
                    if (mouse.button === Qt.LeftButton && (mouse.modifiers & Qt.ShiftModifier))
                        libraryPage.selectTo(dropCell.link);
                    else if (mouse.button === Qt.LeftButton && ((mouse.modifiers & Qt.ControlModifier) || libraryPage.selecting))
                        libraryPage.toggleSelected(dropCell.link);
                    else if (mouse.button === Qt.LeftButton)
                        App.loadShow(at, true);
                    else if (mouse.button === Qt.RightButton)
                        libraryGridView.contextMenuRequested(dropCell.link, dropCell.libraryType, dropCell.title, dropCell.provider, null);
                    else if (mouse.button === Qt.MiddleButton)
                        App.appendToPlaylists(at, true, false);
                }
                function play() { App.appendToPlaylists(App.libraryModel.mapToAbsoluteIndex(dropCell.index), true, true) }
                Connections {
                    target: libraryGridView
                    function onMenuKeyPressed(row) {
                        if (row === dropCell.index)
                            libraryGridView.contextMenuRequested(dropCell.link, dropCell.libraryType, dropCell.title,
                                                                 dropCell.provider, dropCell);
                    }
                }

                onEntered: function (drag) {
                    let from = libraryPage.dragIndex(drag.source, "visualIndex");
                    let to = dropCell.visualIndex;
                    if (from >= 0 && from !== to) {
                        stir.restart();
                        visualModel.items.move(from, to);
                    }
                }

                onDropped: function (drop) {
                    // the dragged card already sits in place, while the drop's target card may have moved aside
                    const to = App.libraryModel.mapToAbsoluteIndex(libraryPage.dragIndex(drop.source, "visualIndex"));
                    const link = libraryPage.dragText(drop.source, "showLink");
                    // the shown order goes back first, or the model's move lands on top of the preview's
                    libraryPage.putBack(drop.source);
                    libraryPage.moveCard(link, to);
                }

                Item {
                    id: dragBox
                    width: libraryGridView.tileWidth
                    height: dropCell.height
                    opacity: dropCell.containsDrag && dropCell.drag.source !== dragBox ? 0.7 : 1

                    property int visualIndex: dropCell.visualIndex
                    readonly property string showLink: dropCell.link
                    property int dragStartVisualIndex: -1
                    // the grid moved while dragging, so a drop on no card puts the card back
                    function putBack() {
                        if (dragStartVisualIndex >= 0 && dropCell.visualIndex !== dragStartVisualIndex) {
                            stir.restart();
                            visualModel.items.move(dropCell.visualIndex, dragStartVisualIndex);
                        }
                        dragStartVisualIndex = -1;
                    }

                    Drag.active: hand?.drag.active ?? false
                    Drag.source: dragBox
                    Drag.keys: ["app/library-card"]
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2

                    Loader {
                        id: face
                        anchors.fill: parent
                        sourceComponent: libraryGridView.rows ? rowFace : cardFace
                    }

                    Component {
                        id: cardFace
                        ShowItem {
                            picks: true
                            link: dropCell.link
                            showTitle: dropCell.title
                            showCover: dropCell.cover
                            showAddAction: false
                            origin: dropCell.provider
                            badgeText: App.library.searchAllLists ? Ui.libraryTypeNames[dropCell.libraryType] ?? "" : ""
                            unseen: Math.max(0, dropCell.unwatchedEpisodes)
                            done: dropCell.unwatchedEpisodes === 0
                            progress: dropCell.watchedShare
                            fresh: dropCell.unwatchedEpisodes > 0 && libraryPage.fresh.includes(dropCell.link)
                            selecting: libraryPage.selecting
                            selected: dropCell.selected
                            keyed: dropCell.keyed
                            onImageClicked: mouse => dropCell.activate(mouse)
                            onPlayClicked: dropCell.play()
                        }
                    }
                    Component {
                        id: rowFace
                        ShowRow {
                            title: dropCell.title
                            cover: dropCell.cover
                            libraryType: App.library.searchAllLists ? dropCell.libraryType : -1
                            progress: dropCell.watchedShare
                            selecting: libraryPage.selecting
                            selected: dropCell.selected
                            keyed: dropCell.keyed
                            onClicked: mouse => dropCell.activate(mouse)
                            onTicked: libraryPage.toggleSelected(dropCell.link)
                            line: {
                                const total = dropCell.totalEpisodes, left = dropCell.unwatchedEpisodes
                                return [total <= 0 || left < 0 ? ""
                                        : left === 0 ? (total === 1 ? qsTr("Watched") : qsTr("All %1 watched").arg(total))
                                        : left < total ? qsTr("%1 of %2 watched").arg(total - left).arg(total)
                                        : total === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(total),
                                        dropCell.provider].filter(part => part).join(" · ")
                            }
                            // one width with a count or without, so that the lines of a column end together
                            Item {
                                implicitWidth: Math.max(Ui.sp(44), left.width)
                                implicitHeight: Ui.sp(24)
                                CountBadge { id: left; anchors.centerIn: parent; count: dropCell.unwatchedEpisodes; cap: 9999; key: dropCell.link; height: parent.height }
                            }
                            IconButton {
                                size: "large"
                                focusPolicy: Qt.NoFocus
                                iconName: "play"
                                tip: qsTr("Play")
                                accessibleName: qsTr("Play %1").arg(dropCell.title)
                                onClicked: dropCell.play()
                            }
                        }
                    }

                    readonly property MouseArea hand: (face.item as ShowItem)?.hand ?? (face.item as ShowRow)?.hand ?? null
                    readonly property bool movable: App.libraryModel.sortMode === LibraryProxyModel.Manual && !App.library.searchAllLists
                    Binding { target: dragBox.hand; property: "drag.target"; value: dragBox.movable ? dragBox : null; when: dragBox.hand !== null }
                    Connections {
                        target: dragBox.hand
                        // a drag that cannot reorder says how to, once per press
                        property point pressedAt
                        property bool hinted: false
                        function onPressed(mouse) {
                            dragBox.dragStartVisualIndex = dropCell.visualIndex;
                            pressedAt = Qt.point(mouse.x, mouse.y);
                            hinted = false;
                        }
                        function onReleased() {
                            autoScrollTimer.stop();
                            if (dragBox.Drag.drop() === Qt.IgnoreAction)
                                dragBox.putBack();
                        }
                        function onCanceled() {
                            autoScrollTimer.stop();
                            dragBox.putBack();
                        }
                        function onPositionChanged(mouse) {
                            if (!dragBox.hand.pressed) return;
                            if (!dragBox.movable && !hinted
                                    && Math.hypot(mouse.x - pressedAt.x, mouse.y - pressedAt.y) > Application.styleHints.startDragDistance) {
                                hinted = true;
                                Ui.showInfo(App.library.searchAllLists ? qsTr("Clear the search to rearrange.")
                                                                       : qsTr("Choose My order under View to rearrange."), "libraryOrder");
                            }
                            if (!dragBox.hand.drag.active) return;
                            const y = dragBox.hand.mapToItem(room, mouse.x, mouse.y).y;
                            autoScrollTimer.direction = y < room.height * 0.1 ? -1 : y > room.height * 0.9 ? 1 : 0;
                            autoScrollTimer.running = autoScrollTimer.direction !== 0;
                        }
                    }

                    states: State {
                        when: dragBox.Drag.active
                        ParentChange { target: dragBox; parent: libraryPage }
                    }
                }
            }
        }
    }

    EmptyState {
        parent: room.still
        // over the empty list, which would take the clicks
        z: 1
        y: toolRow.y + toolRow.height + Ui.sp(14)
        width: libraryPage.width
        height: libraryPage.height - y
        // the loading veil is see-through
        visible: libraryGridView.count === 0 && !App.show.isLoading && !App.playlist.isLoading
        readonly property bool filtered: App.library.displayedCount > 0 || App.library.searchAllLists
        readonly property string words: App.libraryModel.useRegex ? "" : App.libraryModel.titleFilter.trim()
        scene: filtered ? "found" : "library"
        title: libraryPage.badPattern ? qsTr("Not a valid regular expression")
             : filtered ? qsTr("No shows match these filters") : qsTr("No shows in this list")
        hint: libraryPage.badPattern ? qsTr("Fix the pattern, or turn off .* for plain text.")
            : filtered ? "" : qsTr("Add a show from its page with + Library.")
        actionIcon: words !== "" || !filtered ? "search" : ""
        actionText: words !== "" ? qsTr("Search in AoWave for “%1”").arg(words) : filtered ? qsTr("Clear filters") : qsTr("Browse shows")
        otherText: words !== "" ? qsTr("Clear search") : ""
        onActionTriggered: words !== "" ? Ui.searchProviders(words, true) : filtered ? fade.turn(libraryPage.clearFilters) : Ui.gotoPage(MainWindow.Browse)
        onOtherTriggered: App.libraryModel.titleFilter = ""
    }

    SelectionBar {
        id: selectionBar
        visible: libraryPage.selecting
        tools: toolRow
        count: libraryPage.selection.length
        hint: qsTr("Pick shows")
        onDropped: libraryPage.clearSelection()
        readonly property bool some: count > 0
        AppButton {
            flat: true
            iconName: "list-checks"
            text: qsTr("Select all")
            onClicked: libraryPage.selectAll()
        }
        AppButton {
            id: moveButton
            enabled: selectionBar.some
            flat: true
            iconName: "folder-open"
            text: qsTr("Move to list")
            onClicked: {
                const menu = moveMenu.made()
                // its height is known once its rows are laid out
                menu.contentItem.forceLayout()
                menu.toggleFrom(moveButton, 0, selectionBar.atop ? moveButton.height + Ui.sp(6) : -menu.implicitHeight - Ui.sp(6))
            }
        }
        AppButton {
            enabled: selectionBar.some
            flat: true
            iconName: "list-plus"
            text: qsTr("Queue")
            onClicked: libraryPage.queueSelected()
        }
        AppButton {
            enabled: selectionBar.some
            flat: true
            iconName: "eye"
            text: qsTr("Watched")
            onClicked: libraryPage.each(links => App.markWatched(links))
        }
        AppButton {
            enabled: selectionBar.some
            flat: true
            iconName: "download"
            text: qsTr("Download")
            tip: qsTr("The unwatched episodes")
            onClicked: libraryPage.each(links => App.downloadUnwatched(links))
        }
        Item { Layout.fillWidth: true }
        AppButton {
            flat: Theme.look.selection.flat
            destructive: flat
            compact: true
            fontSize: Theme.bodySize
            enabled: selectionBar.some
            iconName: "trash-2"
            text: qsTr("Remove")
            onClicked: libraryPage.removeSelected()
        }
    }

    ScrollNav {
        id: scrollNav
        view: libraryGridView
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: Ui.sp(8); bottomMargin: Ui.sp(14) + Ui.miniRoom }
    }

    Later {
        id: listsMenu
        anchors.fill: parent
        LibraryTypeMenu {
            id: allLists
            modal: true
            counted: true
            currentType: App.library.searchAllLists ? -1 : App.library.libraryType
            onPicked: type => libraryPage.openList(type)
        }
    }
    Connections {
        target: Ui
        enabled: libraryPage.visible
        function onBarTitleOpened(at) { listsMenu.made().toggleFrom(at, 0, at.height + Ui.sp(6)) }
    }

    Later {
        id: moveMenu
        anchors.fill: parent
        LibraryTypeMenu {
            id: moveLists
            modal: true
            currentType: App.library.searchAllLists ? -1 : App.library.libraryType
            onPicked: type => libraryPage.moveSelected(type)
        }
    }

    Later {
        id: contextMenu
        anchors.fill: parent
        AppMenu {
            id: cardMenu
            modal: true
            // a sync can reload the list while the menu is open, so its actions find the show by link
            property string link: ""
            // all that are picked, when it was opened on one of them
            property var links: []
            readonly property bool many: links.length > 1
            function act(what) {
                const going = links
                if (many) libraryPage.clearSelection()
                what(going)
            }
            function at() { return App.library.indexOf(link) }
            property int libraryType
            property string showTitle: ""
            property string provider: ""
            property string pageUrl: ""

            Action {
                property bool shown: !cardMenu.many
                icon.name: "play"
                text: qsTr("Play")
                onTriggered: App.appendToPlaylists(cardMenu.at(), true, true)
            }

            Action {
                icon.name: "list-plus"
                text: qsTr("Queue")
                onTriggered: cardMenu.act(links => { for (const link of links) App.appendToPlaylists(App.library.indexOf(link), true, false) })
            }
            Action {
                icon.name: "eye"
                text: qsTr("Mark watched")
                onTriggered: cardMenu.act(links => App.markWatched(links))
            }
            Action {
                icon.name: "download"
                text: qsTr("Download unwatched")
                onTriggered: cardMenu.act(links => App.downloadUnwatched(links))
            }

            AppMenu {
                title: qsTr("Reorder")
                iconName: "arrow-up-down"
                shown: !cardMenu.many && App.libraryModel.sortMode === LibraryProxyModel.Manual && !App.library.searchAllLists
                Action {
                    icon.name: "arrow-up"
                    text: qsTr("Move to top")
                    onTriggered: libraryPage.moveCard(cardMenu.link, 0)
                }
                Action {
                    icon.name: "arrow-down"
                    text: qsTr("Move to bottom")
                    onTriggered: libraryPage.moveCard(cardMenu.link, App.library.count() - 1)
                }
            }

            LibraryTypeMenu {
                currentType: cardMenu.libraryType
                onPicked: type => cardMenu.act(links => libraryPage.offerMoveUndo(App.library.changeLibraryType(links, type), type))
            }

            Action {
                property bool shown: !cardMenu.many
                icon.name: "arrow-right-left"
                text: qsTr("Migrate to another provider…")
                onTriggered: migrateDialog.made().openForLink(cardMenu.link)
            }

            SearchOnMenu {
                shown: !cardMenu.many
                showTitle: cardMenu.showTitle
                ownProvider: cardMenu.provider
            }

            Action {
                property bool shown: !cardMenu.many
                icon.name: "copy"
                text: qsTr("Copy title")
                onTriggered: App.copyToClipboard(cardMenu.showTitle)
            }
            Action {
                property bool shown: !cardMenu.many
                icon.name: "globe"
                text: qsTr("Search the web")
                onTriggered: Ui.searchWeb(cardMenu.showTitle)
            }

            Action {
                property bool shown: !cardMenu.many && cardMenu.pageUrl !== ""
                icon.name: "external-link"
                text: qsTr("Open on %1").arg(cardMenu.provider)
                onTriggered: Qt.openUrlExternally(cardMenu.pageUrl)
            }
            Action {
                property bool shown: !cardMenu.many && cardMenu.pageUrl !== ""
                icon.name: "link"
                text: qsTr("Copy link")
                onTriggered: App.copyToClipboard(cardMenu.pageUrl)
            }

            TextMenu.Separator {}

            Action {
                property bool destructive: true
                icon.name: "trash-2"
                text: qsTr("Remove from library")
                onTriggered: cardMenu.act(links => libraryPage.removeSelected(links))
            }
        }
    }

    Later {
        id: migrateDialog
        anchors.fill: parent
        MigrateDialog {}
    }
}
