pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

// one list scrolls it all, the show's head before the episodes and the other tabs after them
Item {
    id: infoPage
    focus: true
    readonly property var currentShow: App.show
    readonly property string pageUrl: currentShow.link !== "" ? App.showUrl(-1, false) : ""
    readonly property string siteName: currentShow.provider?.name ?? ""
    readonly property real inner: width - 2 * Ui.pageMargin
    // episodes, about, comments, trackers or download; one with nothing to show falls back to about
    property string tab: "episodes"
    // the page shows but the rest is still on its way or failed
    readonly property bool waits: App.show.arriving || App.show.failure !== ""
    // threads of single episodes are there once the episodes are
    readonly property bool commentsThere: showComments.available || waits && App.show.failure === "" && commentThreads.episodes
    readonly property string shownTab: tab === "comments" && !commentsThere
                                       || tab === "download" && App.show.episodeCount === 0
                                       || tab === "episodes" && App.show.episodes.count === 0 && !waits ? "about" : tab
    property var tabScroll: ({})
    // the strip stays put while in view; once scrolled past, each tab returns where it was left
    function openTab(key, then) {
        if (key === shownTab) {
            then?.()
            return
        }
        fade.turn(() => {
            const top = Math.max(0, tabs.y - pane.starts)
            const from = list.contentY - list.originY
            tabScroll[shownTab] = from
            const to = from < top ? from : Math.max(top, tabScroll[key] ?? top)
            tab = key
            list.holdAt(to)
            then?.()
        })
    }
    function keepPlace(change) {
        const from = list.contentY - list.originY
        list.least = from > 1 ? from + list.height : 0
        change()
        list.forceLayout()
        list.contentY = list.originY + from
    }

    CommentList { id: showComments }
    readonly property var commentThreads: showComments.threadsOf(infoPage.siteName, App.show.link)
    readonly property bool commentsPerEpisode: commentThreads.episodes && App.show.soleEpisodeLink() === ""
    // "" is the show's own thread, else the episode whose thread the tab shows
    property string commentEpisode: ""
    function defaultCommentEpisode() {
        if (!commentsPerEpisode || commentThreads.show) return ""
        const playing = App.show.rowOfLink(App.playlist.currentItemLink())
        return App.show.episodeLink(playing >= 0 ? playing : Math.max(App.show.continueIndex, 0))
    }
    // fetched only while the tab shows, else just named so the tab knows it is there
    function openComments() {
        const sole = App.show.soleEpisodeLink()
        showComments.open(infoPage.siteName, App.show.link, sole !== "" ? sole : commentEpisode, shownTab === "comments")
    }
    property string lastTab: "episodes"
    // pick boxes need every row, so filters are cleared and put back after
    property var filters: null
    function showEveryRow() {
        filters = { text: epFilterField.text, only: App.show.episodes.only }
        epFilterField.text = ""
        App.show.episodes.only = "all"
        App.show.episodes.part = -1
    }
    onShownTabChanged: {
        if (shownTab === "comments") followComments()
        if (shownTab === "download") showEveryRow()
        else if (lastTab === "download") {
            if (filters) {
                App.show.episodes.only = filters.only
                epFilterField.text = filters.text
            }
            App.show.episodes.showPlace()
        }
        lastTab = shownTab
    }
    readonly property var coming: App.show.coming
    readonly property bool caughtUp: coming.at !== undefined
    readonly property string comingText: {
        if (!caughtUp) return ""
        const days = Ui.daysTo(coming.at)
        if (coming.at <= 0 || days < 0 || (coming.exact && coming.at <= Ui.now)) return qsTr("All caught up")
        const at = new Date(coming.at)
        const day = days === 0 ? qsTr("today") : days === 1 ? qsTr("tomorrow") : qsTr("on %1").arg(Ui.dateText(at, days < 7 ? "dayName" : "day"))
        const name = coming.tag || qsTr("Next episode")
        return coming.exact ? qsTr("%1 %2, %3").arg(name).arg(day).arg(Ui.clockText(at)) : qsTr("%1 likely %2").arg(name).arg(day)
    }
    readonly property var threadChoices: {
        void App.show.link
        void App.show.episodeCount
        return (commentThreads.show ? [{ label: qsTr("Whole show"), link: "" }] : [])
               .concat(commentsPerEpisode ? App.show.episodeChoices() : [])
    }
    function numberText(number) { return Math.floor(number) === number ? String(number) : number.toFixed(1) }
    // a thread picked by hand stays, any other follows the episode watched
    property bool threadPicked: false
    function pickThread(index) {
        const choice = threadChoices[index]
        if (!choice) return
        threadPicked = true
        commentEpisode = choice.link
        openComments()
    }
    function followComments() {
        if (!threadPicked) commentEpisode = defaultCommentEpisode()
        // later, since opening notifies showComments.available, which shownTab reads
        Qt.callLater(openComments)
    }
    Component {
        id: threadPicker
        RowLayout {
            id: picker
            spacing: Ui.sp(2)
            readonly property int at: Math.max(0, infoPage.threadChoices.findIndex(choice => choice.link === infoPage.commentEpisode))
            readonly property int first: infoPage.commentThreads.show ? 1 : 0
            // the episode list's own number for a row
            function boxOf(index) {
                const choice = infoPage.threadChoices[index]
                return choice?.tag ?? ""
            }
            function nameOf(index) {
                if (index < picker.first) return qsTr("Whole show")
                const box = boxOf(index)
                return box === "" ? infoPage.threadChoices[index]?.label ?? "" : infoPage.threadChoices[index].titled ? box : qsTr("Episode %1").arg(box)
            }
            function pick(index) {
                threadPopup.kept?.close()
                infoPage.pickThread(index)
            }

            IconButton {
                size: "large"
                iconName: "chevron-left"
                tip: qsTr("Previous episode")
                enabled: picker.at > 0
                onClicked: infoPage.pickThread(picker.at - 1)
            }
            AppButton {
                id: pill
                secondary: true
                text: picker.nameOf(picker.at)
                // an extra's title, which is site data, may be cut
                Layout.maximumWidth: Ui.sp(240)
                property bool mayElide: true
                rightPadding: Ui.sp(32)
                Accessible.name: qsTr("Thread: %1").arg(text)
                onClicked: threadPopup.made().toggle()
                AppIcon {
                    anchors { right: parent.right; rightMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
                    name: "chevron-down"
                    size: Ui.sp(14)
                    color: pill.inkColor
                }

                Later {
                    id: threadPopup
                    anchors.fill: parent
                    AppPopup {
                        id: threadList
                        property bool above: false
                        toggledByParent: true
                        focus: true
                        padding: Ui.sp(10)
                        margins: Ui.sp(8)
                        y: above ? -height - Ui.sp(6) : pill.height + Ui.sp(6) + Ui.hang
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
                                // an issue is a word, not a number
                                readonly property bool wordy: App.show.episodes.titled
                                readonly property int columns: Math.max(1, Math.min(wordy ? 5 : 8, count))
                                property int pointed: -1
                                Layout.preferredWidth: columns * cellWidth + (count > columns * 6 ? Ui.sp(Theme.scrollbarGutter) : 0)
                                Layout.preferredHeight: Math.min(Math.ceil(count / columns), 6) * cellHeight
                                cellWidth: Ui.sp(wordy ? 96 : 56)
                                cellHeight: Ui.sp(42)
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: Math.max(0, infoPage.threadChoices.length - picker.first)
                                ScrollBar.vertical: AppScrollBar {}
                                Keys.onSpacePressed: if (currentIndex >= 0) picker.pick(currentIndex + picker.first)
                                Keys.onReturnPressed: if (currentIndex >= 0) picker.pick(currentIndex + picker.first)
                                Keys.onEnterPressed: if (currentIndex >= 0) picker.pick(currentIndex + picker.first)
                                Accessible.role: Accessible.List
                                Accessible.name: qsTr("Episodes")

                                delegate: Item {
                                    id: cell
                                    required property int index
                                    width: grid.cellWidth
                                    height: grid.cellHeight
                                    Accessible.role: Accessible.Button
                                    Accessible.name: infoPage.threadChoices[cell.index + picker.first]?.label ?? ""
                                    Accessible.onPressAction: picker.pick(index + picker.first)
                                    EpisodeTile {
                                        anchors { fill: parent; margins: Ui.sp(3) }
                                        form: "box"
                                        tag: picker.boxOf(cell.index + picker.first)
                                        now: cell.index + picker.first === picker.at
                                        keyed: grid.activeFocus && cell.GridView.isCurrentItem
                                        onHoveredChanged: grid.pointed = hovered ? cell.index : grid.pointed === cell.index ? -1 : grid.pointed
                                        onPlayed: picker.pick(cell.index + picker.first)
                                    }
                                }
                            }
                            Text {
                                readonly property int shown: grid.pointed >= 0 ? grid.pointed : grid.currentIndex
                                Layout.fillWidth: true
                                Layout.maximumWidth: Math.max(grid.width, Ui.sp(220))
                                visible: grid.count > 0
                                text: infoPage.threadChoices[shown + picker.first]?.label ?? ""
                                color: Theme.textSecondary
                                font.pixelSize: Ui.tp(Theme.captionSize)
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
            IconButton {
                size: "large"
                iconName: "chevron-right"
                tip: qsTr("Next episode")
                enabled: picker.at < infoPage.threadChoices.length - 1
                onClicked: infoPage.pickThread(picker.at + 1)
            }
        }
    }

    HoverHandler { cursorShape: Qt.ArrowCursor }

    // overwrites many rows' progress, so it offers Undo and pushes once that has passed
    function markMany(first, last, watched, season) {
        const before = App.show.watchState()
        const link = App.show.link
        const stored = App.library.placeOf(link)
        const seen = App.show.watchedRows()
        const marked = App.show.markRange(first, last, watched, season)
        if (marked.length === 0) return
        const told = App.markedEpisode(link)
        for (const group of progressGroups(App.show.watchState(), marked)) App.library.markEpisodes(link, group.rows, group.progress)
        // the ones that already were as marked do not count
        const changed = Math.abs(App.show.watchedRows() - seen)
        if (watched && changed === 0) return
        const tag = first === last ? App.show.episodes.tagOf(first) : ""
        Ui.offerUndo(/^[\d.-]+$/.test(tag) ? (watched ? qsTr("Marked episode %1 as watched.") : qsTr("Marked episode %1 as unwatched.")).arg(tag)
                     : season > 0 ? (watched ? qsTr("Marked season %1 watched.") : qsTr("Marked season %1 unwatched.")).arg(season)
                     : watched ? (changed === 1 ? qsTr("Marked 1 episode watched.") : qsTr("Marked %1 episodes watched.").arg(changed))
                     : first === last ? qsTr("Marked 1 episode unwatched.") : qsTr("Marked all episodes unwatched."),
                     () => {
                         const open = App.show.link === link
                         const groups = open ? App.show.restoreWatchState(before, marked) : infoPage.progressGroups(before, marked)
                         for (const group of groups)
                             App.library.markEpisodes(link, group.rows, group.progress)
                         // restoreWatchState moves an open show's pointer back
                         if (!open)
                             App.library.updateProgress(link, before.place, Number(before.progress[before.place] ?? 0))
                         // the stored place itself, as it may lie past the list; a reloaded list restores none
                         if (groups.length > 0) App.library.restorePlace(link, stored)
                     },
                     () => App.pushMarked(link, told))
    }

    function progressGroups(state, rows) {
        const byProgress = {}
        for (const row of rows) {
            const progress = Number(state.progress[row] ?? 0)
            if (!byProgress[progress]) byProgress[progress] = []
            byProgress[progress].push(row)
        }
        return Object.keys(byProgress).map(progress => ({ progress: Number(progress), rows: byProgress[progress] }))
    }

    function dateText(text) {
        const at = (text ?? "").trim().match(/^(\d{4})-(\d{2})-(\d{2})(?: (\d{2}):(\d{2})(?::\d{2})?)?$/)
        if (!at) return (text ?? "").trim()
        const moment = new Date(Number(at[1]), Number(at[2]) - 1, Number(at[3]), Number(at[4] ?? 0), Number(at[5] ?? 0))
        return Ui.dateText(moment, "dayYear") + (at[4] ? " " + Ui.clockText(moment) : "")
    }
    function airedSince(dates) {
        const range = (dates ?? "").trim().match(/^(.*\S)\s+to\s+(\S.*)$/)
        if (!range) return dateText(dates)
        return range[2] === "?" ? qsTr("Since %1").arg(dateText(range[1]))
                                : dateText(range[1]) + " – " + dateText(range[2])
    }
    // a plain score is followed by the site's count of ratings, which About then leaves out
    readonly property bool ratingsInHeadline: /^\d+(\.\d+)?$/.test(currentShow.rating)
    readonly property var headline: {
        const show = currentShow
        const fact = key => show.facts.find(one => one.key === key)?.value ?? ""
        const updated = dateText(show.updateTime)
        return [
            show.status,
            airedSince(show.releaseDate),
            fact("length"),
            fact("studio"),
            show.views && qsTr("%1 views").arg(show.views),
            // a bare day needs saying what it is, a site's own words do not
            updated !== (show.updateTime ?? "").trim() ? qsTr("Updated %1").arg(updated) : updated
        ].filter(part => part)
    }
    readonly property string ratingCount: {
        const ratings = ratingsInHeadline ? currentShow.counts.find(count => count.key === "ratings") : undefined
        return ratings ? qsTr("%1 ratings").arg(App.results.viewsText(ratings.count, currentShow.provider?.language ?? "")) : ""
    }

    onVisibleChanged: {
        if (!visible) return
        App.show.episodes.refreshProgress()
        underWay = App.downloadsUnderWay()
        if (shownTab === "comments") followComments()
    }

    // how far the downloads of this show are, by row
    property var underWay: ({})
    Timer {
        interval: 500
        repeat: true
        running: infoPage.visible && App.downloads.active > 0
        onTriggered: infoPage.underWay = App.downloadsUnderWay()
        onRunningChanged: infoPage.underWay = App.downloadsUnderWay()
    }
    property int downloadRevision: 0
    function bumpDownloads() {
        downloadRevision++
        underWay = App.downloadsUnderWay()
    }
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
    function downloadRow(row, state) {
        if (state === 2) App.playFromEpisodeList(row, false)
        else if (state > 0) Ui.gotoPage(MainWindow.Downloads)
        else App.downloadCurrentShow(row, -1, downloadQuality.maxHeight)
    }

    // cached tracker entries, read without asking the trackers
    readonly property var trackers: {
        void App.trackers.authenticatedCount
        return App.trackers.authenticatedNames()
    }
    property int trackerRevision: 0
    // of the season the user is in, where the show has several entries
    function trackerEntry(service) {
        void trackerRevision
        void App.show.lastWatchedNumber
        return App.links.entry(App.show.link, service)
    }
    Connections {
        target: App.links
        function onChanged(show) { if (show === App.show.link) infoPage.trackerRevision++ }
    }

    function openMigrate() { build(infoMigrateDialog).openForLink(App.show.link) }
    // one built ahead spreads over frames, and asking for it meanwhile finishes it
    function buildAhead(later) {
        if (later.active) return
        later.asynchronous = true
        later.active = true
    }
    function build(later): var {
        later.asynchronous = false
        return later.made()
    }

    // after the page is laid out for its show, or the scroll has nowhere to go
    function restoreScroll(view) {
        if (view) Qt.callLater(() => list.holdAt(view.scroll - list.originY))
    }
    property string shownLink: ""
    // the site has yet to answer, so the rows it may fill keep their room until the next show
    property bool expectsRows: false
    Connections {
        target: App.show
        function onArrivingChanged() { if (App.show.arriving) infoPage.expectsRows = true }
    }
    // each show's tab and scroll, given back when Back or Forward returns to it
    property var views: ({})
    property string restoreNext: ""
    // the show whose place is noted, until the next one stands
    property string leftLink: ""
    function leaveShow() {
        if (shownLink === "" || leftLink === shownLink) return
        leftLink = shownLink
        // counted from the rows, as the head above them may still grow once the place is given back
        views[shownLink] = { tab: tab, scroll: list.contentY }
    }
    Connections {
        target: App.show.episodes
        // its rows go before showChanged says so, and the scroll with them
        function onModelAboutToBeReset() { if (App.show.link !== infoPage.shownLink) infoPage.leaveShow() }
    }
    Connections {
        target: App.show
        function onShowChanged() {
            Qt.callLater(infoPage.bumpDownloads)
            libraryComboBox.rebuildModel()
            if (App.show.link !== infoPage.shownLink || App.show.rowOfLink(infoPage.commentEpisode) < 0) infoPage.threadPicked = false
            if (!infoPage.threadPicked) infoPage.commentEpisode = infoPage.defaultCommentEpisode()
            // later, once the tab below is set for this show
            Qt.callLater(infoPage.openComments)
            if (App.show.link === infoPage.shownLink) {
                if (infoPage.restoreNext === App.show.link && !App.show.arriving) {
                    infoPage.restoreNext = ""
                    infoPage.restoreScroll(infoPage.views[App.show.link])
                }
                return
            }
            infoPage.leaveShow()
            infoPage.leftLink = ""
            const view = infoPage.restoreNext === App.show.link ? infoPage.views[App.show.link] : undefined
            // its place is found once all of it has come
            if (!App.show.arriving) infoPage.restoreNext = ""
            infoPage.shownLink = App.show.link
            infoPage.expectsRows = App.show.arriving
            infoPage.tabScroll = {}
            infoPage.filters = null
            epFilterField.text = ""
            aboutTab.kept?.fold()
            infoPage.tab = view ? view.tab : "episodes"
            if (infoPage.shownTab === "download") infoPage.showEveryRow()
            episodePlace.drop()
            episodeKeys.row = -1
            list.contentY = list.originY
            if (view && !App.show.arriving) infoPage.restoreScroll(view)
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

    PageTop {
        id: banner
        z: 0
        scene: "details"
        title: infoPage.currentShow.title
        picture: infoPage.currentShow.wideCover
        scenes: infoPage.currentShow.scenes
        show: infoPage.currentShow.link
        sub: infoPage.shownTab
        lower: head.y + head.toolsTop
        free: head.toolsTop - main.y - showButtons.y - showButtons.height
        view: list
        tall: Ui.sp(Theme.look.details.tall)
    }

    Skinned {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: list.contentHeight + Ui.sp(Theme.look.details.end) < infoPage.height
        part: "PageEnd"
        control: infoPage
    }

    PageRoom {
        id: pane
        starts: Math.max(banner.kept, Ui.barHeight)
        view: list
    }

    PageKeys { id: keys; flick: list; covered: pane.starts }

    GridView {
        id: list
        parent: pane.still
        readonly property bool boxes: form === "box" || form === "issue"
        readonly property bool picking: infoPage.shownTab === "download"
        readonly property string form: App.show.episodes.issues ? (picking || App.show.episodes.form === "issue" ? "issue" : App.show.episodes.form)
                                       : picking ? "box" : App.show.episodes.form
        readonly property real pad: picking ? Ui.sp(Theme.look.details.pickPad) : 0
        readonly property real nameHeight: Ui.sp(Theme.look.details.shotName + 17 * (Theme.look.details.lines - 1))
        readonly property real room: infoPage.inner - 2 * pad
        readonly property var box: form === "issue" ? { wide: Theme.look.details.issueWide, high: Theme.look.details.issueHigh, gap: Theme.look.details.boxGap } : picking ? { wide: Theme.look.details.pickWide, high: Theme.look.details.pickHigh, gap: Theme.look.details.pickGap } : { wide: Theme.look.details.boxWide, high: Theme.look.details.boxHigh, gap: Theme.look.details.boxGap }
        readonly property real gapX: Ui.sp(boxes ? box.gap : form === "line" ? 26 : 16)
        readonly property real gapY: Ui.sp(boxes ? box.gap : form === "line" ? 0 : Theme.look.details.shotGap)
        readonly property int columns: boxes ? Math.max(1, Math.floor((room + gapX) / Ui.sp(box.wide)))
                                     : Math.max(1, Math.floor((infoPage.inner + gapX) / (form === "line" ? Ui.sp(430) : 262)))
        x: Ui.pageMargin + pad
        width: room + gapX
        height: infoPage.height
        cellWidth: form === "issue" ? Math.floor((room + gapX) / columns) : boxes ? Ui.sp(box.wide) : Math.max(1, Math.floor((infoPage.inner + gapX) / columns))
        cellHeight: boxes ? Ui.sp(box.high) : form === "line" ? Ui.sp(44) : Math.round((cellWidth - gapX) * 9 / 16) + nameHeight + gapY
        cacheBuffer: Ui.sp(600)
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        currentIndex: -1
        model: infoPage.shownTab === "episodes" || picking ? App.show.episodes : null
        header: Item { width: 1; height: head.height }
        bottomMargin: Ui.miniRoom
        // footer keeps the height a tab needs to stay in its place
        footer: Item { width: 1; height: Math.max(tail.height, list.least - head.height - Math.ceil(list.count / list.columns) * list.cellHeight) }
        property real least: 0
        function holdAt(from) {
            least = from > 1 ? from + height : 0
            forceLayout()
            contentY = originY + Math.max(0, from)
        }
        // what is scrolled away from is given up; later, since the footer's height moves the view
        function letGo() { if (least > 0) least = contentY - originY > 1 ? Math.min(least, contentY - originY + height) : 0 }

        // holds the top while the head resizes; contentYChanged is too late, originY may move first
        property real topWas: 0
        onOriginYChanged: {
            if (contentY <= topWas + 1) contentY = originY
            topWas = originY
        }
        // later, as a page landing changes the height its footer binding is still writing
        function pageComments() {
            const view = commentsView.kept
            if (atYEnd && infoPage.shownTab === "comments" && view && !view.building) showComments.loadMore()
        }
        onAtYEndChanged: Qt.callLater(pageComments)
        onContentYChanged: {
            Qt.callLater(pageComments)
            Qt.callLater(letGo)
        }
        // a short page leaves the end in view, so atYEnd never changes
        onContentHeightChanged: Qt.callLater(pageComments)

        ScrollKeeper { id: episodePlace; target: App.show.episodes; view: list }

        signal toggleWatched(int row)
        signal menuRequested(int row)
        function show(row, centred) {
            const y = Math.floor(row / columns) * cellHeight
            if (centred) keys.scrollTo(y - (height - cellHeight) / 2)
            else if (y - Ui.sp(12) < contentY + keys.covered) keys.scrollTo(y - Ui.sp(12) - keys.covered)
            else if (y + cellHeight + Ui.sp(12) > contentY + height) keys.scrollTo(y + cellHeight + Ui.sp(12) - height)
        }
        function goOn() {
            const row = App.show.episodes.reveal(App.show.continueIndex)
            if (row < 0) return
            forceLayout()
            show(row, true)
        }

        ScrollBar.vertical: AppScrollBar {
            parent: infoPage
            x: infoPage.width - width - Ui.sp(6)
            y: Ui.barHeight
            height: infoPage.height - y
        }

        delegate: Item {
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
            required property bool placed
            required property bool titled
            required property string head
            required property string part
            readonly property int source: App.show.episodes.sourceIndex(index)
            readonly property bool early: availableAt > Ui.now / 1000
            readonly property int downloadState: infoPage.downloadRevision >= 0 ? App.episodeDownloadState(source) : 0
            readonly property string number: ep.head !== "" ? ep.head : episodeNumber >= 0 ? infoPage.numberText(episodeNumber) : ""
            readonly property bool watched: placed || progress >= App.settings.watchedPercent / 100
            readonly property bool started: progress > 0 && !watched
            readonly property string name: title.trim() !== "" ? title.trim()
                                           : number !== "" ? qsTr("Episode %1").arg(number) : preview ? qsTr("Trailer") : qsTr("Extra")
            readonly property var day: new Date(airedAt * 1000)
            readonly property string aired: airedAt <= 0 ? "" : titled ? Ui.dateText(day, "dayShort") + " " + Ui.dateText(day, "dayYear") : Ui.airDay(airedAt)

            width: list.cellWidth
            height: list.cellHeight
            Accessible.role: Accessible.ListItem
            Accessible.name: [number + ep.part, name, preview ? qsTr("Trailer") : extra ? qsTr("Extra") : "", aired,
                              watched ? qsTr("Watched") : started ? qsTr("%1% watched").arg(Ui.percentPlayed(progress)) : "",
                              downloadState === 2 ? qsTr("Downloaded") : ""].filter(part => part).join(", ")

            Connections {
                target: list
                function onToggleWatched(row) { if (row === ep.index && !ep.preview) infoPage.markMany(ep.source, ep.source, !ep.watched, 0) }
                function onMenuRequested(row) { if (row === ep.index) ep.showMenu(ep) }
            }
            function showMenu(at) { episodeMenu.made().show(source, watched, preview, downloadState, seasonNumber, at) }

            EpisodeTile {
                width: parent.width - list.gapX
                height: parent.height - list.gapY
                form: list.form
                title: ep.name
                // seasons side by side say which one a number is of
                tag: list.form !== "issue" && ep.head !== "" ? ep.head + ep.part
                     : ep.number !== "" && (App.show.episodes.season === 0 || App.show.episodes.filterText !== "") && App.show.episodes.seasons.length > 0 && ep.seasonNumber > 0
                     ? qsTr("S%1").arg(ep.seasonNumber) + " · " + ep.number
                     : list.form !== "issue" && ep.number === "" && ep.extra && !ep.preview ? qsTr("Extra") : ep.number
                part: ep.part
                weekday: ep.airedAt > 0 ? Ui.dateText(ep.day, "dayShort") : ""
                day: ep.airedAt > 0 ? Ui.dateText(ep.day, "dayYear") : ""
                fresh: !ep.watched && !ep.started && !ep.early && ep.airedAt > 0 && Ui.now / 1000 - ep.airedAt < 7 * 86400
                aside: ep.extra || ep.preview
                meta: [ep.extra && ep.name !== qsTr("Extra") && ep.number !== "" ? qsTr("Extra") : "", ep.early ? "" : ep.aired].filter(part => part).join(" · ")
                must: ep.early ? qsTr("Opens %1").arg(Ui.dateText(new Date(ep.availableAt * 1000), "weekdayTime"))
                      : ep.started ? Ui.percentPlayed(ep.progress) + "%" : ""
                still: ep.thumbnail
                seen: ep.watched
                now: !list.picking && ep.source === App.show.continueIndex
                early: ep.early
                preview: ep.preview
                progress: ep.started ? ep.progress : -1
                onDisk: ep.downloadState
                load: ep.downloadState === 1 ? infoPage.underWay[ep.source] ?? null : null
                picking: list.picking
                picked: list.picking && picks.rows.includes(ep.source)
                keyed: episodeKeys.activeFocus && episodeKeys.row === ep.index
                downloadTip: ep.downloadState === 2 ? qsTr("Play from disk")
                             : ep.downloadState === 1 ? [qsTr("Queued"), qsTr("Downloading"), qsTr("Paused"), qsTr("Download failed")][infoPage.underWay[ep.source]?.state ?? 0]
                             // the quality picked in the Download tab, which these buttons use too
                             : downloadQuality.picked ? qsTr("Download in %1").arg(Ui.qualityName(downloadQuality.maxHeight)) : qsTr("Download")
                onPlayed: queued => list.picking ? picks.toggle(ep.source) : App.playFromEpisodeList(ep.source, queued)
                onMenuAsked: ep.showMenu(null)
                onSeenToggled: infoPage.markMany(ep.source, ep.source, !ep.watched, 0)
                onDownloadAsked: infoPage.downloadRow(ep.source, ep.downloadState)
            }
        }
    }

    Item {
        id: head
        parent: list.contentItem
        x: -list.pad
        y: list.originY
        width: infoPage.inner
        readonly property bool roomy: width >= Ui.sp(930)
        readonly property real below: Math.max(poster.y + poster.height, main.y + main.height, roomy ? board.y + board.height : 0)
        readonly property real toolsTop: tabs.y + tabs.height + Ui.sp(cut.under)
        height: toolsTop + (episodeTools.there ? episodeTools.height + Ui.sp(14) : list.picking ? downloadTools.height + Ui.sp(list.pad > 0 ? 32 : 14) : 0)
        readonly property Measures.OfDetails cut: Theme.look.details

        ShowItem {
            id: poster
            y: Ui.sp(head.cut.coverTop)
            rotation: head.cut.coverTurn
            // a landscape cover is known from earlier sightings before its site says so
            readonly property real shape: infoPage.currentShow.coverAspect > 0 ? infoPage.currentShow.coverAspect
                                          : Ui.coverShapes[String(infoPage.currentShow.coverUrl)] < 1 ? 9 / 16 : head.cut.coverShape || Ui.coverAspect
            width: Ui.sp(shape < 1 ? 300 : head.cut.coverWide)
            height: Math.round(width * aspectRatio)
            aspectRatio: shape
            named: false
            showPlayAction: false
            showAddAction: false
            image.decodeWidth: 480
            showTitle: infoPage.currentShow.title
            showCover: larger.status === Image.Ready ? larger.source : infoPage.currentShow.coverUrl
            keyed: activeFocus
            // focusable while focused, as Qt warns of a focused item that may not have focus
            activeFocusOnTab: !bare || activeFocus
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("View cover")
            Accessible.onPressAction: coverPopup.made().open()
            Keys.onPressed: event => {
                if (event.isAutoRepeat) return
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    event.accepted = true
                    coverPopup.made().open()
                }
            }
            onImageClicked: mouse => {
                if (mouse.button === Qt.RightButton) titleMenu.made().popup()
                else if (!bare) coverPopup.made().open()
            }
            // until it has come, the one from the list stands
            Picture {
                id: larger
                visible: false
                source: infoPage.currentShow.detailCover
                sourceSize.width: poster.image.decodeWidth
                fillMode: Image.PreserveAspectFit
                asynchronous: true
            }
        }

        Column {
            id: main
            x: poster.width + Ui.sp(head.cut.gap)
            y: Ui.sp(head.cut.words)
            // a name that needs it takes the room that a theme keeps clear beside the facts
            readonly property bool wide: fullTitle.advanceWidth > board.x - Ui.sp(head.cut.clear) - x
            width: (head.roomy ? board.x - Ui.sp(wide ? 26 : head.cut.clear) : head.width) - x

            Text {
                id: titleText
                readonly property bool long: fullTitle.advanceWidth > parent.width
                // a theme may write it as it does a page's name, no wider than this
                readonly property real most: parent.width
                width: plates.active ? plates.width : Math.min(implicitWidth, parent.width)
                height: plates.active ? plates.height : undefined
                topPadding: long ? Ui.sp(12) : 0
                text: infoPage.currentShow.title
                font.pixelSize: Ui.tp(long ? 27 : head.cut.title)
                TextMetrics { id: fullTitle; font { family: titleText.font.family; pixelSize: Ui.tp(head.cut.title) } text: titleText.text }
                color: plates.active ? "transparent" : Theme.textPrimary
                Loader { id: plates; active: head.cut.plates; sourceComponent: Skinned { part: "Title"; control: titleText } }
                wrapMode: Text.Wrap
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: text
                Accessible.onPressAction: titleMenu.made().popup(titleText, 0, titleText.height)
                Keys.onPressed: event => {
                    if (event.isAutoRepeat) return
                    if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space && !Ui.isMenuKey(event))
                        return
                    titleMenu.made().popup(titleText, 0, titleText.height)
                    event.accepted = true
                }
                FocusRing { shown: titleText.activeFocus }

                MouseArea {
                    y: plates.active ? 0 : parent.topPadding
                    width: plates.active ? parent.width : parent.contentWidth
                    height: parent.height - y
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => mouse.button === Qt.MiddleButton ? Ui.searchWeb(infoPage.currentShow.title) : titleMenu.made().popup()
                }
            }
            Item { width: 1; height: Math.max(Ui.sp(8), Ui.sp(head.cut.low) - main.y - y) }
            // one line of facts and one row of chips, for the room of those yet to come
            Text { id: oneLine; visible: false; text: " "; font.pixelSize: Ui.tp(Theme.bodySize) }
            Chip { id: oneChip; visible: false; use: "tag"; label: " " }
            Item {
                width: parent.width
                height: Math.max(headlineRow.implicitHeight, oneLine.implicitHeight)
                Flow {
                    id: headlineRow
                    width: parent.width
                    spacing: Ui.sp(5)
                    opacity: App.show.arriving && infoPage.headline.length === 0 ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                    Row {
                        visible: infoPage.currentShow.rating !== ""
                        spacing: Ui.sp(5)
                        AppIcon { anchors.verticalCenter: parent.verticalCenter; name: "star"; size: Ui.sp(15); color: Theme.pal.gold }
                        Text {
                            text: infoPage.currentShow.rating
                            color: Theme.textPrimary
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                        Text {
                            visible: text !== ""
                            text: infoPage.ratingCount
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                        Text {
                            visible: infoPage.headline.length > 0
                            text: "·"
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                    }
                    Repeater {
                        model: infoPage.headline
                        delegate: Text {
                            required property string modelData
                            required property int index
                            width: Math.min(implicitWidth, headlineRow.width)
                            text: modelData + (index < infoPage.headline.length - 1 ? " ·" : "")
                            wrapMode: Text.Wrap
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                    }
                }
            }
            Item { width: 1; height: Ui.sp(16) }
            Flow {
                id: showButtons
                width: parent.width
                spacing: Ui.sp(head.cut.apart)
                Item {
                    id: playPlace
                    // room for the longest of what it says, so the buttons beside it stay put
                    readonly property real reserved: {
                        void playWords.font
                        const longest = Math.max(...[qsTr("Play %1 again"), qsTr("Rewatch %1"), qsTr("Resume %1")]
                                                    .map(words => playWords.advanceWidth(words.arg(App.show.longestTag || "E00"))))
                        return Math.ceil(longest) + continueButton.leftPadding + continueButton.rightPadding + Ui.sp(26)
                    }
                    FontMetrics { id: playWords; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.buttonSize) } }
                    // what the others leave in one row, unless that is too little to read
                    readonly property real spare: {
                        let left = showButtons.width
                        for (const other of showButtons.children) if (other !== playPlace && other.visible) left -= other.width + showButtons.spacing
                        return left < Ui.sp(170) ? showButtons.width : left
                    }
                    width: Math.min(Math.max(continueButton.implicitWidth, reserved), spare)
                    height: continueButton.implicitHeight
                    AppButton {
                        id: continueButton
                        width: parent.width
                        property bool mayElide: true
                        enabled: App.show.continueText !== ""
                        opacity: enabled ? 1 : 0.42
                        iconName: "play"
                        text: App.show.continueText || qsTr("Play")
                        Accessible.description: App.show.continueTitle
                        onClicked: App.continueWatching()
                        Tip { visible: continueButton.hovered && App.show.continueTitle !== ""; text: App.show.continueTitle }
                    }
                    HoverHandler { id: noPlay; enabled: !continueButton.enabled }
                    Tip {
                        visible: noPlay.enabled && noPlay.hovered
                        text: App.show.arriving ? qsTr("Loading") : App.show.failure !== "" ? qsTr("Could not load") : qsTr("No episodes yet")
                    }
                }
                AppComboBox {
                    id: libraryComboBox
                    framed: true
                    use: libraryType < 0 ? "" : "shelf"
                    textRole: "text"
                    iconName: libraryType < 0 ? "plus" : Ui.libraryTypeIcons[libraryType]
                    placeholderText: qsTr("Library")
                    placeholderActs: true
                    alsoFits: [qsTr("Remove")].concat(Ui.libraryTypeOrder.map(type => Ui.libraryTypeNames[type]))
                    currentIndex: -1
                    property int libraryType: -1
                    model: ListModel { id: libraryTypeModel }

                    function rebuildModel() {
                        libraryTypeModel.clear()
                        libraryType = App.library.libraryTypeOf(infoPage.currentShow.link)
                        if (libraryType >= 0) libraryTypeModel.append({ text: qsTr("Remove"), type: -1 })
                        for (const type of Ui.libraryTypeOrder) libraryTypeModel.append({ text: Ui.libraryTypeNames[type], type })
                        currentIndex = libraryType < 0 ? -1 : Ui.libraryTypeOrder.indexOf(libraryType) + 1
                    }
                    Component.onCompleted: rebuildModel()
                    onActivated: index => {
                        const type = libraryTypeModel.get(index).type
                        if (type < 0) Ui.removeFromLibrary([infoPage.currentShow.link])
                        else if (type !== App.library.libraryTypeOf(infoPage.currentShow.link)) Ui.addToLibrary(-1, type)
                        rebuildModel()
                    }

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
                        Tip { visible: addWatching.containsMouse; text: qsTr("Add to %1").arg(Ui.libraryTypeNames[0]) }
                    }
                }
                SiteButton {}
                IconButton {
                    size: "large"
                    iconName: "pencil"
                    filled: note.there
                    tip: note.there ? qsTr("Edit note") : qsTr("Write a note")
                    onClicked: note.write()
                }
                IconButton {
                    size: "large"
                    iconName: "refresh-cw"
                    busy: App.show.isRefreshing || App.show.arriving
                    tip: Ui.tipWithKey(qsTr("Check for new episodes"), "reload")
                    onClicked: App.reloadShow()
                }
                Item {
                    width: migrateButton.width
                    height: migrateButton.height
                    IconButton {
                        id: migrateButton
                        size: "large"
                        enabled: libraryComboBox.libraryType >= 0
                        opacity: enabled ? 1 : 0.42
                        iconName: "arrow-right-left"
                        tip: qsTr("Migrate to another provider…")
                        onClicked: infoPage.openMigrate()
                        HoverHandler { onHoveredChanged: if (hovered) infoPage.buildAhead(infoMigrateDialog) }
                    }
                    HoverHandler { id: noMigrate; enabled: !migrateButton.enabled }
                    Tip { visible: noMigrate.enabled && noMigrate.hovered; text: qsTr("Add the show to a list to migrate it") }
                }
            }
            Item { width: 1; height: Ui.sp(16) }
            Row {
                id: standing
                width: parent.width
                height: Math.max(oneLine.implicitHeight, Ui.sp(22))
                spacing: Ui.sp(10)
                readonly property bool counted: App.show.episodeCount > 0
                opacity: counted || upcoming.visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                Text {
                    id: tally
                    visible: standing.counted
                    readonly property var count: [App.show.link, App.show.episodeCount, App.show.watchedCount]
                    property var last: []
                    // what it says until the stamp is down on the episode, after which a theme may turn it over
                    property string former: ""
                    property real above: 0
                    function words([show, all, seen]) { return seen >= all ? (all === 1 ? qsTr("Watched") : qsTr("All %1 watched").arg(all)) : qsTr("%1 of %2 watched").arg(seen).arg(all) }
                    onCountChanged: {
                        if (last.join() === count.join()) return
                        turning.stop()
                        above = 0
                        const turns = Theme.look.tally && !Theme.reduceMotion && last[0] === count[0] && last[1] === count[1] && last[2] > 0
                        former = turns ? words(last) : ""
                        last = count
                        if (turns) turning.start()
                    }
                    SequentialAnimation {
                        id: turning
                        PauseAnimation { duration: Theme.dur(Theme.look.stamp) }
                        PropertyAction { target: tally; property: "former"; value: "" }
                        NumberAnimation { target: tally; property: "above"; from: 1; to: 0; duration: Theme.dur(170); easing.type: Easing.OutQuad }
                    }
                    anchors { verticalCenter: parent.verticalCenter; verticalCenterOffset: -Ui.sp(9) * above }
                    opacity: 1 - above
                    text: former || words(count)
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
                Text {
                    id: extras
                    anchors.verticalCenter: parent.verticalCenter
                    visible: App.show.extraCount > 0
                    text: App.show.extraCount === 1 ? qsTr("1 extra") : qsTr("%1 extras").arg(App.show.extraCount)
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
                ProgressLine {
                    visible: standing.counted
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, Math.min(Ui.sp(210), standing.width - tally.width - (extras.visible ? extras.width + standing.spacing : 0)
                                                          - (upcoming.visible ? upcoming.width + standing.spacing : 0) - standing.spacing))
                    marked: true
                    progress: App.show.watchedCount / Math.max(1, App.show.episodeCount)
                }
                Row {
                    id: upcoming
                    readonly property real due: App.show.nextEpisodeAt ? App.show.nextEpisodeAt.getTime() : NaN
                    visible: comingWords.text !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: Ui.sp(6)
                    spacing: Ui.sp(8)
                    AppIcon { id: clock; anchors.verticalCenter: parent.verticalCenter; name: "clock"; size: Ui.sp(15); color: Theme.textMuted }
                    Text {
                        id: comingWords
                        width: Math.min(implicitWidth, standing.width - (tally.visible ? tally.width : 0) - (extras.visible ? extras.width + standing.spacing : 0)
                                                       - clock.width - Ui.sp(40))
                        elide: Text.ElideRight
                        HoverHandler { id: overComing }
                        Tip { visible: overComing.hovered && comingWords.truncated; text: comingWords.text }
                        text: {
                            const minutes = Math.floor((upcoming.due - Ui.now) / 60000)
                            const d = Math.floor(minutes / 1440)
                            const h = Math.floor(minutes % 1440 / 60)
                            const m = minutes % 60
                            const left = !(upcoming.due > Ui.now) ? "" : d > 0 ? qsTr("%1d %2h").arg(d).arg(h)
                                       : h > 0 ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1m").arg(m)
                            if (infoPage.caughtUp) return [infoPage.comingText, left && qsTr("in %1").arg(left)].filter(part => part).join(" · ")
                            return left && qsTr("Next episode in %1 · %2").arg(left).arg(Ui.dateText(App.show.nextEpisodeAt, "weekdayTime"))
                        }
                        color: Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                }
            }
            Item {
                visible: infoPage.expectsRows || genres.count > 0
                width: parent.width
                height: Math.max(genreRow.implicitHeight, oneChip.implicitHeight + genreRow.topPadding)
                Flow {
                    id: genreRow
                    width: parent.width
                    topPadding: Ui.sp(16)
                    spacing: Ui.sp(head.cut.chips)
                    opacity: genres.count > 0 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                    Repeater {
                        id: genres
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
                            use: "tag"
                            interactive: true
                            checked: option !== null && Ui.browseFilters.genre === option.value
                            onClicked: {
                                Ui.pendingGenre = { provider: infoPage.siteName, genre: genreChip.modelData, toggles: true }
                                Ui.gotoPage(MainWindow.Browse)
                            }
                            Tip {
                                visible: genreChip.hovered
                                text: genreChip.checked ? qsTr("Stop browsing by this genre")
                                                        : qsTr("Browse %1 by this genre").arg(infoPage.siteName)
                            }
                        }
                    }
                }
            }
            Item { visible: keeps.height > 0; width: 1; height: Ui.sp(16) }
            Flow {
                id: keeps
                width: parent.width
                spacing: Ui.sp(18)
                ShowNote { id: note; show: infoPage.currentShow; width: Math.min(parent.width, Ui.sp(head.cut.note)) }
                Loader { active: head.cut.photos; visible: height > 0; sourceComponent: Skinned { id: photos; part: "Photos"; control: photos } }
            }
        }

        Item {
            id: board
            readonly property var shown: infoPage.trackers.map((name, at) => ({ name, at, off: infoPage.trackerEntry(name).valid ? 0 : 1 }))
                                                          .sort((a, b) => a.off - b.off || a.at - b.at).slice(0, 3).map(one => one.name)
            readonly property real side: ground.skin?.inset ?? 0
            // the Trackers tab has its own, and this one keeps its room there so that nothing moves
            readonly property bool there: infoPage.shownTab !== "trackers"
            readonly property bool crowded: main.wide
            opacity: there ? 1 : 0
            enabled: there
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            x: head.roomy ? head.width - width : 0
            y: head.roomy ? poster.y : Math.max(poster.y + poster.height, main.y + main.height) + Ui.sp(18)
            width: head.roomy ? Ui.sp(head.cut.beside) : head.width
            readonly property Measures.OfRow row: head.cut.row
            height: lines.implicitHeight + 2 * (ground.skin?.foot ?? 0)
            Skinned { id: ground; anchors.fill: parent; part: "Board"; control: board }
            Column {
                id: lines
                x: board.side
                y: ground.skin?.foot ?? 0
                width: board.width - 2 * board.side
                spacing: Ui.sp(board.row.gap)
                Grid {
                    id: grid
                    columns: head.roomy ? 1 : Math.max(1, Math.min(board.shown.length, Math.floor((lines.width + columnSpacing) / (Ui.sp(240) + columnSpacing))))
                    columnSpacing: Ui.sp(24)
                    rowSpacing: Ui.sp(board.row.gap)
                    Repeater {
                        model: board.shown
                        delegate: Item {
                            id: kept
                            required property string modelData
                            required property int index
                            readonly property real cell: Ui.sp(board.row.cell)
                            readonly property var entry: infoPage.trackerEntry(modelData)
                            readonly property var features: App.trackers.features(modelData)
                            // a season's name gives way to the count behind it
                            readonly property string season: (entry.count ?? 0) < 2 ? "" : entry.season > 0 ? qsTr("Season %1").arg(entry.season) : entry.name
                            readonly property string stands: {
                                if (!entry.valid) return qsTr("Not linked")
                                const at = (features.statuses ?? []).indexOf(entry.status), lacks = App.links.missing(App.show.link, modelData)
                                const status = at >= 0 ? features.labels[at] : qsTr("Not on your list yet.")
                                const seen = entry.progress > 0 ? entry.total > 0 ? qsTr("%1 of %2").arg(entry.progress).arg(entry.total) : qsTr("Episode %1").arg(entry.progress) : ""
                                return season !== "" ? " · " + (seen || status) : [status, seen, lacks > 0 ? qsTr("%1 missing").arg(lacks) : ""].filter(part => part).join(" · ")
                            }
                            width: (lines.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns
                            height: Math.max(Ui.sp(board.row.high), words.implicitHeight)
                            rotation: index % 2 ? -board.row.turn : board.row.turn
                            Loader { anchors.fill: parent; active: head.cut.row.drawn; sourceComponent: Skinned { part: "Service"; control: kept } }
                            Picture {
                                id: sign
                                x: (kept.cell - width) / 2
                                anchors.verticalCenter: parent.verticalCenter
                                width: Ui.sp(32)
                                height: width
                                source: Ui.trackerIcon(kept.modelData)
                                sourceSize: Qt.size(width * 2, height * 2)
                                fillMode: Image.PreserveAspectFit
                                mipmap: true
                            }
                            Column {
                                id: words
                                anchors { left: parent.left; leftMargin: kept.cell + Ui.sp(11); right: marks.left; rightMargin: Ui.sp(8); verticalCenter: parent.verticalCenter }
                                Text { width: parent.width; text: kept.modelData; elide: Text.ElideRight; color: Theme.textPrimary; font.pixelSize: Ui.tp(Theme.bodySize) }
                                Row {
                                    Text { id: named; width: Math.min(implicitWidth, words.width - counted.implicitWidth); visible: text !== ""; text: kept.season; elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Ui.tp(Theme.captionSize) }
                                    Text { id: counted; width: named.visible ? implicitWidth : words.width; text: kept.stands; elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Ui.tp(Theme.captionSize) }
                                }
                            }
                            Row {
                                id: marks
                                anchors { right: parent.right; rightMargin: Ui.sp(board.row.right); verticalCenter: parent.verticalCenter }
                                spacing: Ui.sp(3)
                                AppIcon { visible: score.visible; anchors.verticalCenter: parent.verticalCenter; name: "star"; size: Ui.sp(14); color: Theme.pal.gold }
                                Text {
                                    id: score
                                    visible: (kept.entry.score ?? 0) > 0
                                    text: visible ? String(Math.round(kept.entry.score * 10) / 10) : ""
                                    color: Theme.textPrimary
                                    font.pixelSize: Ui.tp(board.row.score)
                                }
                                AppButton {
                                    visible: !kept.entry.valid
                                    compact: true
                                    secondary: true
                                    iconName: "plus"
                                    text: qsTr("Add")
                                    onClicked: infoPage.openTab("trackers")
                                }
                            }
                            TapHandler { enabled: kept.entry.valid; onTapped: infoPage.openTab("trackers") }
                            HoverHandler { enabled: kept.entry.valid; cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }
                LookUps {
                    width: parent.width
                    topPadding: Ui.sp(board.row.above)
                    beside: !head.roomy
                    more: infoPage.trackers.length - board.shown.length
                }
            }
        }

        TabStrip {
            id: tabs
            y: head.below + (head.roomy ? 0 : board.height + Ui.sp(18)) + Ui.sp(head.cut.over)
            width: head.width
            parts: [
                { key: "episodes", label: qsTr("Episodes"), icon: "list-video", count: App.show.episodeCount, longest: "999", shown: App.show.episodes.count > 0 || infoPage.waits },
                { key: "about", label: qsTr("About"), icon: "info", shown: true },
                { key: "comments", label: showComments.reviews ? qsTr("Reviews") : qsTr("Comments"), icon: "message-circle",
                  count: showComments.total > 0 ? App.results.viewsText(showComments.total, showComments.language) : "", longest: "99.9K", shown: infoPage.commentsThere },
                { key: "trackers", label: qsTr("Trackers"), icon: "synced",
                  count: infoPage.trackers.filter(name => infoPage.trackerEntry(name).valid).length, longest: "9", shown: true },
                { key: "download", label: qsTr("Download"), icon: "download", shown: App.show.episodeCount > 0 }
            ].filter(part => part.shown)
            current: infoPage.shownTab
            onPicked: key => infoPage.openTab(key)
            // the other tabs are built as the pointer comes to the strip
            HoverHandler {
                onHoveredChanged: {
                    if (!hovered) return
                    infoPage.buildAhead(aboutTab)
                    infoPage.buildAhead(trackerPanel)
                    if (infoPage.commentsThere) infoPage.buildAhead(commentsView)
                }
            }
        }

        GridLayout {
            id: episodeTools
            readonly property bool there: infoPage.shownTab === "episodes" && App.show.episodes.count > 1
            visible: there
            y: head.toolsTop
            width: head.width
            columnSpacing: Ui.sp(8)
            rowSpacing: Ui.sp(8)
            // the last two take a line of their own where the others need this one, matches or not
            columns: sieve.implicitWidth - (matches.visible ? matches.implicitWidth + sieve.spacing : 0) + orders.implicitWidth + columnSpacing > width ? 1 : 2
            RowLayout {
                id: sieve
                spacing: Ui.sp(8)
                SeasonBox {}
                AppComboBox {
                    visible: App.show.episodes.parts.length > 0
                    model: App.show.episodes.parts.concat(qsTr("All"))
                    // the box falls back to its first entry with each new list, and this is asked again after that
                    currentIndex: model && App.show.episodes.part >= 0 ? App.show.episodes.part : count - 1
                    Accessible.name: qsTr("Range")
                    onActivated: index => infoPage.keepPlace(() => App.show.episodes.part = index < App.show.episodes.parts.length ? index : -1)
                }
                Segmented {
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    Layout.preferredHeight: Ui.controlHeight
                    parts: [
                        { key: "all", label: qsTr("All"), count: App.show.episodes.all },
                        { key: "unwatched", label: qsTr("Unwatched"), count: App.show.episodes.unwatched }
                    ]
                    longestCount: String(App.show.episodes.all)
                    current: App.show.episodes.only
                    onPicked: key => infoPage.keepPlace(() => App.show.episodes.only = key)
                }
                ExtrasChip {}
                AppTextField {
                    id: epFilterField
                    Layout.fillWidth: true
                    Layout.preferredWidth: Ui.sp(110)
                    Layout.minimumWidth: Ui.sp(110)
                    Layout.maximumWidth: Ui.sp(230)
                    iconName: "search"
                    placeholderText: qsTr("Filter episodes")
                    showClearButton: true
                    onTextChanged: infoPage.keepPlace(() => App.show.episodes.filterText = text)
                    Keys.onDownPressed: episodeKeys.forceActiveFocus(Qt.TabFocusReason)
                    onAccepted: episodeKeys.forceActiveFocus(Qt.TabFocusReason)
                }
                Text {
                    id: matches
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    visible: epFilterField.text !== "" && App.show.episodes.shown > 0
                    text: (App.show.episodes.shown === 1 ? qsTr("%1 match") : qsTr("%1 matches")).arg(App.show.episodes.shown)
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.captionSize)
                    elide: Text.ElideRight
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                id: orders
                Layout.alignment: Qt.AlignRight
                spacing: Ui.sp(8)
                AppButton {
                    readonly property string tag: App.show.episodes.titled ? App.show.episodes.tagOf(App.show.continueIndex)
                                                  : Ui.tagOf({ episode: App.show.episodes.episodeNumber(App.show.continueIndex) })
                    visible: App.show.continueIndex >= 0 && tag !== ""
                    flat: true
                    implicitHeight: Ui.controlHeight
                    iconName: "locate-fixed"
                    text: qsTr("Go to %1").arg(tag)
                    onClicked: list.goOn()
                }
                AppButton {
                    flat: true
                    implicitHeight: Ui.controlHeight
                    iconName: App.show.episodes.reversed ? "arrow-down" : "arrow-up"
                    text: App.show.episodes.reversed ? qsTr("Newest first") : qsTr("Oldest first")
                    onClicked: App.show.episodes.reversed = !App.show.episodes.reversed
                    Tip { visible: parent.hovered; text: App.show.episodes.reversed ? qsTr("Show the oldest first") : qsTr("Show the newest first") }
                }
            }
        }

        Item {
            id: downloadTools
            visible: list.picking
            x: list.pad
            y: head.toolsTop + (list.pad > 0 ? Ui.sp(18) : 0)
            width: list.room
            height: choices.height + Ui.sp(10) + ask.height

            Flow {
                id: choices
                width: parent.width
                spacing: Ui.sp(8)
                SeasonBox {}
                ExtrasChip {}
                Segmented {
                    width: Math.min(implicitWidth, parent.width)
                    height: Ui.controlHeight
                    parts: picks.ways
                    current: picks.shownWay
                    onPicked: key => picks.take(key)
                }
                AppTextField {
                    id: rangeField
                    width: Ui.sp(210)
                    placeholderText: qsTr("Range, such as %1").arg(picks.seasoned ? "S1E8–S2E3" : "8–12")
                    onTextEdited: picks.read(text)
                    // named by target and property: the short form goes on writing while when is false
                    Binding { target: rangeField; property: "text"; value: picks.written; when: !rangeField.activeFocus; restoreMode: Binding.RestoreNone }
                }
                AppComboBox {
                    id: downloadQuality
                    // starts at Maximum quality and sets only the downloads started on this page
                    readonly property int maxHeight: Ui.qualityHeights[currentIndex] ?? -1
                    readonly property bool picked: maxHeight !== App.settings.maxHeight
                    model: Ui.qualityHeights.map(Ui.qualityName)
                    currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                    Accessible.name: qsTr("Quality")
                    // a pick holds for its show; another show starts at the Settings quality again
                    property string pickedFor: ""
                    property int pickedHeight: -1
                    function follow() {
                        currentIndex = Qt.binding(() => Math.max(0, Ui.qualityHeights.indexOf(pickedFor !== "" ? pickedHeight : App.settings.maxHeight)))
                    }
                    onActivated: index => {
                        pickedFor = App.show.link
                        pickedHeight = Ui.qualityHeights[index]
                    }
                    Connections {
                        target: App.show
                        function onShowChanged() {
                            if (downloadQuality.pickedFor === App.show.link) return
                            downloadQuality.pickedFor = ""
                            downloadQuality.follow()
                        }
                    }
                }
            }
            // on a row of its own, so what it says never rewraps the choices
            Row {
                id: ask
                y: choices.height + Ui.sp(10)
                spacing: Ui.sp(16)
                AppButton {
                    readonly property bool done: picks.fresh <= 0 && picks.rows.length > 0
                    readonly property real reserved: {
                        void askWords.font
                        const longest = Math.max(askWords.advanceWidth(qsTr("Show in Downloads")), askWords.advanceWidth(qsTr("All downloaded")),
                                                 askWords.advanceWidth(qsTr("Download %1").arg(999)))
                        return Math.ceil(longest) + leftPadding + rightPadding + Ui.sp(26)
                    }
                    FontMetrics { id: askWords; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.buttonSize) } }
                    width: Math.max(implicitWidth, reserved)
                    enabled: picks.fresh > 0 || done
                    secondary: done
                    iconName: done ? "download-done" : "download"
                    text: picks.fresh > 0 ? qsTr("Download %1").arg(picks.fresh)
                          : !done ? qsTr("Download")
                          : (picks.counts.queued ?? 0) > 0 ? qsTr("Show in Downloads") : qsTr("All downloaded")
                    onClicked: {
                        if (done) Ui.gotoPage(MainWindow.Downloads)
                        else App.downloadEpisodes(picks.rows, downloadQuality.maxHeight)
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: picks.summary
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }
        }

        Item {
            id: episodeKeys
            // not the view's currentIndex, whose tile would take the focus from here and from the tools above
            property int row: -1
            y: head.height
            width: head.width
            activeFocusOnTab: list.count > 0
            Accessible.role: Accessible.List
            Accessible.name: list.itemAtIndex(row)?.Accessible.name ?? qsTr("Episodes")
            onActiveFocusChanged: if (activeFocus) {
                if (row < 0 || row >= list.count) row = Math.max(0, App.show.episodes.visibleIndex(App.show.continueIndex))
                Qt.callLater(() => list.show(row, false))
            }
            function move(to) {
                row = Math.max(0, Math.min(list.count - 1, to))
                list.show(row, false)
            }
            Keys.onPressed: event => {
                const at = Math.min(row, list.count - 1)
                if (at < 0) return
                if (App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers)) === "toggleWatched") {
                    list.toggleWatched(at)
                    event.accepted = true
                    return
                }
                if (Ui.isMenuKey(event)) {
                    list.menuRequested(at)
                    event.accepted = true
                    return
                }
                const page = list.columns * Math.max(1, Math.floor((list.height - keys.covered) / list.cellHeight) - 1)
                switch (event.key) {
                case Qt.Key_Left: move(at - 1); break
                case Qt.Key_Right: move(at + 1); break
                case Qt.Key_Up: if (at >= list.columns) move(at - list.columns); break
                case Qt.Key_Down:
                    if (Math.floor(at / list.columns) < Math.floor((list.count - 1) / list.columns)) move(at + list.columns)
                    break
                case Qt.Key_PageUp: move(at - page); break
                case Qt.Key_PageDown: move(at + page); break
                case Qt.Key_Home: move(0); break
                case Qt.Key_End: move(list.count - 1); break
                case Qt.Key_Enter:
                case Qt.Key_Return:
                case Qt.Key_Space:
                    if (event.isAutoRepeat) break
                    if (list.picking) picks.toggle(App.show.episodes.sourceIndex(at))
                    else App.playFromEpisodeList(App.show.episodes.sourceIndex(at), false)
                    break
                default:
                    return
                }
                event.accepted = true
            }
        }
    }

    component LookUps: Item {
        id: lookUps
        // the trackers that have no line above it
        property int more: 0
        property real topPadding: 0
        // wide enough to put the signs on the heading's line
        property bool beside: false
        implicitHeight: signs.y + signs.height
        Text {
            id: heading
            y: lookUps.topPadding + (lookUps.beside ? (signs.height - height) / 2 : 0)
            text: qsTr("Look up")
            color: Theme.textMuted
            font.pixelSize: Ui.tp(Theme.captionSize)
        }
        LinkText {
            anchors { right: parent.right; baseline: heading.baseline }
            visible: lookUps.more > 0
            text: qsTr("%1 more").arg(lookUps.more)
            color: hovered ? Theme.textPrimary : Theme.textAccent
            font.pixelSize: Ui.tp(Theme.captionSize)
            onClicked: infoPage.openTab("trackers")
        }
        Row {
            id: signs
            x: lookUps.beside ? heading.width + Ui.sp(14) : 0
            y: lookUps.topPadding + (lookUps.beside ? 0 : heading.height + Ui.sp(8))
            spacing: Ui.sp(8)
            Repeater {
                model: [
                    { name: "AniList", key: "anilist", page: "https://anilist.co/anime/", search: "https://anilist.co/search/anime?search=" },
                    { name: "MyAnimeList", key: "mal", page: "https://myanimelist.net/anime/", search: "https://myanimelist.net/search/all?q=" },
                    { name: "IMDb", key: "imdb", search: "https://www.imdb.com/find?q=" },
                    { name: "Douban", key: "douban", search: "https://movie.douban.com/subject_search?search_text=" },
                    { name: "TMDB", key: "tmdb", search: "https://www.themoviedb.org/search?query=" },
                    { name: "Bangumi", key: "bangumi", page: "https://bgm.tv/subject/", search: "https://bgm.tv/subject_search/", after: "?cat=2" }
                ]
                delegate: Picture {
                    id: lookSign
                    required property var modelData
                    readonly property string page: {
                        const entry = modelData.page ? infoPage.trackerEntry(modelData.name) : null
                        if (entry?.valid) return modelData.page + entry.remoteId
                        // AniList knows it by MyAnimeList's number too
                        const mal = modelData.key === "mal" ? infoPage.trackerEntry("AniList").malId ?? "" : ""
                        return mal !== "" ? modelData.page + mal : ""
                    }
                    readonly property string says: (page !== "" ? qsTr("Open on %1") : qsTr("Search %1")).arg(modelData.name)
                    function open() {
                        Qt.openUrlExternally(page !== "" ? page : modelData.search + encodeURIComponent(App.trackers.plain(App.trackers.searchTitle(infoPage.currentShow.title))) + (modelData.after ?? ""))
                    }
                    width: Ui.sp(31)
                    height: width
                    source: "qrc:/App/resources/images/links/" + modelData.key + ".png"
                    sourceSize: Qt.size(width * 2, width * 2)
                    mipmap: true
                    scale: signHover.hovered ? 1.1 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.dur(110) } }
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Link
                    Accessible.name: says
                    Accessible.onPressAction: open()
                    Keys.onPressed: event => {
                        if (event.isAutoRepeat) return
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            event.accepted = true
                            open()
                        }
                    }
                    HoverHandler { id: signHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: lookSign.open() }
                    FocusRing { shown: lookSign.activeFocus; radius: 4 }
                    AppToolTip {
                        visible: signHover.hovered || lookSign.activeFocus
                        delay: 150
                        x: (parent.width - width) / 2
                        y: parent.height + Ui.sp(6)
                        text: lookSign.says
                    }
                }
            }
        }
    }

    component SiteButton: Item {
        id: jump
        readonly property string home: infoPage.siteName !== "" ? App.providers.home(infoPage.siteName) : ""
        readonly property string target: infoPage.pageUrl || home
        readonly property string says: target === "" ? qsTr("This show has no site")
                                       : (infoPage.pageUrl !== "" ? qsTr("Click to open the show on %1, right-click for more")
                                                                  : qsTr("Click to open %1's home page, right-click for more")).arg(infoPage.siteName)
        function open() { if (target !== "") Qt.openUrlExternally(target) }
        readonly property real large: Ui.sp(44)
        implicitWidth: large
        implicitHeight: Ui.controlHeight
        opacity: target !== "" ? 1 : 0.42
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: says
        Accessible.onPressAction: open()
        Keys.onPressed: event => {
            if (event.isAutoRepeat) return
            if (Ui.isMenuKey(event) && infoPage.siteName !== "") logoMenu.made().popup(jump, 0, jump.height)
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) open()
            else return
            event.accepted = true
        }
        SiteLogo {
            anchors.centerIn: parent
            width: jump.large
            height: jump.large
            visible: infoPage.siteName !== ""
            site: infoPage.siteName
            scale: area.containsMouse ? 1.06 : 1
            Behavior on scale { NumberAnimation { duration: Theme.dur(110) } }
        }
        AppIcon { anchors.centerIn: parent; visible: infoPage.siteName === ""; name: "globe"; size: Ui.sp(18); color: Theme.textPrimary }
        MouseArea {
            id: area
            anchors.centerIn: parent
            width: jump.large
            height: jump.large
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: jump.target !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (mouse.button !== Qt.RightButton) jump.open()
                else if (infoPage.siteName !== "") logoMenu.made().popup()
            }
        }
        FocusRing { shown: jump.activeFocus }
        AppToolTip {
            visible: area.containsMouse && !logoMenu.up
            x: (parent.width - width) / 2
            y: parent.height + Ui.sp(6)
            text: jump.says
        }
    }

    // the global extras switch; off, extras are not played, counted, downloaded or announced
    component ExtrasChip: Chip {
        visible: App.show.episodes.extraCount > 0
        implicitHeight: Ui.controlHeight
        interactive: true
        checkable: true
        checked: App.settings.showExtras
        iconName: "gift"
        label: qsTr("Extras") + "  " + App.show.episodes.extraCount
        onClicked: infoPage.keepPlace(() => {
            App.settings.showExtras = !App.settings.showExtras
            // the boxes to pick from show all of it
            if (infoPage.shownTab === "download") App.show.episodes.part = -1
        })
        Tip { visible: parent.hovered; text: App.settings.showExtras ? qsTr("Hide the extras of every show") : qsTr("Show the extras of every show") }
    }

    component SeasonBox: AppComboBox {
        visible: App.show.episodes.seasons.length > 0
        model: App.show.episodes.seasons.map(season => qsTr("Season %1").arg(season)).concat(qsTr("All seasons"))
        currentIndex: model && App.show.episodes.season !== 0 ? App.show.episodes.seasons.indexOf(App.show.episodes.season) : count - 1
        Accessible.name: qsTr("Season")
        onActivated: index => infoPage.keepPlace(() => {
            App.show.episodes.season = App.show.episodes.seasons[index] ?? 0
            // the boxes to pick from show all of it
            if (infoPage.shownTab === "download") App.show.episodes.part = -1
        })
    }

    QtObject {
        id: picks
        property string way: "all"
        property var own: []
        readonly property int first: Math.max(App.show.continueIndex, App.show.episodes.seasonFirst)
        readonly property int left: App.show.continueIndex >= 0 && App.show.watchedCount < App.show.episodeCount
                                    ? App.show.episodes.episodeRows(first, App.show.episodes.seasonLast, 0).length : 0
        // next0 is all that is left
        readonly property var ways: [1, 3, 5, 10].filter(n => n < left).map(n => ({ key: "next" + n, label: qsTr("Next %1").arg(n) }))
            .concat(left > 0 ? [{ key: "next0", label: qsTr("Unwatched") }] : [],
                    App.show.episodes.season !== 0 ? [{ key: "season", label: qsTr("This season") }] : [],
                    [{ key: "all", label: qsTr("All") }])
        readonly property string shownWay: way.startsWith("next") && !ways.some(one => one.key === way) ? (left > 0 ? "next0" : "all") : way
        readonly property var rows: {
            void App.settings.showExtras
            const episodes = App.show.episodes
            if (shownWay === "own") {
                if (App.settings.showExtras) return own
                const allowed = new Set(Array.from(episodes.episodeRows(0, episodes.count - 1, 0, true)))
                return own.filter(row => allowed.has(row))
            }
            return Array.from(shownWay.startsWith("next") ? episodes.episodeRows(first, episodes.seasonLast, Number(shownWay.slice(4)))
                              : shownWay === "season" ? episodes.episodeRows(episodes.seasonFirst, episodes.seasonLast, 0, true)
                              : episodes.episodeRows(0, episodes.count - 1, 0, true))
        }
        readonly property var counts: list.picking && infoPage.downloadRevision >= 0 ? App.downloadCounts(rows) : ({})
        readonly property int fresh: rows.length - (counts.downloaded ?? 0) - (counts.queued ?? 0)
        readonly property string summary: {
            const parts = [rows.length === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(rows.length)]
            if (counts.downloaded > 0) parts.push(qsTr("%1 downloaded").arg(counts.downloaded))
            if (counts.queued > 0) parts.push(qsTr("%1 queued").arg(counts.queued))
            return parts.join(" · ")
        }

        function take(key) {
            way = key
            if (key.startsWith("next")) App.settings.setValue("download/nextCount", Number(key.slice(4)))
        }
        function toggle(row) {
            own = rows.includes(row) ? rows.filter(one => one !== row) : rows.concat(row).sort((a, b) => a - b)
            way = "own"
        }
        // numbers begin again with each season, so where all are shown a row is named with its own
        // a row picked in a season no longer shown says its own too
        readonly property bool seasoned: {
            const season = App.show.episodes.season
            return App.show.episodes.seasons.length > 0 && (season === 0 || rows.some(row => {
                const of = App.show.episodes.seasonOf(row)
                return of > 0 && of !== season
            }))
        }
        function nameOf(row) {
            const number = App.show.episodes.episodeNumber(row), tag = number >= 0 ? infoPage.numberText(number) : ""
            return seasoned && tag !== "" ? "S" + App.show.episodes.seasonOf(row) + "E" + tag : tag
        }
        // the picked rows by their shown numbers, as in 7 to 11, 15
        readonly property string written: {
            const parts = []
            for (let i = 0; i < rows.length; ++i) {
                const from = i
                while (i + 1 < rows.length && rows[i + 1] === rows[i] + 1) ++i
                const a = nameOf(rows[from]), b = nameOf(rows[i])
                if (a !== "" && !(parts.length > 0 && parts[parts.length - 1] === a)) parts.push(a === b || b === "" ? a : a + "–" + b)
            }
            return parts.join(", ")
        }
        function read(text) {
            const episodes = App.show.episodes, spans = []
            for (const said of text.replace(/[第期]/g, "").replace(/\s*[-–—~～－]\s*/g, "-").split(/[,;，、；\s]+/)) {
                const at = said.match(/^(?:s(\d+)e?)?(\d+(?:\.\d+)?)(?:-(?:s(\d+)e?)?(\d+(?:\.\d+)?))?$/i)
                if (!at) continue
                // an end without a season has that of the other; with none at all it counts in every season
                const first = Number(at[1] ?? at[3] ?? 0), last = Number(at[3] ?? first)
                const ends = [first * 1e6 + Number(at[2]), last * 1e6 + Number(at[4] ?? at[2])]
                spans.push({ seasoned: first > 0, from: Math.min(...ends), to: Math.max(...ends) })
            }
            own = Array.from(episodes.episodeRows(episodes.seasonFirst, episodes.seasonLast, 0, true)).filter(row => {
                const number = episodes.episodeNumber(row), whole = episodes.seasonOf(row) * 1e6 + number
                return number >= 0 && spans.some(span => span.seasoned ? whole >= span.from && whole <= span.to : number >= span.from && number <= span.to)
            })
            way = "own"
        }

        property string resetFor: ""
        property string resetLink: ""
        function reset() {
            const episodes = App.show.episodes
            const key = [App.show.link, App.show.continueIndex, episodes.season, episodes.seasonLast].join("/")
            if (key === resetFor) return
            resetFor = key
            // rows picked by hand last as long as their show is open
            if (way === "own" && resetLink === App.show.link) return
            resetLink = App.show.link
            way = left > 0 ? "next" + App.settings.value("download/nextCount", 3) : App.show.episodes.season !== 0 ? "season" : "all"
        }
        property Connections ofShow: Connections {
            target: App.show
            function onShowChanged() { Qt.callLater(picks.reset) }
            function onLastWatchedIndexChanged() { Qt.callLater(picks.reset) }
        }
        property Connections ofList: Connections {
            target: App.show.episodes
            function onRangeChanged() { Qt.callLater(picks.reset) }
        }
        Component.onCompleted: reset()
    }

    CrossFade { id: fade; of: pane.still }
    Card {
        parent: list.contentItem
        kind: "picks"
        z: -1
        visible: list.picking
        x: -list.pad
        y: head.y + head.toolsTop
        width: infoPage.inner
        height: tail.y + legend.y + legend.height + Ui.sp(14) - y
    }
    Loader {
        parent: list.contentItem
        x: tail.x + Ui.sp(980)
        y: tail.y
        active: infoPage.shownTab === "comments" && Theme.look.details.margin > 0 && infoPage.inner >= Ui.sp(Theme.look.details.margin)
        sourceComponent: Skinned { id: margin; part: "Margin"; control: margin }
    }
    Column {
        id: tail
        parent: list.contentItem
        x: -list.pad
        y: list.footerItem?.y ?? 0
        width: infoPage.inner
        bottomPadding: Ui.sp(30)

        Item { width: 1; height: Ui.sp(26); visible: arrival.visible }
        Waiting {
            id: arrival
            width: parent.width
            // what it says and offers stays in sight
            tall: Math.max(Ui.sp(100), Math.min(Ui.sp(200), list.height - (tail.y - list.originY) - Ui.sp(190)))
            visible: infoPage.waits && (infoPage.shownTab === "about" || infoPage.shownTab === "episodes" && App.show.episodes.count === 0)
            loading: App.show.arriving
            failure: App.show.failure
            doing: infoPage.siteName !== "" ? qsTr("Asking %1").arg(infoPage.siteName) : qsTr("Loading")
            cover: infoPage.currentShow.coverUrl
            onRetried: App.show.retry()
            AppButton {
                id: lookElsewhere
                visible: arrival.failed && (App.providers.rowCount() > 1 || App.providers.indexOf(infoPage.siteName) < 0)
                secondary: true
                iconName: "search"
                text: qsTr("Look on other sites")
                onClicked: {
                    const menu = arrivalSites.made()
                    menu.showTitle = infoPage.currentShow.title
                    menu.ownProvider = infoPage.siteName
                    menu.toggleFrom(lookElsewhere, 0, lookElsewhere.height)
                }
                Later {
                    id: arrivalSites
                    anchors.fill: parent
                    SearchOnMenu {}
                }
            }
        }
        EmptyState {
            width: parent.width
            visible: App.show.episodes.shown === 0 && list.model !== null && !App.show.isLoading && !infoPage.waits
            title: App.show.episodes.only === "unwatched" && App.show.episodes.filterText === "" ? qsTr("All watched") : qsTr("No matches")
        }

        Flow {
            id: legend
            visible: list.picking
            width: parent.width
            leftPadding: list.pad
            rightPadding: leftPadding
            topPadding: Ui.sp(8)
            spacing: Ui.sp(20)
            Repeater {
                model: [{ sign: "seen", label: qsTr("Watched") }, { sign: "picked", label: qsTr("Picked") },
                        { sign: "here", label: qsTr("On this PC") }, { sign: "running", label: qsTr("Downloading") },
                        { sign: "waiting", label: qsTr("Waiting") }, { sign: "failed", label: qsTr("Failed") }]
                delegate: Row {
                    id: means
                    required property var modelData
                    readonly property string sign: modelData.sign
                    spacing: Ui.sp(7)
                    Skinned {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Ui.sp(20)
                        height: width
                        part: means.sign === "seen" ? "Seen" : "Sign"
                        control: means
                    }
                    Text { text: means.modelData.label; color: Theme.textMuted; font.pixelSize: Ui.tp(Theme.captionSize) }
                }
            }
        }
        Row {
            visible: list.picking && (picks.counts.showQueued ?? 0) > 0
            topPadding: Ui.sp(28)
            spacing: Ui.sp(8)
            Text {
                readonly property int running: Object.values(infoPage.underWay).filter(one => one.state === DownloadTask.Running).length
                visible: running > 0
                text: qsTr("%1 downloading").arg(running)
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
            LinkText {
                text: qsTr("Show in Downloads")
                color: hovered ? Theme.textPrimary : Theme.textAccent
                onClicked: Ui.gotoPage(MainWindow.Downloads)
            }
        }

        EmptyState {
            width: parent.width
            visible: App.show.episodes.count === 0 && App.show.exists && !App.show.isLoading && !infoPage.waits && infoPage.shownTab === "about"
            title: qsTr("No episodes yet")
        }
        Later {
            id: aboutTab
            readonly property bool due: infoPage.shownTab === "about" && !infoPage.waits
            onDueChanged: if (due) infoPage.build(aboutTab)
            visible: due
            opacity: infoPage.waits ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
            width: parent.width
            AboutShow {
                show: infoPage.currentShow
                ratingsAbove: infoPage.ratingsInHeadline
            }
        }

        Later {
            id: commentsView
            readonly property bool due: infoPage.shownTab === "comments"
            onDueChanged: if (due) infoPage.build(commentsView)
            visible: due
            width: Math.min(parent.width, Ui.sp(Theme.look.balloons.across))
            CommentsView {
                onBuildingChanged: Qt.callLater(list.pageComments)
                height: implicitHeight
                thread: showComments
                scrolls: false
                threadControl: infoPage.commentsPerEpisode ? threadPicker : null
            }
        }

        Later {
            id: trackerPanel
            readonly property bool due: infoPage.shownTab === "trackers"
            onDueChanged: if (due) infoPage.build(trackerPanel)
            visible: due
            width: parent.width
            TrackerPanel {
                showLink: infoPage.currentShow.link
                showTitle: infoPage.currentShow.title
                place: App.show.lastWatchedNumber
            }
        }
        LookUps {
            visible: trackerPanel.visible
            width: parent.width
            topPadding: Ui.sp(18)
            beside: true
        }
    }

    Later {
        id: coverPopup
        Popup {
            id: viewing
            parent: Overlay.overlay
            width: parent?.width ?? 0
            height: parent?.height ?? 0
            modal: true
            focus: true
            padding: 0
            closePolicy: Popup.CloseOnEscape
            Overlay.modal: Rectangle { color: Qt.alpha(Qt.darker(Theme.over.paper, 2.5), 0.92) }
            background: Item {}
            // the largest picture is asked for only while the viewer is open
            property bool sought: false
            onAboutToShow: {
                sought = true
                viewer.look(1, 0, 0)
            }
            onClosed: sought = false
            contentItem: MouseArea {
                id: viewer
                Place.over: true
                property real zoom: 1
                property real shiftX: 0
                property real shiftY: 0
                // the running zoom's target, which the next wheel step goes on from
                property var aim: ({ zoom: 1, x: 0, y: 0 })
                property point pressedAt
                property point shiftedFrom
                property bool dragged: false
                function look(at, x, y) {
                    const shown = full.status === Image.Ready ? full : stand
                    const across = shown.width * (at - 1) / 2, down = shown.height * (at - 1) / 2
                    aim = { zoom: at, x: Math.max(-across, Math.min(across, x)), y: Math.max(-down, Math.min(down, y)) }
                    zoom = aim.zoom
                    shiftX = aim.x
                    shiftY = aim.y
                }
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                // an area's own arrow would let what lies under the popup show its hand
                HoverHandler { cursorShape: viewer.zoom <= 1 ? Qt.ArrowCursor : viewer.pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
                onPressed: mouse => {
                    pressedAt = Qt.point(mouse.x, mouse.y)
                    shiftedFrom = Qt.point(aim.x, aim.y)
                    dragged = false
                }
                onPositionChanged: mouse => {
                    if (!(pressedButtons & Qt.LeftButton)) return
                    const x = mouse.x - pressedAt.x, y = mouse.y - pressedAt.y
                    if (!dragged && Math.hypot(x, y) < Qt.styleHints.startDragDistance) return
                    dragged = true
                    look(aim.zoom, shiftedFrom.x + x, shiftedFrom.y + y)
                }
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) pictureMenu.popup()
                    else if (!dragged) viewing.close()
                }
                onWheel: wheel => {
                    const to = Math.max(1, Math.min(6, aim.zoom * Math.pow(1.25, wheel.angleDelta.y / 120)))
                    const x = wheel.x - width / 2, y = wheel.y - height / 2, by = to / aim.zoom
                    look(to, x - (x - aim.x) * by, y - (y - aim.y) * by)
                }
                Behavior on zoom { enabled: viewing.opened; NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
                Behavior on shiftX { enabled: viewing.opened && !viewer.pressed; NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
                Behavior on shiftY { enabled: viewing.opened && !viewer.pressed; NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
                // the head's picture, until the largest has come
                Picture {
                    id: stand
                    readonly property real fit: implicitWidth > 0 ? Math.min(viewer.width * 0.86 / implicitWidth, viewer.height * 0.9 / implicitHeight) : 0
                    visible: full.status !== Image.Ready
                    width: implicitWidth * fit
                    height: implicitHeight * fit
                    x: (viewer.width - width) / 2 + viewer.shiftX
                    y: (viewer.height - height) / 2 + viewer.shiftY
                    scale: viewer.zoom
                    source: !viewing.sought ? "" : larger.status === Image.Ready ? larger.source : infoPage.currentShow.coverUrl
                    sourceSize.width: poster.image.decodeWidth
                    asynchronous: true
                    mipmap: true
                }
                Picture {
                    id: full
                    readonly property real fit: implicitWidth > 0 ? Math.min(viewer.width * 0.86 / implicitWidth, viewer.height * 0.9 / implicitHeight) : 0
                    width: implicitWidth * fit
                    height: implicitHeight * fit
                    x: (viewer.width - width) / 2 + viewer.shiftX
                    y: (viewer.height - height) / 2 + viewer.shiftY
                    scale: viewer.zoom
                    source: viewing.sought ? infoPage.currentShow.detailCover : ""
                    asynchronous: true
                    mipmap: true
                }
                AppSpinner { anchors.centerIn: parent; visible: running; running: full.status === Image.Loading }
                AppMenu {
                    id: pictureMenu
                    modal: true
                    Action {
                        enabled: full.status === Image.Ready
                        text: qsTr("Save picture")
                        icon.name: "save"
                        onTriggered: Ui.savePicture(full, infoPage.currentShow.title, null, Qt.size(full.implicitWidth, full.implicitHeight))
                    }
                    Action {
                        enabled: full.status === Image.Ready
                        text: qsTr("Copy picture")
                        icon.name: "copy"
                        onTriggered: Ui.copyPicture(full, Qt.size(full.implicitWidth, full.implicitHeight))
                    }
                }
            }
        }
    }

    Keys.onPressed: (event) => {
        keys.take(event)
        if (event.accepted || event.isAutoRepeat) return
        if (event.key === Qt.Key_Space)
            App.continueWatching()
        else if (event.key === Qt.Key_Escape && App.show.arriving)
            Ui.goBack()
        else if (event.key === Qt.Key_Escape && !infoPage.activeFocus)
            infoPage.forceActiveFocus()
        else if (event.key === Qt.Key_Slash && App.show.episodes.count > 1) {
            openTab("episodes", () => epFilterField.forceActiveFocus(Qt.ShortcutFocusReason))
        } else
            return
        event.accepted = true
    }

    Later {
        id: infoMigrateDialog
        anchors.fill: parent
        MigrateDialog {}
    }

    // shows that another's page leads to
    component AlsoShows: Item {
        id: also
        required property var from
        required property string title
        required property var shows
        readonly property string site: from.provider?.name ?? ""
        property bool all: false
        property int lists: 0
        visible: shows.length > 0
        Layout.fillWidth: true
        implicitHeight: listed.implicitHeight

        Connections {
            target: App.library
            function onLibraryChanged() { ++also.lists }
            function onModelReset() { ++also.lists }
        }
        Later {
            id: alsoMenu
            anchors.fill: parent
            CardMenu {
                id: cardMenu
                property var card: null
                onPlayed: queued => cardMenu.card.queue(!queued)
                onListed: type => cardMenu.card.list(type)
            }
        }
        Later {
            id: alsoLists
            anchors.fill: parent
            ListMenu {
                id: listMenu
                property var card: null
                onPicked: type => listMenu.card.list(type)
            }
        }
        Later {
            id: elsewhere
            anchors.fill: parent
            LabelMenu {}
        }
        Later {
            id: otherSites
            anchors.fill: parent
            SearchOnMenu {}
        }

        ColumnLayout {
            id: listed
            width: parent.width
            spacing: Ui.sp(12)
            Heading {
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(8)
                ruled: Theme.look.details.facts || Theme.look.details.ruled
                size: Theme.headingSize
                text: also.title
                LinkText {
                    visible: also.shows.length > wall.shortCount
                    text: also.all ? qsTr("Less") : qsTr("All %1").arg(also.shows.length)
                    color: hovered ? Theme.textPrimary : Theme.textAccent
                    onClicked: also.all = !also.all
                }
            }
            Grid {
                id: wall
                // a video's related are videos, so they take its shape
                readonly property real aspect: also.from.coverAspect > 0 && also.from.coverAspect < 1 ? also.from.coverAspect : Ui.coverAspect
                readonly property int shortCount: columns * 2
                Layout.fillWidth: true
                columns: Math.max(3, Math.floor((also.width + spacing) / Ui.sp(aspect < 1 ? 220 : 150)))
                spacing: Ui.sp(14)
                Repeater {
                    model: also.all ? also.shows : also.shows.slice(0, wall.shortCount)
                    delegate: ShowItem {
                        id: card
                        required property var modelData
                        // one without a link is not on the site
                        readonly property bool here: modelData.link !== ""
                        width: (also.width - (wall.columns - 1) * wall.spacing) / wall.columns
                        height: framed + foot.height
                        aspectRatio: wall.aspect
                        link: modelData.link
                        showTitle: modelData.title
                        showCover: modelData.cover
                        badgeText: modelData.note
                        lines: 2
                        byline: here ? "" : qsTr("Search other sites")
                        libraryType: also.lists >= 0 && here ? App.library.libraryTypeOf(modelData.link) : -1
                        showPlayAction: false
                        showAddAction: here
                        activeFocusOnTab: true
                        keyed: activeFocus
                        Accessible.role: Accessible.Link
                        Accessible.onPressAction: open()
                        function open() {
                            if (here) App.openShowInfo(modelData.link, also.site, modelData.title, modelData.cover)
                            else {
                                const menu = otherSites.made()
                                menu.showTitle = modelData.title
                                menu.ownProvider = also.site
                                menu.popup(card, card.width / 2, card.height / 2)
                            }
                        }
                        function queue(play) { App.queueCard(modelData.link, also.site, modelData.title, modelData.cover, play) }
                        function list(type) { Ui.tellAdded(App.addCardToLibrary(modelData.link, also.site, modelData.title, modelData.cover, type), type) }
                        function openMenu(at) {
                            if (!here) return elsewhere.made().show(modelData.title)
                            const menu = alsoMenu.made()
                            menu.card = card
                            menu.link = modelData.link
                            menu.showTitle = modelData.title
                            menu.provider = also.site
                            menu.pageUrl = App.siteUrl(modelData.link, also.site)
                            menu.libraryType = libraryType
                            if (at) menu.popup(at, at.width / 2, at.height / 2)
                            else menu.popup()
                        }
                        Keys.onPressed: event => {
                            if (event.isAutoRepeat) return
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) open()
                            else if (Ui.isMenuKey(event)) openMenu(card)
                            else return
                            event.accepted = true
                        }
                        onImageClicked: mouse => {
                            if (mouse.button === Qt.RightButton) openMenu(null)
                            else if (mouse.button === Qt.MiddleButton && here) queue(false)
                            else open()
                        }
                        onAddClicked: {
                            const menu = alsoLists.made()
                            menu.card = card
                            menu.openFor(modelData.link)
                        }
                    }
                }
            }
        }
    }

    component AboutShow: GridLayout {
        id: about
        required property var show
        required property bool ratingsAbove
        property bool allCast: false
        readonly property bool findsPeople: show.provider?.findsPeople ?? false
        readonly property bool beside: width >= Ui.sp(900)
        readonly property var crewLines: {
            const lines = []
            for (const person of about.show.crew) {
                const line = lines.find(entry => entry.role === person.role)
                if (line) line.names.push(person.name)
                else lines.push({ role: person.role, names: [person.name] })
            }
            return lines
        }
        readonly property var facts: about.show.facts.map(fact => ({ key: fact.key, label: factLabel(fact.key), value: fact.value }))
            .concat(about.show.counts.filter(count => count.key !== "ratings" || !about.ratingsAbove).map(count => (
                { key: count.key, label: countLabel(count.key), value: App.results.viewsText(count.count, about.show.provider?.language ?? "") })))

        columns: beside ? 2 : 1
        columnSpacing: Ui.sp(34)
        rowSpacing: Ui.sp(16)

        function searchFor(person) { Ui.searchOn(App.providers.indexOf(about.show.provider.name), person) }
        function fold() {
            synopsis.expanded = false
            allCast = false
            relatedShows.all = alikeShows.all = false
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
        function countLabel(key) {
            switch (key) {
            case "favourites": return qsTr("Favourites")
            case "followers": return qsTr("Followers")
            case "likes": return qsTr("Likes")
            case "dislikes": return qsTr("Dislikes")
            case "comments": return qsTr("Comments")
            case "danmaku": return qsTr("Danmaku")
            case "coins": return qsTr("Coins")
            case "shares": return qsTr("Shares")
            case "ratings": return qsTr("Ratings")
            case "reviews": return qsTr("Reviews")
            }
            return key
        }

        ColumnLayout {
            id: story
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Ui.sp(12)

            Item {
                id: synopsis
                property bool expanded: false
                // not a child of the grid, which would lay it out
                Later {
                    id: aboutMenu
                    anchors.fill: parent
                    LabelMenu {}
                }
                readonly property real lineHeight: descText.lineCount > 0 ? descText.implicitHeight / descText.lineCount : 0
                readonly property bool clipped: descText.lineCount > 6
                Layout.fillWidth: true
                Layout.maximumWidth: Ui.sp(860)
                implicitHeight: clipped && !expanded ? lineHeight * 5 : descText.implicitHeight
                clip: true
                Behavior on implicitHeight { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
                RichText {
                    id: descText
                    width: parent.width
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    text: "<div style=\"line-height:120%\">" + (about.show.description.length > 0 ? about.show.description : qsTr("No description")) + "</div>"
                }
            }
            LinkText {
                visible: synopsis.clipped
                text: synopsis.expanded ? qsTr("Less") : qsTr("More")
                color: hovered ? Theme.textPrimary : Theme.textAccent
                onClicked: synopsis.expanded = !synopsis.expanded
            }

            Heading {
                visible: about.show.cast.length > 0 || about.show.crew.length > 0
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(8)
                ruled: Theme.look.details.facts || Theme.look.details.ruled
                size: Theme.headingSize
                text: about.show.cast.length > 0 ? qsTr("Cast") : qsTr("Crew")
                LinkText {
                    visible: about.show.cast.length > faces.columns
                    text: about.allCast ? qsTr("Less") : qsTr("All %1").arg(about.show.cast.length)
                    color: hovered ? Theme.textPrimary : Theme.textAccent
                    onClicked: about.allCast = !about.allCast
                }
            }
            Grid {
                id: faces
                readonly property Measures.OfNamed label: Theme.look.details.named.drawn ? Theme.look.details.named : null
                visible: about.show.cast.length > 0
                Layout.fillWidth: true
                columns: Math.max(3, Math.floor((story.width + spacing) / Ui.sp(175)))
                spacing: Ui.sp(14)
                Repeater {
                    model: about.allCast ? about.show.cast : about.show.cast.slice(0, faces.columns)
                    delegate: Column {
                        id: person
                        required property var modelData
                        required property int index
                        width: (story.width - (faces.columns - 1) * faces.spacing) / faces.columns
                        spacing: Ui.sp(1)
                        Accessible.role: Accessible.StaticText
                        Accessible.name: [modelData.name, modelData.role].filter(part => part).join(", ")
                        Avatar {
                            width: parent.width
                            height: implicitHeight
                            cast: true
                            place: person.index
                            source: person.modelData.photo
                            name: person.modelData.name
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: aboutMenu.made().show(person.modelData.name) }
                        }
                        Item {
                            width: parent.width
                            height: called.height + called.y
                            // selectable, so part of a name can be searched for
                            RichText {
                                id: called
                                x: Ui.sp(faces.label?.left ?? 0)
                                y: -Ui.sp(faces.label?.lap ?? 0)
                                width: parent.width - x - Ui.sp(faces.label?.left ?? 0)
                                topPadding: Ui.sp(faces.label?.above ?? 4)
                                textFormat: TextEdit.PlainText
                                text: person.modelData.name
                                searchesWhole: true
                                acts: about.findsPeople
                                onActed: about.searchFor(person.modelData.name)
                                color: (plate.item as Skinned)?.skin?.ink ?? Theme.textPrimary
                                font.pixelSize: Ui.tp(Theme.bodySize)
                                Loader {
                                    id: plate
                                    z: -1
                                    active: faces.label !== null
                                    x: -Ui.sp(9)
                                    width: called.contentWidth + Ui.sp(18)
                                    height: called.height
                                    sourceComponent: Skinned { part: "Named"; control: called }
                                }
                            }
                        }
                        RichText {
                            width: parent.width
                            leftPadding: called.x - (faces.label ? Ui.sp(9) : 0)
                            visible: text !== ""
                            textFormat: TextEdit.PlainText
                            text: person.modelData.role
                            searchesWhole: true
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                    }
                }
            }
            Repeater {
                model: about.crewLines
                delegate: RichText {
                    required property var modelData
                    readonly property string names: modelData.names.map((name, i) => about.findsPeople
                        ? "<a href=\"" + i + "\" style=\"text-decoration:" + (Theme.look.underline !== "" ? "underline" : "none") + "; color:" + Theme.textAccent + "\">" + Ui.escapeHtml(name) + "</a>"
                        : Ui.escapeHtml(name)).join(", ")
                    Layout.fillWidth: true
                    opensLinks: false
                    onLinkActivated: link => about.searchFor(modelData.names[Number(link)])
                    text: modelData.role ? Ui.labelled(Ui.escapeHtml(modelData.role), names) : names
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
            }

            AlsoShows {
                id: relatedShows
                from: about.show
                title: qsTr("Related")
                shows: about.show.related.filter(show => !show.alike)
            }
            AlsoShows {
                id: alikeShows
                from: about.show
                title: qsTr("You may also like")
                shows: about.show.related.filter(show => show.alike)
            }
        }

        Item {
            id: factSheet
            readonly property Skin skin: (factCard.item as Skinned)?.skin ?? null
            visible: about.facts.length > 0
            Layout.preferredWidth: about.beside ? Ui.sp(330) : -1
            Layout.fillWidth: !about.beside
            Layout.alignment: Qt.AlignTop
            implicitHeight: factList.implicitHeight + factList.y + (skin?.tail || factList.y)
            Loader { id: factCard; anchors.fill: parent; active: Theme.look.details.facts; sourceComponent: Skinned { part: "Facts"; control: factSheet } }
            ColumnLayout {
                id: factList
                x: factSheet.skin?.inset ?? 0
                y: factSheet.skin?.foot ?? 0
                width: parent.width - x - (factSheet.skin?.brim ?? 0)
                spacing: 0
                Repeater {
                    model: about.facts
                    // no nested layout, which fails once a value wraps
                    delegate: Item {
                        id: fact
                        required property var modelData
                        readonly property bool uploader: modelData.key === "uploader" && about.show.uploaderId !== ""
                        readonly property real valueX: factName.width + Ui.sp(12)
                        Layout.fillWidth: true
                        implicitHeight: Math.max(factName.implicitHeight, uploader ? factUploader.implicitHeight : factBox.implicitHeight) + Ui.sp(14)
                        Text {
                            id: factName
                            y: Ui.sp(7)
                            text: fact.modelData.label
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.bodySize)
                        }
                        LinkText {
                            id: factUploader
                            visible: fact.uploader
                            x: fact.valueX
                            y: Ui.sp(7)
                            width: parent.width - x
                            horizontalAlignment: Text.AlignRight
                            text: fact.modelData.value
                            color: hovered ? Theme.textPrimary : Theme.textAccent
                            font.pixelSize: Ui.tp(Theme.bodySize)
                            elide: Text.ElideRight
                            onClicked: {
                                Ui.pendingGenre = { provider: about.show.provider?.name ?? "", uploader: about.show.uploaderId,
                                                    uploaderName: fact.modelData.value }
                                Ui.gotoPage(MainWindow.Browse)
                            }
                            Tip { text: qsTr("Videos by %1").arg(fact.modelData.value); visible: parent.hovered }
                        }
                        Column {
                            id: factBox
                            property bool open: false
                            readonly property real lineHeight: factValue.lineCount > 0 ? factValue.implicitHeight / factValue.lineCount : 0
                            readonly property bool long: factValue.lineCount > 5
                            visible: !fact.uploader
                            x: fact.valueX
                            y: Ui.sp(7)
                            width: parent.width - x
                            spacing: Ui.sp(2)
                            Item {
                                width: parent.width
                                height: factBox.long && !factBox.open ? factBox.lineHeight * 4 : factValue.implicitHeight
                                clip: true
                                RichText {
                                    id: factValue
                                    width: parent.width
                                    horizontalAlignment: TextEdit.AlignRight
                                    textFormat: TextEdit.PlainText
                                    text: fact.modelData.value
                                    color: Theme.textPrimary
                                }
                            }
                            LinkText {
                                anchors.right: parent.right
                                visible: factBox.long
                                text: factBox.open ? qsTr("Less") : qsTr("More")
                                onClicked: factBox.open = !factBox.open
                            }
                        }
                        Rectangle { visible: !factSheet.skin || fact.y + fact.height < factList.height - 1; y: parent.height - 1; width: parent.width; height: 1; color: Theme.pal.rule }
                    }
                }
            }
        }
    }

    Later {
        id: episodeMenu
        anchors.fill: parent
        AppMenu {
            id: episodeActions
            modal: true
            property int index: -1
            property bool watched: false
            property bool preview: false
            property int downloadState: 0
            property int season: 0
            property bool playing: false
            property string pageUrl: ""
            readonly property bool seasons: App.show.episodes.seasons.length > 0 && season > 0

            // at is the tile when a key opened the menu
            function show(index, watched, preview, downloadState, season, at) {
                episodeActions.index = index
                episodeActions.watched = watched
                episodeActions.preview = preview
                episodeActions.downloadState = downloadState
                episodeActions.season = season
                episodeActions.playing = App.playlist.isPlaying(App.show.link)
                episodeActions.pageUrl = App.episodeUrl(index)
                if (at) popup(at, Math.min(Ui.sp(60), at.width / 2), at.height / 2)
                else popup()
            }

            Action { text: qsTr("Play"); icon.name: "play"; onTriggered: App.playFromEpisodeList(episodeActions.index, false) }
            Action {
                // what plays goes on with its own next episode
                property bool shown: !episodeActions.playing
                text: qsTr("Queue")
                icon.name: "list-plus"
                onTriggered: App.playFromEpisodeList(episodeActions.index, true)
            }
            Action {
                property bool shown: episodeActions.downloadState === 0
                text: qsTr("Download")
                icon.name: "download"
                onTriggered: App.downloadCurrentShow(episodeActions.index, -1, downloadQuality.maxHeight)
            }
            Action {
                property bool shown: episodeActions.downloadState > 0
                text: qsTr("Show in Downloads")
                icon.name: "download-done"
                onTriggered: Ui.gotoPage(MainWindow.Downloads)
            }
            TextMenu.Separator {}
            Action {
                property bool shown: !episodeActions.preview
                text: episodeActions.watched ? qsTr("Mark unwatched") : qsTr("Mark watched")
                icon.name: episodeActions.watched ? "eye-off" : "eye"
                property string hint: Ui.keyFor("toggleWatched")
                onTriggered: infoPage.markMany(episodeActions.index, episodeActions.index, !episodeActions.watched, 0)
            }
            Action {
                property bool shown: !episodeActions.preview
                text: qsTr("Mark watched up to here")
                icon.name: "list-checks"
                onTriggered: infoPage.markMany(0, episodeActions.index, true, 0)
            }
            AppMenu {
                title: qsTr("Mark all")
                iconName: "eye"
                Action { text: qsTr("Watched"); icon.name: "eye"; onTriggered: infoPage.markMany(0, -1, true, 0) }
                Action { text: qsTr("Unwatched"); icon.name: "eye-off"; onTriggered: infoPage.markMany(0, -1, false, 0) }
                Action {
                    property bool shown: episodeActions.seasons
                    text: qsTr("Season %1 watched").arg(episodeActions.season)
                    icon.name: "eye"
                    onTriggered: infoPage.markMany(0, -1, true, episodeActions.season)
                }
                Action {
                    property bool shown: episodeActions.seasons
                    text: qsTr("Season %1 unwatched").arg(episodeActions.season)
                    icon.name: "eye-off"
                    onTriggered: infoPage.markMany(0, -1, false, episodeActions.season)
                }
            }
            TextMenu.Separator {}
            Action {
                text: qsTr("Copy title")
                icon.name: "copy"
                onTriggered: App.copyToClipboard(App.show.episodes.episodeLabel(episodeActions.index))
            }
            Action {
                text: qsTr("Search the web")
                icon.name: "globe"
                onTriggered: Ui.searchWeb(App.show.title + " " + App.show.episodes.episodeLabel(episodeActions.index))
            }
            Action {
                property bool shown: episodeActions.pageUrl !== ""
                text: qsTr("Copy episode link")
                icon.name: "link"
                onTriggered: App.copyToClipboard(episodeActions.pageUrl)
            }
            Action {
                property bool shown: episodeActions.pageUrl !== ""
                text: qsTr("Open episode on %1").arg(infoPage.siteName)
                icon.name: "external-link"
                onTriggered: Qt.openUrlExternally(episodeActions.pageUrl)
            }
        }
    }

    Later {
        id: logoMenu
        anchors.fill: parent
        AppMenu {
            id: siteActions
            modal: true
            Action {
                enabled: infoPage.pageUrl !== ""
                text: qsTr("Open this show on %1").arg(infoPage.siteName)
                icon.name: "external-link"
                onTriggered: Qt.openUrlExternally(infoPage.pageUrl)
            }
            Action {
                enabled: infoPage.siteName !== "" && App.providers.home(infoPage.siteName) !== ""
                text: qsTr("Open %1's home page").arg(infoPage.siteName)
                icon.name: "home"
                onTriggered: Qt.openUrlExternally(App.providers.home(infoPage.siteName))
            }
            TextMenu.Separator {}
            Action {
                enabled: infoPage.pageUrl !== ""
                text: qsTr("Copy the show's link")
                icon.name: "link"
                onTriggered: App.copyToClipboard(infoPage.pageUrl)
            }
        }
    }

    Later {
        id: titleMenu
        anchors.fill: parent
        AppMenu {
            id: titleActions
            modal: true
            readonly property string showTitle: infoPage.currentShow.title

            function searchWeb() { Ui.searchWeb(showTitle) }

            Action { text: qsTr("Copy title"); icon.name: "copy"; onTriggered: App.copyToClipboard(titleActions.showTitle) }
            TextMenu.Separator {}
            Action { text: qsTr("Search in AoWave"); icon.name: "search"; onTriggered: Ui.searchProviders(titleActions.showTitle) }
            Action { text: qsTr("Search the web"); icon.name: "globe"; onTriggered: titleActions.searchWeb() }
            TextMenu.Separator {}
            Action { text: qsTr("Check for new episodes"); icon.name: "refresh-cw"; onTriggered: App.reloadShow() }
            Action {
                property bool destructive: true
                text: qsTr("Forget this show")
                icon.name: "trash-2"
                onTriggered: {
                    const dropped = App.stored.dropShow(App.show.link)
                    if (dropped === 0) Ui.showInfo(qsTr("Nothing is stored about this show."))
                    else Ui.offerStored(qsTr("Forgot “%1”.").arg(titleActions.showTitle), dropped)
                }
            }
        }
    }

    Component.onCompleted: {
        shownLink = App.show.link
        expectsRows = App.show.arriving
        // a show loaded before this page was first built gets its thread here
        if (App.show.exists) {
            commentEpisode = defaultCommentEpisode()
            openComments()
        }
        infoPage.forceActiveFocus()
    }
}
