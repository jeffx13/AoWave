pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App
import QtQuick.Effects

Item {
    id: infoPage
    focus: true
    readonly property var currentShow: App.show
    readonly property string pageUrl: currentShow.link !== "" ? App.showUrl(-1, false) : ""
    // about, comments, trackers or download; a tab with nothing to show falls back to about
    property string tab: "about"
    readonly property string shownTab: tab === "comments" && !showComments.available
                                       || tab === "download" && App.show.episodeCount === 0 ? "about" : tab

    CommentList { id: showComments }
    // the site's threads for this show: its own, one per episode, or both
    readonly property var commentThreads: showComments.threadsOf(App.show.provider ? App.show.provider.name : "",
                                                                 App.show.link)
    readonly property bool commentsPerEpisode: commentThreads.episodes && App.show.soleEpisodeLink() === ""
    // "" is the show's own thread, else the episode whose thread the tab shows
    property string commentEpisode: ""
    // the show's thread when it has one, else the episode playing, else Continue's
    function defaultCommentEpisode() {
        if (!commentsPerEpisode || commentThreads.show) return ""
        const playing = App.show.rowOfLink(App.playlist.currentItemLink())
        return App.show.episodeLink(playing >= 0 ? playing : Math.max(App.show.continueIndex, 0))
    }
    // fetched only while the tab shows; before that the thread is only named, so the tab knows it is there
    function openComments() {
        const provider = App.show.provider
        const sole = App.show.soleEpisodeLink()
        showComments.open(provider ? provider.name : "", App.show.link, sole !== "" ? sole : commentEpisode,
                          shownTab === "comments")
    }
    // later, since opening notifies showComments.available, which shownTab reads
    onShownTabChanged: if (shownTab === "comments") Qt.callLater(openComments)
    // Whole show first where the site has its thread, then each episode's
    readonly property var threadChoices: {
        void App.show.link
        void App.show.episodeCount
        return (commentThreads.show ? [{ label: qsTr("Whole show"), link: "" }] : [])
               .concat(commentsPerEpisode ? App.show.episodeChoices() : [])
    }
    function numberText(number) { return Math.floor(number) === number ? String(number) : number.toFixed(1) }
    // an episode's box: a variety row goes by its place in the list, its title naming the issue or day
    function boxText(place, number) { return place > 0 ? String(place) : number >= 0 ? numberText(number) : "" }
    function pickThread(index) {
        const choice = threadChoices[index]
        if (!choice) return
        commentEpisode = choice.link
        openComments()
    }
    // the comments header's ‹ pick ›: a pill whose popup has Whole show and a grid of episodes
    Component {
        id: threadPicker
        RowLayout {
            id: picker
            spacing: 2
            readonly property int at: Math.max(0, infoPage.threadChoices.findIndex(choice => choice.link === infoPage.commentEpisode))
            // where the episodes start, after Whole show where the site has it
            readonly property int first: infoPage.commentThreads.show ? 1 : 0
            // the episode list's own number for a row, its title for one without
            function boxOf(index) {
                const choice = infoPage.threadChoices[index]
                return choice ? infoPage.boxText(choice.place, choice.number) : ""
            }
            function nameOf(index) {
                if (index < picker.first) return qsTr("Whole show")
                const box = boxOf(index)
                return box !== "" ? qsTr("Episode %1").arg(box) : infoPage.threadChoices[index]?.label ?? ""
            }
            readonly property int boxChars: infoPage.threadChoices.reduce((most, choice) =>
                Math.max(most, infoPage.boxText(choice.place ?? 0, choice.number ?? -1).length), 1)
            function pick(index) {
                threadPopup.close()
                infoPage.pickThread(index)
            }

            IconButton {
                size: "small"
                iconName: "chevron-left"
                tip: qsTr("Previous episode")
                enabled: picker.at > 0
                onClicked: infoPage.pickThread(picker.at - 1)
            }
            AppButton {
                id: pill
                compact: true
                secondary: true
                text: picker.nameOf(picker.at)
                // an extra's title, which is site data, may be cut
                Layout.maximumWidth: Ui.sp(240)
                property bool mayElide: true
                rightPadding: Ui.sp(32)
                Accessible.name: qsTr("Thread: %1").arg(text)
                onClicked: threadPopup.toggle()
                AppIcon {
                    anchors { right: parent.right; rightMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
                    name: "chevron-down"
                    size: Ui.sp(14)
                    color: pill.contentItemTextColor
                }

                AppPopup {
                    id: threadPopup
                    property bool above: false
                    toggledByParent: true
                    focus: true
                    padding: Ui.sp(8)
                    margins: Ui.sp(8)
                    y: above ? -height - Ui.sp(6) : pill.height + Ui.sp(6)
                    // below unless the window ends first
                    onAboutToShow: above = pill.mapToItem(null, 0, pill.height).y + implicitHeight + Ui.sp(14) > pill.Window.height
                    onOpened: {
                        grid.currentIndex = Math.max(0, picker.at - picker.first)
                        grid.positionViewAtIndex(grid.currentIndex, GridView.Center)
                        grid.forceActiveFocus()
                    }

                    contentItem: ColumnLayout {
                        spacing: Ui.sp(8)
                        AppButton {
                            visible: picker.first > 0
                            Layout.fillWidth: true
                            compact: true
                            secondary: picker.at !== 0
                            text: qsTr("Whole show")
                            onClicked: picker.pick(0)
                        }
                        GridView {
                            id: grid
                            readonly property int columns: Math.max(1, Math.min(8, count))
                            property int pointed: -1
                            Layout.preferredWidth: columns * cellWidth + (count > columns * 6 ? Ui.sp(Theme.scrollbarGutter) : 0)
                            Layout.preferredHeight: Math.min(Math.ceil(count / columns), 6) * cellHeight
                            cellWidth: Math.max(Ui.sp(40), Ui.sp(18) + Math.min(picker.boxChars, 5) * Ui.sp(9))
                            cellHeight: Ui.sp(36)
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: Math.max(0, infoPage.threadChoices.length - picker.first)
                            ScrollBar.vertical: AppScrollBar {}
                            Keys.onReturnPressed: if (currentIndex >= 0) picker.pick(currentIndex + picker.first)
                            Keys.onEnterPressed: if (currentIndex >= 0) picker.pick(currentIndex + picker.first)
                            Accessible.role: Accessible.List
                            Accessible.name: qsTr("Episodes")

                            delegate: Item {
                                id: cell
                                required property int index
                                readonly property bool chosen: index + picker.first === picker.at
                                readonly property bool keyed: grid.activeFocus && GridView.isCurrentItem
                                width: grid.cellWidth
                                height: grid.cellHeight
                                Accessible.role: Accessible.Button
                                Accessible.name: infoPage.threadChoices[cell.index + picker.first]?.label ?? ""

                                Rectangle {
                                    anchors { fill: parent; margins: Ui.sp(3) }
                                    radius: 8
                                    color: cell.chosen ? Theme.accent : cellHover.hovered ? Theme.hoverFill : Theme.surfaceAlt
                                    border.width: cell.keyed ? 2 : 1
                                    border.color: cell.keyed ? Theme.accent : cell.chosen ? Theme.accent : Theme.border
                                    Text {
                                        readonly property string box: picker.boxOf(cell.index + picker.first)
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width - Ui.sp(6))
                                        // a row without a number shows the start of its title; the caption names it whole
                                        text: box !== "" ? box : infoPage.threadChoices[cell.index + picker.first]?.label ?? ""
                                        elide: Text.ElideRight
                                        property bool mayElide: true
                                        color: cell.chosen ? Theme.accentInk : Theme.textPrimary
                                        font.pixelSize: Ui.sp(Theme.compactSize)
                                        font.weight: cell.chosen ? Font.DemiBold : Font.Normal
                                    }
                                }
                                HoverHandler {
                                    id: cellHover
                                    cursorShape: Qt.PointingHandCursor
                                    onHoveredChanged: grid.pointed = hovered ? cell.index : grid.pointed === cell.index ? -1 : grid.pointed
                                }
                                TapHandler { onTapped: picker.pick(cell.index + picker.first) }
                            }
                        }
                        // the full name of the episode under the pointer, else the keyed one
                        Text {
                            readonly property int shown: grid.pointed >= 0 ? grid.pointed : grid.currentIndex
                            Layout.fillWidth: true
                            Layout.maximumWidth: Math.max(grid.width, Ui.sp(220))
                            visible: grid.count > 0
                            text: infoPage.threadChoices[shown + picker.first]?.label ?? ""
                            color: Theme.textSecondary
                            font.pixelSize: Ui.sp(Theme.captionSize)
                            elide: Text.ElideRight
                        }
                    }
                }
            }
            IconButton {
                size: "small"
                iconName: "chevron-right"
                tip: qsTr("Next episode")
                enabled: picker.at < infoPage.threadChoices.length - 1
                onClicked: infoPage.pickThread(picker.at + 1)
            }
        }
    }

    HoverHandler {
        cursorShape: Qt.ArrowCursor
    }

    function correctIndex(index) {
        return App.show.episodes.sourceIndex(index)
    }

    // overwrites many rows' progress, so it offers Undo and pushes once that has passed
    function markMany(first, last, watched, season) {
        const before = App.show.watchState()
        const link = App.show.link
        const stored = App.library.placeOf(link)
        const marked = App.show.markRange(first, last, watched, season)
        if (marked.length === 0) return
        const episode = App.markedEpisode(link)
        App.library.markEpisodes(link, marked, watched ? 1 : 0)
        Ui.offerUndo(season > 0 ? (watched ? qsTr("Marked season %1 watched.") : qsTr("Marked season %1 unwatched.")).arg(season)
                     : watched ? (marked.length === 1 ? qsTr("Marked 1 episode watched.")
                                                      : qsTr("Marked %1 episodes watched.").arg(marked.length))
                     : first === last ? qsTr("Marked 1 episode unwatched.") : qsTr("Marked all episodes unwatched."),
                     () => {
                         const open = App.show.link === link
                         const groups = open ? App.show.restoreWatchState(before, marked) : infoPage.progressGroups(before, marked)
                         for (const group of groups)
                             App.library.markEpisodes(link, group.rows, group.progress)
                         // restoreWatchState moves an open show's pointer back
                         if (!open)
                             App.library.updateProgress(link, before.place, Number(before.progress[before.place] ?? 0))
                         // the stored place exactly, since one past the list (an episode the site dropped) has no row;
                         // a list reloaded since restores no marks, and so no place
                         if (groups.length > 0) App.library.restorePlace(link, stored)
                     },
                     () => App.pushMarked(link, episode))
    }

    // the rows' saved progress grouped for Library::markEpisodes, when the show is no longer open
    function progressGroups(state, rows) {
        const byProgress = {}
        for (const row of rows) {
            const progress = Number(state.progress[row] ?? 0)
            if (!byProgress[progress]) byProgress[progress] = []
            byProgress[progress].push(row)
        }
        return Object.keys(byProgress).map(progress => ({ progress: Number(progress), rows: byProgress[progress] }))
    }

    function knownScore(score) {
        const s = (score ?? "").trim()
        return /^(\?|n\/?a|-+|0+(\.0+)?)$/i.test(s) ? "" : s
    }

    // a site's ISO dates in the app's language; any other wording as the site gave it
    function dateText(text) {
        const at = (text ?? "").trim().match(/^(\d{4})-(\d{2})-(\d{2})(?: (\d{2}:\d{2})(?::\d{2})?)?$/)
        if (!at) return (text ?? "").trim()
        const day = Ui.dateText(new Date(Number(at[1]), Number(at[2]) - 1, Number(at[3])), "dayYear")
        return at[4] ? day + " " + at[4] : day
    }
    function airedSince(dates) {
        const range = (dates ?? "").trim().match(/^(.*\S)\s+to\s+(\S.*)$/)
        if (!range) return dateText(dates)
        return range[2] === "?" ? qsTr("Since %1").arg(dateText(range[1]))
                                : qsTr("%1 to %2").arg(dateText(range[1])).arg(dateText(range[2]))
    }

    onVisibleChanged: if (visible) App.show.episodes.refreshProgress()

    property int downloadRevision: 0
    function bumpDownloads() { downloadRevision++ }
    // a batch download inserts its rows one at a time, and each bump lists the show folder per row
    Connections {
        target: App.downloads
        function onRowsInserted() { Qt.callLater(infoPage.bumpDownloads) }
        function onRowsRemoved() { Qt.callLater(infoPage.bumpDownloads) }
        function onFinishedChanged() { Qt.callLater(infoPage.bumpDownloads) }
    }
    Connections {
        target: App.settings
        function onDownloadDirChanged() { Qt.callLater(infoPage.bumpDownloads) }
    }

    function openMigrate() { infoMigrateDialog.openForLink(App.show.link) }

    property string shownLink: ""
    // each show's tab and scroll, given back when Back or Forward returns to it
    property var views: ({})
    property string restoreNext: ""
    Connections {
        target: App.show
        function onShowChanged() {
            libraryComboBox.rebuildModel()
            if (App.show.link !== infoPage.shownLink || App.show.rowOfLink(infoPage.commentEpisode) < 0)
                infoPage.commentEpisode = infoPage.defaultCommentEpisode()
            // once the tab below is set for this show
            Qt.callLater(infoPage.openComments)
            if (App.show.link === infoPage.shownLink) return
            if (infoPage.shownLink !== "")
                infoPage.views[infoPage.shownLink] = { tab: infoPage.tab, scroll: infoFlickable.contentY }
            const view = infoPage.restoreNext === App.show.link ? infoPage.views[App.show.link] : undefined
            infoPage.restoreNext = ""
            infoPage.shownLink = App.show.link
            epFilterField.text = ""
            synopsis.expanded = false
            infoPage.tab = view ? view.tab : "about"
            infoFlickable.contentY = 0
            // after the page is laid out for its show, or the scroll has nowhere to go
            if (view) Qt.callLater(() => infoFlickable.contentY = Math.max(0, Math.min(view.scroll,
                                                                       infoFlickable.contentHeight - infoFlickable.height)))
        }
    }
    Connections {
        target: App.library
        function onLibraryChanged() { libraryComboBox.rebuildModel() }
    }
    // the names change with the language
    Connections {
        target: Ui
        function onLibraryTypeNamesChanged() { libraryComboBox.rebuildModel() }
    }

    Image {
        id: bgImage
        anchors.fill: parent
        source: infoPage.currentShow.coverUrl
        fillMode: Image.PreserveAspectCrop
        visible: false
        // Qt's own line names only the address
        onStatusChanged: if (status === Image.Error) console.warn("Details: no cover for", infoPage.currentShow.title)
    }
    MultiEffect {
        anchors.fill: parent
        source: bgImage
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: 1.0
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(Theme.background, 0.82) }
            GradientStop { position: 0.4; color: Qt.alpha(Theme.background, 0.94) }
            GradientStop { position: 1.0; color: Theme.background }
        }
    }

    Card {
        id: episodePanel
        width: Math.min(parent.width * 0.32, Ui.sp(365))
        anchors {
            right: parent.right
            top: parent.top
            bottom: parent.bottom
            topMargin: 12
            rightMargin: 12
            bottomMargin: 12
        }
        clip: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                Layout.margins: 8
                Layout.bottomMargin: 0
                spacing: 6

                Text {
                    readonly property int shown: episodeListView.count
                    readonly property int extras: App.show.episodes.extraCount
                    readonly property int mains: shown - extras
                    text: shown === 0 ? qsTr("Episodes")
                        : epFilterField.text.length > 0 ? (shown === 1 ? qsTr("%1 match") : qsTr("%1 matches")).arg(shown)
                        : [mains > 0 ? (mains === 1 ? qsTr("%1 episode") : qsTr("%1 episodes")).arg(mains) : "",
                           extras > 0 ? (extras === 1 ? qsTr("%1 extra") : qsTr("%1 extras")).arg(extras) : ""]
                          .filter(part => part !== "").join(" · ")
                    color: Theme.textAccent
                    Layout.fillWidth: true
                    font {
                        pixelSize: Ui.sp(Theme.labelSize)
                        bold: true
                    }
                }

                IconButton {
                    size: "small"
                    visible: episodeListView.lastWatchedIndex >= 0
                    iconName: "locate-fixed"
                    iconColor: Theme.textMuted
                    iconHoverColor: Theme.textAccent
                    tip: qsTr("Go to the current episode")
                    onClicked: episodeListView.positionViewAtIndex(episodeListView.lastWatchedIndex, ListView.Center)
                }

                IconButton {
                    size: "small"
                    iconName: "arrow-up-down"
                    iconColor: Theme.textMuted
                    iconHoverColor: Theme.textAccent
                    tip: App.show.episodes.reversed ? qsTr("Oldest first") : qsTr("Newest first")
                    onClicked: App.show.episodes.reversed = !App.show.episodes.reversed
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                color: Theme.border
            }

            AppTextField {
                id: epFilterField
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.topMargin: 2
                placeholderText: qsTr("Filter episodes")
                color: Theme.textPrimary
                placeholderTextColor: Theme.textMuted
                fontSize: Theme.bodySize
                showClearButton: true
                onTextChanged: App.show.episodes.filterText = text
                // Down or Enter moves into the list it filters
                Keys.onDownPressed: episodeListView.forceActiveFocus()
                onAccepted: episodeListView.forceActiveFocus()
            }

            Flow {
                visible: App.show.episodes.seasons.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.topMargin: 6
                spacing: 6
                Repeater {
                    model: App.show.episodes.seasons.length > 0 ? [0].concat(App.show.episodes.seasons) : []
                    delegate: Chip {
                        required property int modelData
                        label: modelData === 0 ? qsTr("All") : qsTr("S%1").arg(modelData)
                        checked: App.show.episodes.season === modelData
                        interactive: true
                        Accessible.checkable: true
                        Accessible.checked: checked
                        onClicked: App.show.episodes.season = modelData
                    }
                }
            }

            ListView {
                id: episodeListView
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 4
                clip: true
                model: App.show.episodes
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                section.property: App.show.episodes.season === 0 && App.show.episodes.seasons.length > 0 ? "seasonNumber" : ""
                section.delegate: Text {
                    required property string section
                    width: episodeListView.width
                    topPadding: Ui.sp(10)
                    bottomPadding: Ui.sp(4)
                    leftPadding: 8
                    text: qsTr("Season %1").arg(section)
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }

                activeFocusOnTab: true
                keyNavigationEnabled: false
                currentIndex: -1
                onActiveFocusChanged: if (activeFocus && currentIndex < 0 && count > 0) currentIndex = Math.max(lastWatchedIndex, 0)
                signal toggleWatched(int row)
                signal menuRequested(int row)
                function moveCurrent(row) {
                    if (count === 0) return
                    currentIndex = Math.max(0, Math.min(count - 1, row))
                    positionViewAtIndex(currentIndex, ListView.Contain)
                }
                Keys.onPressed: event => {
                    if (App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers)) === "toggleWatched") {
                        toggleWatched(currentIndex)
                        event.accepted = true
                        return
                    }
                    if (Ui.isMenuKey(event) && currentIndex >= 0) {
                        menuRequested(currentIndex)
                        event.accepted = true
                        return
                    }
                    const page = currentItem ? Math.max(1, Math.floor(height / (currentItem.height + spacing))) : 1
                    switch (event.key) {
                    case Qt.Key_Up: moveCurrent(currentIndex - 1); break
                    case Qt.Key_Down: moveCurrent(currentIndex + 1); break
                    case Qt.Key_PageUp: moveCurrent(currentIndex - page); break
                    case Qt.Key_PageDown: moveCurrent(currentIndex + page); break
                    case Qt.Key_Home: moveCurrent(0); break
                    case Qt.Key_End: moveCurrent(count - 1); break
                    case Qt.Key_Enter:
                    case Qt.Key_Return:
                    case Qt.Key_Space:
                        if (currentIndex >= 0 && !event.isAutoRepeat) App.playFromEpisodeList(infoPage.correctIndex(currentIndex), false)
                        break
                    default:
                        return
                    }
                    event.accepted = true
                }

                property int lastWatchedIndex: -1

                function centerLastWatched() {
                    if (lastWatchedIndex >= 0 && lastWatchedIndex < count)
                        positionViewAtIndex(lastWatchedIndex, ListView.Center)
                }

                function syncLastWatched() {
                    lastWatchedIndex = App.show.episodes.visibleIndex(App.show.lastWatchedIndex)
                    Qt.callLater(centerLastWatched)
                }

                Component.onCompleted: Qt.callLater(syncLastWatched)

                Connections {
                    target: App.show
                    function onLastWatchedIndexChanged() {
                        if (App.show.episodes.visibleIndex(App.show.lastWatchedIndex) !== episodeListView.lastWatchedIndex)
                            episodeListView.syncLastWatched()
                    }
                    function onShowChanged() { episodeListView.syncLastWatched() }
                }

                Connections {
                    target: App.show.episodes
                    function onReversedChanged() { episodeListView.syncLastWatched() }
                    function onFilterTextChanged() { episodeListView.syncLastWatched() }
                    function onSeasonChanged() { episodeListView.syncLastWatched() }
                }

                ScrollBar.vertical: AppScrollBar { width: 9; minimumSize: 0.06 }

                delegate: Rectangle {
                    id: ep
                    required property string title
                    required property real episodeNumber
                    required property int seasonNumber
                    required property int index
                    required property real progress
                    required property string thumbnail
                    required property real airedAt
                    required property real availableAt
                    required property bool preview
                    required property bool extra
                    required property bool titled
                    required property bool placed
                    required property int place
                    readonly property bool early: availableAt > Ui.now / 1000
                    readonly property int downloadState: infoPage.downloadRevision >= 0
                                                         ? App.episodeDownloadState(infoPage.correctIndex(index)) : 0
                    // at large text a thumbnail would leave the title a character or two
                    readonly property bool pictured: thumbnail !== "" && episodeListView.width >= Ui.sp(300)
                    readonly property bool numbered: episodeNumber >= 0
                    readonly property string numberText: infoPage.numberText(episodeNumber)
                    readonly property string boxText: infoPage.boxText(place, episodeNumber)
                    property bool isCurrent: episodeListView.lastWatchedIndex === index
                    readonly property bool hovered: rowHover.hovered
                    readonly property bool watched: placed || progress >= App.settings.watchedPercent / 100
                    readonly property bool started: progress > 0 && !watched

                    width: episodeListView.width - Ui.sp(Theme.scrollbarGutter)
                    // a title on two lines makes the row taller
                    height: Math.max(ep.pictured ? Ui.sp(66) : Ui.sp(60), epText.implicitHeight + Ui.sp(18))
                    radius: 10
                    color: isCurrent ? Qt.alpha(Theme.accent, 0.14) : (hovered ? Qt.alpha(Theme.accent, 0.08) : "transparent")
                    border.color: isCurrent ? Qt.alpha(Theme.accent, 0.35) : "transparent"
                    border.width: isCurrent ? 1 : 0
                    Behavior on color { ColorAnimation { duration: Theme.dur(80) } }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [ep.boxText, epTitle.text,
                                      ep.preview ? qsTr("Trailer") : ep.extra ? qsTr("Extra") : "",
                                      ep.watched ? qsTr("Watched") : ep.started ? qsTr("%1% watched").arg(Math.round(ep.progress * 100)) : "",
                                      ep.downloadState === 2 ? qsTr("Downloaded") : ""].filter(part => part).join(", ")

                    HoverHandler { id: rowHover }

                    AccentBar { visible: ep.isCurrent }
                    Connections {
                        target: episodeListView
                        function onToggleWatched(row) {
                            if (row !== ep.index || ep.preview) return
                            const source = infoPage.correctIndex(row)
                            infoPage.markMany(source, source, !ep.watched, 0)
                        }
                        function onMenuRequested(row) {
                            if (row === ep.index)
                                episodeMenu.show(infoPage.correctIndex(row), ep.watched, ep.preview, ep.downloadState, ep.seasonNumber, ep)
                        }
                    }
                    FocusRing { shown: episodeListView.activeFocus && episodeListView.currentIndex === ep.index; outset: 0; radius: ep.radius }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.AllButtons
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => {
                            const ci = infoPage.correctIndex(ep.index)
                            if (mouse.button === Qt.RightButton) episodeMenu.show(ci, ep.watched, ep.preview, ep.downloadState, ep.seasonNumber)
                            else if (mouse.button === Qt.MiddleButton) App.playFromEpisodeList(ci, true)
                            else if (mouse.button === Qt.LeftButton) App.playFromEpisodeList(ci, false)
                        }
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 8
                            rightMargin: 6
                            bottomMargin: ep.pictured ? 0 : Ui.sp(8)
                        }
                        spacing: 8

                        Item {
                            Layout.preferredWidth: ep.pictured ? Ui.sp(96) : Math.max(Ui.sp(36), epNumText.implicitWidth + 14)
                            Layout.preferredHeight: ep.pictured ? Ui.sp(54) : Ui.sp(36)
                            readonly property bool tracked: ep.pictured && ep.started
                            readonly property int badgeFoot: tracked ? 10 : 4

                            Image {
                                anchors.fill: parent
                                visible: ep.pictured
                                source: ep.thumbnail
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 200
                                opacity: ep.watched && !ep.isCurrent ? 0.45 : 1
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: ep.pictured
                                color: "transparent"
                                border.color: ep.isCurrent ? Theme.accent : Theme.border
                                border.width: ep.isCurrent ? 2 : 1
                            }
                            Rectangle {
                                visible: parent.tracked
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                                height: 5
                                color: Theme.overlayScrimMid
                                Rectangle {
                                    width: parent.width * Math.min(1, ep.progress)
                                    height: parent.height
                                    color: Theme.accent
                                }
                            }
                            Rectangle {
                                visible: parent.tracked
                                anchors { right: parent.right; bottom: parent.bottom; rightMargin: 4; bottomMargin: parent.badgeFoot }
                                width: percentText.implicitWidth + 10
                                height: Ui.sp(20)
                                radius: 5
                                color: Theme.overlayScrimMid
                                Text {
                                    id: percentText
                                    anchors.centerIn: parent
                                    text: epMeta.percent + "%"
                                    color: Theme.onOverlay
                                    font.pixelSize: Ui.sp(Theme.captionSize)
                                    font.bold: true
                                }
                            }
                            Rectangle {
                                visible: !ep.pictured || ep.boxText !== "" || ep.extra
                                x: ep.pictured ? 4 : 0
                                y: ep.pictured ? parent.height - height - parent.badgeFoot : 0
                                id: numBox
                                readonly property bool done: ep.watched && !ep.isCurrent
                                readonly property color ink: ep.isCurrent ? Theme.accentInk
                                                           : done ? (ep.pictured ? Theme.inkOn(Theme.success) : Theme.textSuccess)
                                                           : ep.pictured ? Theme.onOverlay : Theme.textMuted
                                width: ep.pictured ? chip.implicitWidth + 10 : parent.width
                                height: ep.pictured ? Ui.sp(20) : parent.height
                                radius: ep.pictured ? 5 : 10
                                color: ep.isCurrent ? Theme.accent
                                     : done ? (ep.pictured ? Theme.success : Qt.alpha(Theme.success, 0.16))
                                     : ep.pictured ? Theme.overlayScrimMid : Theme.surfaceDeep
                                border.color: ep.isCurrent ? Theme.accentLight : done ? Qt.alpha(Theme.success, 0.6) : Theme.border
                                border.width: ep.pictured ? 0 : 1

                                Row {
                                    id: chip
                                    anchors.centerIn: parent
                                    spacing: 3
                                    AppIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: ep.pictured && numBox.done
                                        name: "eye"
                                        size: Ui.sp(12)
                                        color: numBox.ink
                                    }
                                    Text {
                                        id: epNumText
                                        visible: ep.boxText !== ""
                                        text: ep.boxText
                                        color: numBox.ink
                                        font {
                                            pixelSize: ep.pictured ? Ui.sp(Theme.captionSize) : Ui.sp(Theme.compactSize)
                                            bold: true
                                        }
                                    }
                                    AppIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: ep.boxText === ""
                                        name: ep.preview ? "play" : "star"
                                        size: ep.pictured ? Ui.sp(12) : 16
                                        color: numBox.ink
                                    }
                                }

                                PulseRing {
                                    visible: ep.isCurrent && !ep.pictured
                                    running: visible
                                    anchors.fill: parent
                                    radius: parent.radius
                                }
                            }
                        }

                        ColumnLayout {
                            id: epText
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            Text {
                                id: epTitle
                                Layout.fillWidth: true
                                text: ep.title.trim().length > 0 ? ep.title.trim()
                                      : ep.numbered ? qsTr("Episode %1").arg(ep.numberText)
                                      : ep.preview ? qsTr("Trailer") : qsTr("Extra")
                                font.pixelSize: Ui.sp(Theme.bodySize)
                                font.weight: Font.DemiBold
                                color: ep.isCurrent ? Theme.textAccent : ep.watched ? Theme.textMuted : Theme.textPrimary
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                Loader {
                                    active: ep.hovered && epTitle.truncated
                                    sourceComponent: AppToolTip { parent: epTitle; text: epTitle.text; visible: true }
                                }
                            }

                            RowLayout {
                                id: epMeta
                                readonly property string aired: [ep.extra ? qsTr("Extra") : "",
                                                                 ep.airedAt > 0 ? Ui.dateText(new Date(ep.airedAt * 1000), "dayYear") : ""]
                                                                .filter(part => part !== "").join(" · ")
                                readonly property int percent: Math.round(ep.progress * 100)
                                visible: aired !== "" || ep.watched || ep.started || ep.early
                                Layout.fillWidth: true
                                spacing: 4
                                AppIcon {
                                    visible: ep.watched && !ep.early
                                    name: "eye"
                                    size: Ui.sp(14)
                                    color: Theme.success
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: ep.early ? qsTr("Early access · opens %1").arg(
                                                       Ui.dateText(new Date(ep.availableAt * 1000), "weekdayTime"))
                                        : ep.watched ? qsTr("Watched")
                                        : ep.started && epMeta.aired === "" ? qsTr("%1% watched").arg(epMeta.percent)
                                        : ep.started && !ep.pictured ? epMeta.aired + " \u00b7 " + epMeta.percent + "%"
                                        : epMeta.aired
                                    // large text: the progress goes under the date rather than off the end
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    font.pixelSize: Ui.sp(Theme.compactSize)
                                    color: ep.early ? Theme.textWarning : ep.watched ? Theme.textSuccess
                                         : ep.isCurrent ? Theme.textSecondary : Theme.textMuted
                                }
                            }
                        }

                        IconButton {
                            // 0 none, 1 queued or running, 2 on disk
                            readonly property bool taken: ep.downloadState > 0
                            // the list is one Tab stop with its own keys; a row button there would take its Space
                            focusPolicy: Qt.NoFocus
                            iconName: ep.downloadState === 2 ? "download-done" : "download"
                            active: taken
                            hoverColor: taken ? Qt.alpha(ep.downloadState === 2 ? Theme.success : Theme.accent, 0.15) : Theme.hoverFill
                            iconColor: ep.downloadState === 2 ? Theme.success : ep.downloadState === 1 ? Theme.textAccent : Theme.textMuted
                            iconHoverColor: taken ? iconColor : Theme.textSecondary
                            tip: ep.downloadState === 2 ? qsTr("Play from disk")
                               : ep.downloadState === 1 ? qsTr("Queued")
                               // the quality picked in the Download tab, which these buttons use too
                               : downloadQuality.picked ? qsTr("Download in %1").arg(Ui.qualityName(downloadQuality.maxHeight))
                               : qsTr("Download")
                            onClicked: {
                                if (ep.downloadState === 2) App.playFromEpisodeList(infoPage.correctIndex(ep.index), false)
                                else if (taken) Ui.gotoPage(MainWindow.Downloads)
                                else App.downloadCurrentShow(infoPage.correctIndex(ep.index), -1, downloadQuality.maxHeight)
                            }
                        }
                    }

                    // drawn over the title, so showing it on hover does not reflow the row
                    IconButton {
                        anchors { right: parent.right; rightMargin: 46; verticalCenter: parent.verticalCenter
                                  verticalCenterOffset: ep.pictured ? 0 : -Ui.sp(8) / 2 }
                        visible: !ep.preview
                        opacity: ep.hovered ? 1 : 0
                        enabled: ep.hovered
                        focusPolicy: Qt.NoFocus
                        active: true
                        hoverColor: Theme.surfaceRaised
                        iconName: ep.watched ? "eye-off" : "eye"
                        tip: Ui.tipWithKey(ep.watched ? qsTr("Mark unwatched") : qsTr("Mark watched"), "toggleWatched")
                        onClicked: {
                            const sourceIndex = infoPage.correctIndex(ep.index)
                            infoPage.markMany(sourceIndex, sourceIndex, !ep.watched, 0)
                        }
                    }

                    Rectangle {
                        visible: !ep.pictured && ep.started
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 10; rightMargin: 10; bottomMargin: 4 }
                        height: 3
                        radius: 1.5
                        color: Theme.border
                        Rectangle {
                            width: parent.width * Math.min(1, ep.progress)
                            height: parent.height
                            radius: parent.radius
                            color: Theme.accent
                        }
                    }
                }
            }
        }
    }

    readonly property real contentMax: Ui.sp(900)

    Flickable {
        id: infoFlickable
        anchors {
            top: parent.top
            left: parent.left
            right: episodePanel.left
            bottom: parent.bottom
            topMargin: 12
            bottomMargin: 12
        }
        contentHeight: infoCol.implicitHeight + 24
        contentWidth: width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: AppScrollBar { barOpacity: 0.4 }
        // later, as a page landing changes the height its footer binding is still writing
        function pageComments() { if (atYEnd && infoPage.shownTab === "comments") showComments.loadMore() }
        onAtYEndChanged: Qt.callLater(pageComments)
        // a short page leaves the end in view, so atYEnd never changes
        onContentHeightChanged: Qt.callLater(pageComments)

        ColumnLayout {
            id: infoCol
            x: 12
            width: Math.floor(infoFlickable.width) - 12 - 14
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                Rectangle {
                    id: posterFrame
                    readonly property real aspect: infoPage.currentShow.coverAspect > 0
                                                   ? infoPage.currentShow.coverAspect : Ui.coverAspect
                    Layout.preferredWidth: Math.min(infoFlickable.width * (aspect < 1 ? 0.3 : 0.28), aspect < 1 ? 360 : 220)
                    Layout.preferredHeight: Layout.preferredWidth * aspect
                    Layout.alignment: Qt.AlignTop
                    radius: 12
                    color: Theme.surfaceDeep
                    clip: true
                    border.color: Theme.border
                    border.width: 1
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("View cover")
                    Accessible.onPressAction: coverPopup.open()
                    Keys.onPressed: event => {
                        if (event.isAutoRepeat) return
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            event.accepted = true
                            coverPopup.open()
                        }
                    }

                    CoverImage {
                        id: poster
                        anchors {
                            fill: parent
                            margins: 2
                        }
                        decodeWidth: 480
                        source: infoPage.currentShow.detailCover
                    }

                    // reassigning poster.source would kill its binding
                    Rectangle {
                        anchors {
                            fill: parent
                            margins: 2
                        }
                        radius: 10
                        visible: poster.status === Image.Error || poster.status === Image.Null
                        color: Theme.surfaceAlt
                        AppIcon {
                            anchors.centerIn: parent
                            name: "tv"
                            size: Math.round(Math.min(parent.width, parent.height) * 0.3)
                            color: Theme.textMuted
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: posterHover.containsMouse ? Qt.alpha(Theme.accent, 0.18) : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.dur(150) } }
                    }

                    MouseArea {
                        id: posterHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: coverPopup.open()
                    }
                    // drawn inside, since the frame clips
                    FocusRing { shown: posterFrame.activeFocus; outset: 0; radius: posterFrame.radius }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            id: titleText
                            text: infoPage.currentShow.title
                            font {
                                pixelSize: Ui.sp(Theme.headingSize)
                                bold: true
                            }
                            color: Theme.textPrimary
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: text
                            Accessible.onPressAction: Ui.searchProviders(infoPage.currentShow.title)
                            Keys.onPressed: event => {
                                if (event.isAutoRepeat) return
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                                    Ui.searchProviders(infoPage.currentShow.title)
                                else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)))
                                    titleMenu.popup(titleText, 0, titleText.height)
                                else
                                    return
                                event.accepted = true
                            }
                            FocusRing { shown: titleText.activeFocus; radius: 6 }

                            MouseArea {
                                id: titleArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.LeftButton) Ui.searchProviders(infoPage.currentShow.title)
                                    else if (mouse.button === Qt.MiddleButton) titleMenu.searchWeb()
                                    else titleMenu.popup()
                                }
                                AppToolTip {
                                    text: qsTr("Click to find it on other sites, middle-click to search the web, right-click for more")
                                    visible: titleArea.containsMouse
                                }
                            }
                        }
                        IconButton {
                            Layout.alignment: Qt.AlignTop
                            iconName: "refresh-cw"
                            tip: Ui.tipWithKey(qsTr("Check for new episodes"), "reload")
                            onClicked: App.reloadShow()
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Chip {
                            visible: label.length > 0
                            label: infoPage.currentShow.status ?? ""
                            filled: tint.a > 0
                            tint: {
                                const s = label.toLowerCase()
                                if (/finish|complete|ended/.test(s)) return Theme.accent
                                if (/not yet|upcoming/.test(s)) return Theme.info
                                if (/air|ongoing/.test(s)) return Theme.success
                                return "transparent"
                            }
                        }

                        Chip {
                            id: scoreChip
                            readonly property string score: infoPage.knownScore(infoPage.currentShow.rating)
                            // a plain score takes the site's count of ratings beside it, so the two read apart
                            readonly property var ratings: /^\d+(\.\d+)?$/.test(score)
                                                           ? infoPage.currentShow.counts.find(c => c.key === "ratings") : undefined
                            visible: score.length > 0
                            iconName: "star"
                            label: ratings ? qsTr("%1 · %2 ratings").arg(score)
                                             .arg(App.explorer.viewsText(ratings.count, infoPage.currentShow.provider?.language ?? ""))
                                           : score
                            AppToolTip {
                                visible: scoreChip.hovered && scoreChip.ratings !== undefined
                                text: qsTr("%1 out of 10 from %2 ratings").arg(scoreChip.score)
                                      .arg(Number(scoreChip.ratings?.count ?? 0).toLocaleString(Qt.locale(), "f", 0))
                            }
                        }

                        Chip {
                            visible: label.length > 0
                            iconName: "eye"
                            label: infoPage.currentShow.views ?? ""
                        }

                        Chip {
                            visible: label.length > 0
                            label: infoPage.currentShow.provider?.name ?? ""
                            interactive: true
                            onClicked: Qt.openUrlExternally(infoPage.currentShow.provider?.hostUrl ?? '#')
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8
                        Chip {
                            visible: label.length > 0
                            iconName: "calendar"
                            label: infoPage.airedSince(infoPage.currentShow.releaseDate)
                        }
                        Chip {
                            visible: label.length > 0
                            iconName: "history"
                            label: infoPage.dateText(infoPage.currentShow.updateTime)
                        }
                    }

                    // wraps rather than running off the page at large text
                    Flow {
                        id: actionRow
                        // the buttons fill what the icons leave, Continue first, a pixel short so rounding wraps no icon
                        readonly property real buttonRoom: width - spacing - 1
                            - [migrateButton, openButton].filter(b => b.visible).length * (Ui.controlHeight + spacing)
                        // Continue takes a line of its own rather than squeeze a label; one past its usual width scrolls
                        readonly property bool stacked: continueButton.visible
                            && Math.min(continueButton.labelWidth, Ui.sp(226)) + libraryComboBox.implicitWidth > buttonRoom
                        Layout.fillWidth: true
                        spacing: 10

                        AppButton {
                            id: continueButton
                            visible: App.show.continueText.length > 0
                            // the label, the icon, their gap and the margins
                            readonly property real labelWidth: continueLabel.contentWidth + 18 + 8 + 2 * 16 + 1
                            width: actionRow.stacked ? actionRow.width
                                 : Math.min(Ui.sp(226), actionRow.buttonRoom - libraryComboBox.implicitWidth)
                            Accessible.name: App.show.continueText
                            Accessible.description: App.show.continueTitle
                            AppToolTip {
                                visible: continueButton.hovered && App.show.continueTitle !== ""
                                text: App.show.continueTitle
                            }
                            leftPadding: 0
                            rightPadding: 0
                            backgroundDefaultColor: Theme.accent
                            contentItem: Item {
                                anchors {
                                    fill: parent
                                    leftMargin: 16
                                    rightMargin: 16
                                }
                                // the icon stays beside a short label rather than at the edge
                                RowLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width, 18 + 8 + Math.ceil(continueLabel.contentWidth))
                                    spacing: 8
                                    AppIcon {
                                        name: "play"
                                        size: 18
                                        color: Theme.accentInk
                                    }
                                    MarqueeText {
                                        id: continueLabel
                                        Layout.fillWidth: true
                                        color: Theme.accentInk
                                        text: App.show.continueText
                                        fontSize: Theme.bodySize
                                        spacing: 30
                                        marqueeSpeed: 50
                                    }
                                }
                            }
                            onClicked: App.continueWatching()
                        }

                        AppComboBox {
                            id: libraryComboBox
                            textRole: "text"
                            width: Math.max(implicitWidth, Math.min(Ui.sp(157), actionRow.buttonRoom - (continueButton.visible ? continueButton.width : 0)))
                            placeholderText: qsTr("+ Library")
                            currentIndex: -1
                            property int libraryType: -1

                            function rebuildModel() {
                                libraryTypeModel.clear()
                                const types = Ui.libraryTypeNames
                                const lt = App.library.libraryTypeOf(infoPage.currentShow.link)
                                libraryType = lt
                                if (lt === -1) {
                                    for (let i = 0; i < types.length; i++)
                                        libraryTypeModel.append({ text: types[i], disabled: false })
                                    placeholderText = qsTr("+ Library")
                                    currentIndex = -1
                                } else {
                                    libraryTypeModel.append({ text: qsTr("Remove"), disabled: false })
                                    for (let i = 0; i < types.length; i++)
                                        libraryTypeModel.append({ text: types[i], disabled: i === lt })
                                    placeholderText = ""
                                    currentIndex = lt + 1
                                }
                            }

                            Component.onCompleted: rebuildModel()

                            onActivated: (index) => {
                                const lt = App.library.libraryTypeOf(infoPage.currentShow.link)
                                if (lt === -1) {
                                    Ui.addToLibrary(-1, index)
                                } else if (index === 0) {
                                    Ui.removeFromLibrary([infoPage.currentShow.link])
                                } else {
                                    let t = index - 1
                                    if (t !== lt) Ui.addToLibrary(-1, t)
                                }
                                rebuildModel()
                            }

                            model: ListModel { id: libraryTypeModel }

                            // a click on the label adds to Watching; the chevron still opens the list
                            MouseArea {
                                id: addWatching
                                visible: libraryComboBox.libraryType === -1
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                width: parent.width - libraryComboBox.indicatorSpace
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Ui.addToLibrary(-1, 0)
                                    libraryComboBox.rebuildModel()
                                }
                                AppToolTip { visible: addWatching.containsMouse; text: qsTr("Add to %1").arg(Ui.libraryTypeNames[0]) }
                            }
                        }

                        IconButton {
                            id: migrateButton
                            size: "large"
                            visible: libraryComboBox.libraryType !== -1
                            iconName: "arrow-right-left"
                            tip: qsTr("Migrate to another provider…")
                            onClicked: infoMigrateDialog.openForLink(infoPage.currentShow.link)
                        }

                        IconButton {
                            id: openButton
                            size: "large"
                            visible: infoPage.pageUrl !== ""
                            iconName: "external-link"
                            tip: qsTr("Open on %1").arg(infoPage.currentShow.provider?.name ?? "")
                            onClicked: Qt.openUrlExternally(infoPage.pageUrl)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 6
                        visible: App.show.watchedCount > 0 || nextEpisode.due > Ui.now

                        Text {
                            visible: App.show.watchedCount > 0
                            text: App.show.watchedCount >= App.show.episodeCount
                                  ? qsTr("All %1 watched").arg(App.show.episodeCount)
                                  : qsTr("%1 of %2 watched").arg(App.show.watchedCount).arg(App.show.episodeCount)
                            color: Theme.textSecondary
                            font.pixelSize: Ui.sp(Theme.bodySize)
                        }

                        Rectangle {
                            visible: App.show.watchedCount > 0
                            Layout.preferredWidth: Math.min(Ui.sp(360), parent.width)
                            Layout.preferredHeight: 4
                            radius: 2
                            color: Theme.surfaceAlt
                            Rectangle {
                                width: parent.width * Math.min(1, App.show.watchedCount / Math.max(1, App.show.episodeCount))
                                height: parent.height
                                radius: 2
                                color: Theme.accent
                            }
                        }

                        Text {
                            id: nextEpisode
                            readonly property real due: App.show.nextEpisodeAt ? App.show.nextEpisodeAt.getTime() : NaN
                            visible: due > Ui.now
                            text: {
                                const minutes = Math.floor((due - Ui.now) / 60000)
                                const d = Math.floor(minutes / 1440)
                                const h = Math.floor(minutes % 1440 / 60)
                                const m = minutes % 60
                                const left = d > 0 ? qsTr("%1d %2h").arg(d).arg(h)
                                           : h > 0 ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1m").arg(m)
                                return qsTr("Next episode in %1 · %2").arg(left)
                                    .arg(Ui.dateText(App.show.nextEpisodeAt, "weekdayTime"))
                            }
                            color: Theme.textAccent
                            font.pixelSize: Ui.sp(Theme.bodySize)
                        }
                    }

                    Row {
                        id: linksRow
                        spacing: 8

                        property int linkRev: 0
                        function exact(service, page) {
                            void linksRow.linkRev
                            const show = infoPage.currentShow
                            const linked = App.library.trackerLink(show.link, service)
                            return linked.valid ? page + linked.remoteId : ""
                        }

                        Repeater {
                            model: [
                                { name: "AniList", icon: "qrc:/App/resources/images/links/anilist.png",
                                  exact: linksRow.exact("AniList", "https://anilist.co/anime/"),
                                  url: "https://anilist.co/search/anime?search=" },
                                { name: "MyAnimeList", icon: "qrc:/App/resources/images/links/mal.png",
                                  exact: linksRow.exact("MyAnimeList", "https://myanimelist.net/anime/"),
                                  url: "https://myanimelist.net/search/all?q=" },
                                { name: "IMDb", icon: "qrc:/App/resources/images/links/imdb.png",
                                  url: "https://www.imdb.com/find?q=" },
                                { name: "Douban", icon: "qrc:/App/resources/images/links/douban.png",
                                  url: "https://movie.douban.com/subject_search?search_text=" }
                            ]
                            delegate: Item {
                                id: linkButton
                                required property var modelData
                                readonly property string tip: modelData.exact ? qsTr("Open on %1").arg(modelData.name)
                                                                              : qsTr("Search %1").arg(modelData.name)
                                function open() {
                                    Qt.openUrlExternally(linkButton.modelData.exact
                                        ? linkButton.modelData.exact
                                        : linkButton.modelData.url + encodeURIComponent(infoPage.currentShow.title))
                                }
                                width: Ui.sp(28)
                                height: Ui.sp(28)
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Link
                                Accessible.name: tip
                                Keys.onPressed: (event) => {
                                    if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return
                                    event.accepted = true
                                    if (!event.isAutoRepeat) linkButton.open()
                                }

                                Image {
                                    anchors.fill: parent
                                    source: linkButton.modelData.icon
                                    fillMode: Image.PreserveAspectFit
                                    mipmap: true
                                    scale: linkArea.pressed ? 0.92 : (linkArea.containsMouse ? 1.08 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: Theme.dur(100); easing.type: Easing.OutCubic } }
                                }
                                MouseArea {
                                    id: linkArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: linkButton.open()
                                }
                                AppToolTip {
                                    visible: linkArea.containsMouse
                                    text: linkButton.tip
                                }
                                FocusRing { shown: linkButton.activeFocus; radius: 6 }
                            }
                        }
                    }
                }
            }

            Segmented {
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                parts: [
                    { key: "about", label: qsTr("About"), icon: "info", shown: true },
                    { key: "comments", label: showComments.reviews ? qsTr("Reviews") : qsTr("Comments"),
                      icon: "message-circle", shown: showComments.available },
                    { key: "trackers", label: qsTr("Trackers"), icon: "list-checks", shown: true },
                    { key: "download", label: qsTr("Download"), icon: "download", shown: App.show.episodeCount > 0 }
                ].filter(part => part.shown)
                current: infoPage.shownTab
                onPicked: key => infoPage.tab = key
            }

            Card {
                id: downloadCard
                visible: infoPage.shownTab === "download"
                Layout.fillWidth: true
                Layout.maximumWidth: infoPage.contentMax
                implicitHeight: downloadColumn.implicitHeight + 32

                // "next" takes the next unwatched rows, "range" every row from the first box to the second
                property string pick: "range"
                readonly property bool nextShown: App.show.continueIndex >= 0 && downloadNext.rows.length > 0
                                                  && App.show.watchedCount < App.show.episodeCount
                readonly property var rows: {
                    if (pick === "next" && nextShown) return downloadNext.rows
                    return App.show.episodes.episodeRows(startSpinBox.value - 1, endSpinBox.value - 1, 0, true)
                }
                readonly property var counts: visible && infoPage.downloadRevision >= 0 ? App.downloadCounts(rows) : ({})
                readonly property int fresh: rows.length - (counts.downloaded ?? 0) - (counts.queued ?? 0)
                readonly property string summary: {
                    const parts = [rows.length === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(rows.length)]
                    if (counts.downloaded > 0) parts.push(qsTr("%1 downloaded").arg(counts.downloaded))
                    if (counts.queued > 0) parts.push(qsTr("%1 downloading").arg(counts.queued))
                    return parts.join(" · ")
                }

                function pickNext() {
                    pick = "next"
                    const rows = downloadNext.rows
                    if (rows.length === 0) return
                    startSpinBox.value = rows[0] + 1
                    endSpinBox.value = rows[rows.length - 1] + 1
                }
                function pickAll() {
                    pick = "range"
                    startSpinBox.value = startSpinBox.from
                    endSpinBox.value = endSpinBox.to
                }

                QtObject {
                    id: downloadNext
                    // 0: all that remain
                    property int count: Number(App.settings.value("download/nextCount", 3))
                    readonly property var rows: App.show.episodes.episodeRows(
                        Math.max(App.show.continueIndex, App.show.episodes.seasonFirst), App.show.episodes.seasonLast, count)

                    function setCount(n) {
                        count = n
                        App.settings.setValue("download/nextCount", n)
                        downloadCard.pickNext()
                    }
                }

                property string rangeFor: ""
                function resetRange() {
                    const episodes = App.show.episodes
                    const key = [App.show.link, App.show.continueIndex, episodes.season, episodes.seasonLast].join("/")
                    if (key === rangeFor) return
                    rangeFor = key
                    if (nextShown) pickNext()
                    else pickAll()
                }
                Connections {
                    target: App.show
                    function onShowChanged() { Qt.callLater(downloadCard.resetRange) }
                    function onLastWatchedIndexChanged() { Qt.callLater(downloadCard.resetRange) }
                }
                Connections {
                    target: App.show.episodes
                    function onRangeChanged() { Qt.callLater(downloadCard.resetRange) }
                }
                Component.onCompleted: resetRange()

                // values are list positions + 1, shown as episode numbers (Extra for an extra), or as positions
                // in a variety list, whose issue numbers repeat; each end's title shows beside its box
                readonly property bool byNumber: !App.show.episodes.titled
                                                 && (App.show.episodes.season !== 0 || App.show.episodes.seasons.length === 0)
                // reading seasonLast, which notifies with every list, works these out again for a new show
                function label(value) {
                    if (!byNumber || value - 1 > App.show.episodes.seasonLast) return String(value)
                    const n = App.show.episodes.episodeNumber(value - 1)
                    if (n >= 0) return infoPage.numberText(n)
                    return App.show.episodes.episodeExtra(value - 1) ? qsTr("Extra") : String(value)
                }
                function titleOf(value) {
                    return value - 1 <= App.show.episodes.seasonLast ? App.show.episodes.episodeTitle(value - 1) : ""
                }
                function valueOf(text, fallback) {
                    const n = Number(text)
                    if (!byNumber) return Number.isInteger(n) && n > 0 ? n : fallback
                    for (let i = Math.max(App.show.episodes.seasonFirst, 0); i <= App.show.episodes.seasonLast; ++i)
                        if (App.show.episodes.episodeNumber(i) === n) return i + 1
                    return fallback
                }

                ColumnLayout {
                    id: downloadColumn
                    anchors { fill: parent; margins: 16 }
                    spacing: 12

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 16
                        rowSpacing: 10

                        Text {
                            Layout.preferredWidth: Ui.sp(80)
                            text: qsTr("Episodes")
                            color: Theme.textMuted
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            elide: Text.ElideRight
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            // the chevron against its chip, as one control, and clear of the chip after it
                            Row {
                                visible: downloadCard.nextShown
                                spacing: -Ui.sp(6)
                                rightPadding: Ui.sp(6)
                                Chip {
                                    anchors.verticalCenter: parent.verticalCenter
                                    interactive: true
                                    checkable: true
                                    checked: downloadCard.pick === "next"
                                    label: downloadNext.rows.length > 1 ? qsTr("Next %1 unwatched").arg(downloadNext.rows.length)
                                                                        : qsTr("Next unwatched")
                                    onClicked: downloadCard.pickNext()
                                }
                                IconButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: "small"
                                    iconName: "chevron-down"
                                    tip: qsTr("Choose how many")
                                    onClicked: nextCountMenu.toggleFrom(this, 0, height + 4)
                                }
                            }
                            Chip {
                                interactive: true
                                checkable: true
                                checked: downloadCard.pick === "range" && startSpinBox.value === startSpinBox.from
                                         && endSpinBox.value === endSpinBox.to
                                label: App.show.episodes.season !== 0 ? qsTr("This season") : qsTr("All")
                                onClicked: downloadCard.pickAll()
                            }

                            AppMenu {
                                id: nextCountMenu
                                modal: true
                                Action {
                                    text: qsTr("Next unwatched")
                                    checkable: true
                                    checked: downloadNext.count === 1
                                    onTriggered: downloadNext.setCount(1)
                                }
                                Action {
                                    text: qsTr("Next %1 unwatched").arg(3)
                                    checkable: true
                                    checked: downloadNext.count === 3
                                    onTriggered: downloadNext.setCount(3)
                                }
                                Action {
                                    text: qsTr("Next %1 unwatched").arg(5)
                                    checkable: true
                                    checked: downloadNext.count === 5
                                    onTriggered: downloadNext.setCount(5)
                                }
                                Action {
                                    text: qsTr("Next %1 unwatched").arg(10)
                                    checkable: true
                                    checked: downloadNext.count === 10
                                    onTriggered: downloadNext.setCount(10)
                                }
                                Action {
                                    text: qsTr("All remaining")
                                    checkable: true
                                    checked: downloadNext.count <= 0
                                    onTriggered: downloadNext.setCount(0)
                                }
                            }
                        }

                        Text {
                            Layout.preferredWidth: Ui.sp(80)
                            text: qsTr("Range")
                            color: Theme.textMuted
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            AppSpinBox {
                                id: startSpinBox
                                Layout.preferredWidth: Ui.sp(110)
                                from: Math.max(1, App.show.episodes.seasonFirst + 1)
                                to: Math.max(from, App.show.episodes.seasonLast + 1)
                                textFromValue: (value, locale) => downloadCard.label(value)
                                valueFromText: (text, locale) => downloadCard.valueOf(text, startSpinBox.value)
                                validator: RegularExpressionValidator { regularExpression: /\d{0,4}(\.\d?)?/ }
                                Accessible.name: qsTr("From")
                                Accessible.description: startHint.text
                                onValueModified: {
                                    downloadCard.pick = "range"
                                    if (value > endSpinBox.value)
                                        endSpinBox.value = value
                                }
                            }
                            Text {
                                id: startHint
                                readonly property bool mayElide: true
                                visible: text !== ""
                                Layout.maximumWidth: Ui.sp(140)
                                text: downloadCard.titleOf(startSpinBox.value)
                                color: Theme.textMuted
                                font.pixelSize: Ui.sp(Theme.captionSize)
                                elide: Text.ElideRight
                            }

                            AppIcon {
                                name: "arrow-right"
                                size: 18
                                color: Theme.textMuted
                            }

                            AppSpinBox {
                                id: endSpinBox
                                Layout.preferredWidth: Ui.sp(110)
                                from: startSpinBox.from
                                to: startSpinBox.to
                                textFromValue: (value, locale) => downloadCard.label(value)
                                valueFromText: (text, locale) => downloadCard.valueOf(text, endSpinBox.value)
                                validator: startSpinBox.validator
                                Accessible.name: qsTr("To")
                                Accessible.description: endHint.text
                                onValueModified: {
                                    downloadCard.pick = "range"
                                    if (value < startSpinBox.value)
                                        startSpinBox.value = value
                                }
                            }
                            Text {
                                id: endHint
                                readonly property bool mayElide: true
                                visible: text !== ""
                                Layout.maximumWidth: Ui.sp(140)
                                text: downloadCard.titleOf(endSpinBox.value)
                                color: Theme.textMuted
                                font.pixelSize: Ui.sp(Theme.captionSize)
                                elide: Text.ElideRight
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            Layout.preferredWidth: Ui.sp(80)
                            text: qsTr("Quality")
                            color: Theme.textMuted
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            elide: Text.ElideRight
                        }
                        AppComboBox {
                            id: downloadQuality
                            // starts at Maximum quality and sets only the downloads started on this page
                            readonly property int maxHeight: Ui.qualityHeights[currentIndex] ?? -1
                            readonly property bool picked: maxHeight !== App.settings.maxHeight
                            model: Ui.qualityHeights.map(Ui.qualityName)
                            currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                            Layout.preferredHeight: Ui.sp(32)
                            Accessible.name: qsTr("Quality")
                            // a pick holds for its show; another show starts at the Settings quality again
                            property string pickedFor: ""
                            onActivated: pickedFor = App.show.link
                            Connections {
                                target: App.show
                                function onShowChanged() {
                                    if (downloadQuality.pickedFor === App.show.link) return
                                    downloadQuality.pickedFor = ""
                                    downloadQuality.currentIndex = Qt.binding(() => Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight)))
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Theme.border
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: downloadCard.summary
                            color: Theme.textSecondary
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            wrapMode: Text.Wrap
                        }
                        AppButton {
                            // nothing left to fetch in the range, so the button leads to what is there
                            readonly property bool done: downloadCard.fresh <= 0 && downloadCard.rows.length > 0
                            enabled: downloadCard.fresh > 0 || done
                            secondary: done
                            text: downloadCard.fresh === 1 ? qsTr("Download 1 episode")
                                  : downloadCard.fresh > 1 ? qsTr("Download %1 episodes").arg(downloadCard.fresh)
                                  : !done ? qsTr("Download")
                                  : (downloadCard.counts.queued ?? 0) > 0 ? qsTr("Show in Downloads") : qsTr("All downloaded")
                            onClicked: {
                                if (done) Ui.gotoPage(MainWindow.Downloads)
                                else App.downloadEpisodes(downloadCard.rows, downloadQuality.maxHeight)
                            }
                        }
                    }

                    RowLayout {
                        visible: (downloadCard.counts.showQueued ?? 0) > 0
                        Layout.fillWidth: true
                        spacing: 6

                        AppIcon {
                            name: "download"
                            size: 16
                            color: Theme.textMuted
                        }
                        Text {
                            text: qsTr("%1 downloading").arg(downloadCard.counts.showQueued ?? 0)
                            color: Theme.textMuted
                            font.pixelSize: Ui.sp(Theme.compactSize)
                        }
                        LinkText {
                            text: qsTr("Show in Downloads")
                            onClicked: Ui.gotoPage(MainWindow.Downloads)
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }

            Flow {
                visible: infoPage.shownTab === "about" && (infoPage.currentShow.genresString ?? "").length > 0
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: (infoPage.currentShow.genresString ?? "").split(",").map(s => s.trim()).filter(s => s.length > 0)
                    delegate: Chip {
                        id: genreChip
                        required property string modelData
                        readonly property var option: {
                            const provider = infoPage.currentShow.provider
                            return provider && App.providers.currentIndex === App.providers.indexOf(provider.name)
                                   ? Ui.genreOption(App.providers.filterGroups, modelData) : null
                        }
                        label: modelData
                        interactive: true
                        checked: option !== null && Ui.explorerFilters.genre === option.value
                        onClicked: {
                            const provider = infoPage.currentShow.provider
                            Ui.pendingGenre = { provider: provider ? provider.name : "", genre: genreChip.modelData }
                            Ui.gotoPage(MainWindow.Explore)
                        }
                        AppToolTip {
                            visible: genreChip.hovered
                            text: genreChip.checked ? qsTr("Stop browsing by this genre")
                                                    : qsTr("Browse %1 by this genre").arg(infoPage.currentShow.provider
                                                                                          ? infoPage.currentShow.provider.name : "")
                        }
                    }
                }
            }

            Card {
                visible: infoPage.shownTab === "about"
                Layout.fillWidth: true
                Layout.maximumWidth: infoPage.contentMax
                implicitHeight: descCol.implicitHeight + 24

                ColumnLayout {
                    id: descCol
                    anchors {
                        fill: parent
                        margins: 12
                    }
                    spacing: 8

                    Text {
                        text: qsTr("Synopsis")
                        color: Theme.textAccent
                        font {
                            pixelSize: Ui.sp(Theme.labelSize)
                            bold: true
                        }
                    }

                    Item {
                        id: synopsis
                        property bool expanded: false
                        readonly property real lineHeight: descText.lineCount > 0 ? descText.implicitHeight / descText.lineCount : 0
                        readonly property bool clipped: descText.lineCount > 6
                        Layout.fillWidth: true
                        Layout.maximumWidth: Ui.sp(820)
                        implicitHeight: clipped && !expanded ? lineHeight * 5 : descText.implicitHeight
                        clip: true
                        Behavior on implicitHeight { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

                        RichText {
                            id: descText
                            width: parent.width
                            text: infoPage.currentShow.description.length > 0
                                  ? infoPage.currentShow.description : qsTr("No description")
                        }
                        Rectangle {
                            visible: synopsis.clipped && !synopsis.expanded
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: synopsis.lineHeight * 1.5
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.alpha(Theme.surface, 0) }
                                GradientStop { position: 1.0; color: Theme.surface }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: synopsis.expanded = true
                            }
                        }
                    }

                    LinkText {
                        visible: synopsis.clipped
                        // centred under the text, which stops short of a wide card
                        Layout.leftMargin: Math.max(0, (synopsis.width - width) / 2)
                        leftPadding: Ui.sp(12)
                        rightPadding: Ui.sp(12)
                        topPadding: Ui.sp(2)
                        bottomPadding: Ui.sp(2)
                        text: synopsis.expanded ? qsTr("Less") : qsTr("More")
                        color: hovered ? Theme.textPrimary : Theme.textAccent
                        font.weight: Font.DemiBold
                        onClicked: synopsis.expanded = !synopsis.expanded
                    }
                }
            }

            AboutShow {
                visible: infoPage.shownTab === "about"
                Layout.fillWidth: true
                Layout.maximumWidth: infoPage.contentMax
                show: infoPage.currentShow
            }

            CommentsView {
                visible: infoPage.shownTab === "comments"
                Layout.fillWidth: true
                Layout.maximumWidth: infoPage.contentMax
                thread: showComments
                scrolls: false
                threadControl: infoPage.commentsPerEpisode ? threadPicker : null
            }

            ColumnLayout {
                visible: infoPage.shownTab === "trackers" && trackerPanel.services.length === 0
                Layout.fillWidth: true
                Layout.maximumWidth: infoPage.contentMax
                spacing: 12
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Sign in to a watch list such as AniList or MyAnimeList to keep it in step with what you watch.")
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.bodySize)
                    wrapMode: Text.Wrap
                }
                AppButton {
                    text: qsTr("Sign in")
                    onClicked: Ui.root.openSettings("accounts", qsTr("Watch lists"))
                }
            }

            TrackerPanel {
                id: trackerPanel
                visible: infoPage.shownTab === "trackers" && services.length > 0
                Layout.maximumWidth: infoPage.contentMax
                showLink: infoPage.currentShow.link
                showTitle: infoPage.currentShow.title
                watched: App.show.watchedMains
                onLinksChanged: linksRow.linkRev++
            }

            Item { Layout.preferredHeight: 12 }
        }
    }

    Popup {
        id: coverPopup
        modal: true
        focus: true
        padding: 0
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        anchors.centerIn: parent
        readonly property real aspect: infoPage.currentShow.coverAspect > 0
                                       ? infoPage.currentShow.coverAspect : Ui.coverAspect
        height: aspect < 1 ? width * aspect : Math.min(Ui.appHeight > 0 ? Ui.appHeight * 0.85 : 880, 880)
        width: aspect < 1 ? Math.min(Ui.appWidth > 0 ? Ui.appWidth * 0.8 : 1280, 1280) : height / aspect
        Overlay.modal: Rectangle { color: Theme.scrim }
        background: Rectangle { color: "transparent" }
        contentItem: Rectangle {
            color: "transparent"
            radius: 12
            clip: true
            Image {
                anchors.fill: parent
                source: infoPage.currentShow.detailCover
                fillMode: Image.PreserveAspectFit
                asynchronous: true
            }
            TapHandler { onTapped: coverPopup.close() }
        }
    }

    Keys.onPressed: (event) => {
        if (event.isAutoRepeat) return
        if (event.key === Qt.Key_Space)
            App.continueWatching()
        else if (event.key === Qt.Key_Escape)
            infoPage.forceActiveFocus()
        else if (event.key === Qt.Key_Slash && epFilterField.visible)
            epFilterField.forceActiveFocus()
        else
            return
        event.accepted = true
    }

    MigrateDialog { id: infoMigrateDialog }

    // the site's tallies, facts, cast and crew and related shows, under the synopsis
    component AboutShow: ColumnLayout {
        id: about
        required property var show
        property bool allCast: false
        property bool allRelated: false
        readonly property int shortList: 12
        readonly property var crewLines: {
            const lines = []
            for (const person of about.show.crew) {
                const line = lines.find(entry => entry.role === person.role)
                if (line) line.names.push(person.name)
                else lines.push({ role: person.role, names: [person.name] })
            }
            return lines
        }
        spacing: 14

        Connections {
            target: about.show
            function onShowChanged() {
                about.allCast = false
                about.allRelated = false
            }
        }

        function factLabel(key) {
            switch (key) {
            case "names": return qsTr("Other names")
            case "type": return qsTr("Type")
            case "season": return qsTr("Season")
            case "region": return qsTr("Region")
            case "language": return qsTr("Language")
            case "studio": return qsTr("Studio")
            case "producer": return qsTr("Producers")
            case "network": return qsTr("Broadcaster")
            case "length": return qsTr("Length")
            case "rating": return qsTr("Age rating")
            case "themes": return qsTr("Themes")
            case "demographic": return qsTr("Demographic")
            case "uploader": return qsTr("Uploader")
            }
            return key
        }
        function countLook(key) {
            switch (key) {
            case "favourites": return { label: qsTr("Favourites"), icon: "heart" }
            case "followers": return { label: qsTr("Followers"), icon: "users" }
            case "likes": return { label: qsTr("Likes"), icon: "thumbs-up" }
            case "dislikes": return { label: qsTr("Dislikes"), icon: "thumbs-down" }
            case "comments": return { label: qsTr("Comments"), icon: "message-circle" }
            case "danmaku": return { label: qsTr("Danmaku"), icon: "message-square" }
            case "coins": return { label: qsTr("Coins"), icon: "coins" }
            case "shares": return { label: qsTr("Shares"), icon: "share-2" }
            case "ratings": return { label: qsTr("Ratings"), icon: "star" }
            case "reviews": return { label: qsTr("Reviews"), icon: "message-circle" }
            }
            return { label: key, icon: "info" }
        }

        // the header's score chip names the ratings count beside a plain score, one not zero
        readonly property var tallies: about.show.counts.filter(c => c.key !== "ratings"
                                                                || !/^(?!0+(\.0+)?$)\d+(\.\d+)?$/.test((about.show.rating ?? "").trim()))
        LabelMenu { id: aboutMenu }
        Flow {
            visible: about.tallies.length > 0
            Layout.fillWidth: true
            spacing: 16
            Repeater {
                model: about.tallies
                delegate: Row {
                    id: tally
                    required property var modelData
                    readonly property var look: about.countLook(modelData.key)
                    spacing: 6
                    Accessible.role: Accessible.StaticText
                    Accessible.name: countText.text + " " + tally.look.label
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: tally.look.icon
                        size: Ui.sp(16)
                        color: Theme.textMuted
                    }
                    Text {
                        id: countText
                        anchors.verticalCenter: parent.verticalCenter
                        text: App.explorer.viewsText(tally.modelData.count, about.show.provider?.language ?? "")
                        color: Theme.textPrimary
                        font.pixelSize: Ui.sp(Theme.compactSize)
                        font.bold: true
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: tally.look.label.toLocaleLowerCase()
                        color: Theme.textMuted
                        font.pixelSize: Ui.sp(Theme.compactSize)
                    }
                }
            }
        }

        Card {
            visible: about.show.facts.length > 0
            Layout.fillWidth: true
            implicitHeight: factColumn.implicitHeight + 24
            ColumnLayout {
                id: factColumn
                anchors { fill: parent; margins: 12 }
                spacing: 6
                // the widest label, capped in sp: a cap by the card's width rearranged the rows mid-layout
                readonly property real labelWidth: Math.min(Ui.sp(180), Math.ceil(about.show.facts.reduce(
                    (most, fact) => Math.max(most, factMetrics.advanceWidth(about.factLabel(fact.key))), Ui.sp(110))))
                FontMetrics { id: factMetrics; font.pixelSize: Ui.sp(Theme.compactSize) }
                Repeater {
                    model: about.show.facts
                    delegate: RowLayout {
                        id: fact
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 16
                        Text {
                            Layout.preferredWidth: factColumn.labelWidth
                            Layout.alignment: Qt.AlignTop
                            text: about.factLabel(fact.modelData.key)
                            color: Theme.textMuted
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            elide: Text.ElideRight
                        }
                        // an uploader with an id opens their videos in Explore, as a card's byline does
                        LinkText {
                            visible: fact.modelData.key === "uploader" && about.show.uploaderId !== ""
                            Layout.fillWidth: true
                            text: fact.modelData.value
                            color: hovered ? Theme.textPrimary : Theme.textAccent
                            elide: Text.ElideRight
                            onClicked: {
                                const provider = about.show.provider
                                Ui.pendingGenre = { provider: provider ? provider.name : "", uploader: about.show.uploaderId,
                                                    uploaderName: fact.modelData.value }
                                Ui.gotoPage(MainWindow.Explore)
                            }
                            AppToolTip {
                                text: qsTr("Videos by %1").arg(fact.modelData.value)
                                visible: parent.hovered
                            }
                        }
                        ColumnLayout {
                            id: factBox
                            property bool open: false
                            readonly property real lineHeight: factValue.lineCount > 0 ? factValue.implicitHeight / factValue.lineCount : 0
                            readonly property bool long: factValue.lineCount > 5
                            visible: !(fact.modelData.key === "uploader" && about.show.uploaderId !== "")
                            Layout.fillWidth: true
                            spacing: 2
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: factBox.long && !factBox.open ? factBox.lineHeight * 4 : factValue.implicitHeight
                                clip: true
                                RichText {
                                    id: factValue
                                    width: parent.width
                                    textFormat: TextEdit.PlainText
                                    text: fact.modelData.value
                                    font.pixelSize: Ui.sp(Theme.compactSize)
                                }
                            }
                            LinkText {
                                visible: factBox.long
                                text: factBox.open ? qsTr("Less") : qsTr("More")
                                onClicked: factBox.open = !factBox.open
                            }
                        }
                    }
                }
            }
        }

        Card {
            visible: about.show.cast.length > 0 || about.show.crew.length > 0
            Layout.fillWidth: true
            implicitHeight: peopleColumn.implicitHeight + 24
            ColumnLayout {
                id: peopleColumn
                anchors { fill: parent; margins: 12 }
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: about.show.cast.length > 0 ? qsTr("Cast") : qsTr("Crew")
                        color: Theme.textAccent
                        font.pixelSize: Ui.sp(Theme.labelSize)
                        font.bold: true
                    }
                    LinkText {
                        visible: about.show.cast.length > about.shortList
                        text: about.allCast ? qsTr("Less") : qsTr("All %1").arg(about.show.cast.length)
                        color: hovered ? Theme.textPrimary : Theme.textAccent
                        onClicked: about.allCast = !about.allCast
                    }
                }
                Flow {
                    visible: about.show.cast.length > 0
                    Layout.fillWidth: true
                    spacing: 10
                    FontMetrics { id: castMetrics; font.pixelSize: Ui.sp(Theme.captionSize) }
                    Repeater {
                        model: about.allCast ? about.show.cast : about.show.cast.slice(0, about.shortList)
                        delegate: Column {
                            id: person
                            required property var modelData
                            width: Ui.sp(84)
                            spacing: 4
                            Accessible.role: Accessible.StaticText
                            Accessible.name: [modelData.name, modelData.role].filter(part => part).join(", ")
                            Avatar {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Ui.sp(56)
                                height: width
                                source: person.modelData.photo
                                name: person.modelData.name
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: aboutMenu.show(person.modelData.name)
                                }
                            }
                            // selectable, so part of a name can be searched for; two lines' room, so roles line up
                            RichText {
                                width: parent.width
                                height: Math.max(implicitHeight, Math.ceil(castMetrics.lineSpacing * 2))
                                textFormat: TextEdit.PlainText
                                text: person.modelData.name
                                searchesWhole: true
                                color: Theme.textPrimary
                                font.pixelSize: Ui.sp(Theme.captionSize)
                                horizontalAlignment: TextEdit.AlignHCenter
                            }
                            RichText {
                                width: parent.width
                                visible: text !== ""
                                textFormat: TextEdit.PlainText
                                text: person.modelData.role
                                searchesWhole: true
                                color: Theme.textMuted
                                font.pixelSize: Ui.sp(Theme.captionSize)
                                horizontalAlignment: TextEdit.AlignHCenter
                            }
                        }
                    }
                }
                Repeater {
                    model: about.crewLines
                    delegate: RichText {
                        required property var modelData
                        Layout.fillWidth: true
                        textFormat: TextEdit.PlainText
                        text: modelData.role ? Ui.labelled(modelData.role, modelData.names.join(", ")) : modelData.names.join(", ")
                        font.pixelSize: Ui.sp(Theme.compactSize)
                    }
                }
            }
        }

        Card {
            visible: about.show.related.length > 0
            Layout.fillWidth: true
            implicitHeight: relatedColumn.implicitHeight + 24
            ColumnLayout {
                id: relatedColumn
                anchors { fill: parent; margins: 12 }
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Related")
                        color: Theme.textAccent
                        font.pixelSize: Ui.sp(Theme.labelSize)
                        font.bold: true
                    }
                    LinkText {
                        visible: about.show.related.length > relatedFlow.shortCount
                        text: about.allRelated ? qsTr("Less") : qsTr("All %1").arg(about.show.related.length)
                        color: hovered ? Theme.textPrimary : Theme.textAccent
                        onClicked: about.allRelated = !about.allRelated
                    }
                }
                Flow {
                    id: relatedFlow
                    // a video's related are videos, so they take its shape
                    readonly property real aspect: about.show.coverAspect > 0 && about.show.coverAspect < 1
                                                   ? about.show.coverAspect : Ui.coverAspect
                    // whole columns near the usual tile width, so every row ends at the card's edge
                    readonly property int columns: Math.max(1, Math.round((width + spacing)
                                                                          / ((aspect < 1 ? Ui.sp(168) : Ui.sp(112)) + spacing)))
                    readonly property real tileWidth: Math.floor((width - (columns - 1) * spacing) / columns)
                    // two full rows until All
                    readonly property int shortCount: columns * 2
                    Layout.fillWidth: true
                    spacing: 12
                    Repeater {
                        model: about.allRelated ? about.show.related : about.show.related.slice(0, relatedFlow.shortCount)
                        delegate: Item {
                            id: tile
                            required property var modelData
                            width: relatedFlow.tileWidth
                            height: tileColumn.implicitHeight
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Link
                            Accessible.name: [modelData.title, modelData.note].filter(part => part).join(", ")
                            function open() {
                                if (modelData.link === "") {
                                    Ui.searchProviders(modelData.title)
                                    return
                                }
                                const provider = about.show.provider
                                App.openShowInfo(modelData.link, provider ? provider.name : "", modelData.title, modelData.cover)
                            }
                            Keys.onPressed: event => {
                                if (event.isAutoRepeat) return
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                    event.accepted = true
                                    tile.open()
                                }
                            }
                            Column {
                                id: tileColumn
                                width: parent.width
                                spacing: 4
                                CoverTile {
                                    width: parent.width
                                    height: Math.round(width * relatedFlow.aspect)
                                    source: tile.modelData.cover
                                    border.color: tileArea.containsMouse ? Theme.accent : Theme.border
                                    border.width: 1
                                }
                                Item {
                                    width: parent.width
                                    // two lines high whatever the title, so the notes of a row line up
                                    height: tileTitle.implicitHeight / Math.max(1, tileTitle.lineCount) * 2
                                    Text {
                                        id: tileTitle
                                        width: parent.width
                                        text: tile.modelData.title
                                        color: tileArea.containsMouse ? Theme.textAccent : Theme.textPrimary
                                        font.pixelSize: Ui.sp(Theme.captionSize)
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    width: parent.width
                                    visible: text !== ""
                                    text: tile.modelData.link === "" ? qsTr("Search other sites") : tile.modelData.note
                                    color: Theme.textMuted
                                    font.pixelSize: Ui.sp(Theme.captionSize)
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: tileArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton) aboutMenu.show(tile.modelData.title)
                                    else tile.open()
                                }
                            }
                            AppToolTip {
                                visible: tileArea.containsMouse && (tileTitle.truncated
                                                                    || tile.modelData.note !== "" && tile.modelData.link === "")
                                text: tileTitle.truncated ? tile.Accessible.name : tile.modelData.note
                            }
                            FocusRing { shown: tile.activeFocus; radius: 6 }
                        }
                    }
                }
            }
        }
    }

    AppMenu {
        id: episodeMenu
        modal: true
        property int index: -1
        property bool watched: false
        property bool preview: false
        property int downloadState: 0
        property int season: 0
        property string pageUrl: ""
        readonly property bool seasons: App.show.episodes.seasons.length > 0 && season > 0

        // at: the row, when a key opened the menu
        function show(index, watched, preview, downloadState, season, at) {
            episodeMenu.index = index
            episodeMenu.watched = watched
            episodeMenu.preview = preview
            episodeMenu.downloadState = downloadState
            episodeMenu.season = season
            episodeMenu.pageUrl = App.episodeUrl(index)
            if (at) popup(at, Ui.sp(60), at.height / 2)
            else popup()
        }

        Action { text: qsTr("Play"); icon.name: "play"; onTriggered: App.playFromEpisodeList(episodeMenu.index, false) }
        Action { text: qsTr("Queue"); icon.name: "list-plus"; onTriggered: App.playFromEpisodeList(episodeMenu.index, true) }
        Action {
            property bool shown: episodeMenu.downloadState === 0
            text: qsTr("Download")
            icon.name: "download"
            onTriggered: App.downloadCurrentShow(episodeMenu.index, -1, downloadQuality.maxHeight)
        }
        Action {
            property bool shown: episodeMenu.downloadState > 0
            text: qsTr("Show in Downloads")
            icon.name: "download-done"
            onTriggered: Ui.gotoPage(MainWindow.Downloads)
        }
        TextMenu.Separator {}
        Action {
            property bool shown: !episodeMenu.preview
            text: episodeMenu.watched ? qsTr("Mark unwatched") : qsTr("Mark watched")
            icon.name: episodeMenu.watched ? "eye-off" : "eye"
            property string hint: Ui.keyFor("toggleWatched")
            onTriggered: infoPage.markMany(episodeMenu.index, episodeMenu.index, !episodeMenu.watched, 0)
        }
        Action {
            property bool shown: !episodeMenu.preview
            text: qsTr("Mark watched up to here")
            icon.name: "list-checks"
            onTriggered: infoPage.markMany(0, episodeMenu.index, true, 0)
        }
        AppMenu {
            title: qsTr("Mark all")
            iconName: "check"
            Action { text: qsTr("Watched"); icon.name: "eye"; onTriggered: infoPage.markMany(0, -1, true, 0) }
            Action { text: qsTr("Unwatched"); icon.name: "eye-off"; onTriggered: infoPage.markMany(0, -1, false, 0) }
            Action {
                property bool shown: episodeMenu.seasons
                text: qsTr("Season %1 watched").arg(episodeMenu.season)
                icon.name: "eye"
                onTriggered: infoPage.markMany(0, -1, true, episodeMenu.season)
            }
            Action {
                property bool shown: episodeMenu.seasons
                text: qsTr("Season %1 unwatched").arg(episodeMenu.season)
                icon.name: "eye-off"
                onTriggered: infoPage.markMany(0, -1, false, episodeMenu.season)
            }
        }
        TextMenu.Separator {}
        Action {
            text: qsTr("Copy title")
            icon.name: "copy"
            onTriggered: App.copyToClipboard(App.show.episodes.episodeLabel(episodeMenu.index))
        }
        Action {
            text: qsTr("Search the web")
            icon.name: "globe"
            onTriggered: Ui.searchWeb(App.show.title + " " + App.show.episodes.episodeLabel(episodeMenu.index))
        }
        Action {
            property bool shown: episodeMenu.pageUrl !== ""
            text: qsTr("Copy episode link")
            icon.name: "link"
            onTriggered: App.copyToClipboard(episodeMenu.pageUrl)
        }
        Action {
            property bool shown: episodeMenu.pageUrl !== ""
            text: qsTr("Open episode on %1").arg(infoPage.currentShow.provider?.name ?? "")
            icon.name: "external-link"
            onTriggered: Qt.openUrlExternally(episodeMenu.pageUrl)
        }
    }

    AppMenu {
        id: titleMenu
        modal: true
        readonly property string showTitle: infoPage.currentShow.title
        readonly property string site: infoPage.currentShow.provider?.name ?? ""

        function searchWeb() { Ui.searchWeb(showTitle) }

        Action { text: qsTr("Copy title"); icon.name: "copy"; onTriggered: App.copyToClipboard(titleMenu.showTitle) }
        Action {
            property bool shown: infoPage.pageUrl !== ""
            text: qsTr("Copy link")
            icon.name: "link"
            onTriggered: App.copyToClipboard(infoPage.pageUrl)
        }
        Action {
            property bool shown: infoPage.pageUrl !== ""
            text: qsTr("Open on %1").arg(titleMenu.site)
            icon.name: "external-link"
            onTriggered: Qt.openUrlExternally(infoPage.pageUrl)
        }
        TextMenu.Separator {}
        Action { text: qsTr("Search providers for this title"); icon.name: "search"; onTriggered: Ui.searchProviders(titleMenu.showTitle) }
        Action { text: qsTr("Search the web"); icon.name: "globe"; onTriggered: titleMenu.searchWeb() }
        TextMenu.Separator {}
        Action { text: qsTr("Check for new episodes"); icon.name: "refresh-cw"; onTriggered: App.reloadShow() }
    }

    Component.onCompleted: {
        shownLink = App.show.link
        // a show loaded before this page was first built gets its thread here
        if (App.show.exists) {
            commentEpisode = defaultCommentEpisode()
            openComments()
        }
        infoPage.forceActiveFocus()
    }
}
