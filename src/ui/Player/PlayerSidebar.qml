pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: sideBar
    Place.over: true
    required property MpvPlayer player
    // what plays, or would: the head names it all the while
    readonly property var head: shows.find(show => show.row === home) ?? null
    readonly property string showName: head?.title ?? ""
    readonly property string showLink: head?.link ?? ""
    readonly property string showProvider: head?.provider ?? ""
    readonly property string showCover: head?.cover ?? ""
    readonly property string episode: head ? Ui.placeOf(head) : ""
    property string filterText: ""
    // the list whose episodes show, another show's while that is looked at
    property int home: -1
    property int looked: -1
    readonly property var viewed: shows.find(show => show.row === (looked >= 0 ? looked : home)) ?? null
    property var shows: []
    readonly property string remaining: {
        const left = player.duration - player.time
        return player.duration > 0 && left > 0 ? qsTr("%1 left").arg(Ui.spanText(Math.max(60, left))) : ""
    }
    property bool   treeHasExpanded: false
    signal hideRequested()
    signal editorReleased()
    signal panelRequested(string tab)
    signal widthDragged(real width)
    signal widthSettled()
    signal widthReset()

    // folders inside the list shown
    property bool folds: false
    property string told: ""
    // what stands in the list and beside it, read anew after every change of the playlist
    function read() {
        const was = viewed?.key ?? "", past = looked >= 0
        home = App.playlist.homeRow()
        const rows = []
        for (let row = 0; row < App.playlist.rowCount(); ++row) {
            const show = App.playlist.listAt(row)
            show.cover = show.link !== "" ? App.library.savedEntry(show.link).cover : ""
            show.past = row < home
            rows.push(show)
        }
        const now = JSON.stringify([home, rows])
        if (now !== told) {
            told = now
            shows = rows
        }
        looked = past ? rows.find(show => show.key === was && show.row !== home)?.row ?? -1 : -1
        empty = rows.length === 0
        view()
    }
    function view() {
        const root = App.playlist.index(looked >= 0 ? looked : home, 0)
        if (tree.rootIndex !== root) {
            tree.rootIndex = root
            if (!selection.currentIndex.valid) scrollToIndex(App.playlist.currentChild(root))
        }
        folds = false
        for (let row = 0; !folds && row < App.playlist.rowCount(root); ++row)
            folds = App.playlist.hasChildren(App.playlist.index(row, 0, root))
        tree.forceLayout()
    }
    function look(row) {
        filterField.text = ""
        looked = row === home || row === looked ? -1 : row
        view()
        tree.collapseRecursively()
        scrollToIndex(looked >= 0 ? App.playlist.currentChild(tree.rootIndex) : selection.currentIndex)
    }
    Component.onCompleted: read()

    // last tab picked; Comments shows Episodes until a show's site has comments
    property string tab: App.settings.value("player/sidebarTab", "episodes")
    readonly property bool hasComments: episodeComments.available
    readonly property string shownTab: tab === "comments" && hasComments || tab === "danmaku" || tab === "lines" ? tab : "episodes"
    readonly property bool commentsShown: shownTab === "comments"
    function pickTab(key) {
        tab = key
        App.settings.setValue("player/sidebarTab", key)
    }
    function showTab(key) {
        pickTab(key)
        if (key === "comments") syncComments()
    }
    function step(by) {
        const tabs = ["episodes", ...(hasComments ? ["comments"] : []), "danmaku", "lines"]
        showTab(tabs[(tabs.indexOf(shownTab) + by + tabs.length) % tabs.length])
    }
    function focusSearch() {
        if (commentsShown) showTab("episodes")
        if (shownTab === "danmaku") (danmakuLoader.item as DanmakuListTab)?.focusSearch()
        else if (shownTab === "lines") (linesLoader.item as SubtitleListTab)?.focusSearch()
        else filterField.forceActiveFocus(Qt.ShortcutFocusReason)
    }

    // both where a site has show and episode threads; another show starts on the episode's
    readonly property var threads: episodeComments.threadsOf(showProvider, showLink)
    property bool wholeShow: false
    // the show wholeShow was picked on, which it holds for
    property string threadShow: ""
    CommentList {
        id: episodeComments
        orderKey: "player/commentsNewest"
        // a time in the show's thread is not this episode's
        seekable: episodeComments.episodeThread
    }
    function syncComments() {
        const episode = App.playlist.currentItemLink()
        // an episode still loading has no link yet, and its show's thread is not the one asked for
        if (!visible || episode === "" && threads.episodes) return
        episodeComments.open(showProvider, showLink, wholeShow && threads.show ? "" : episode)
    }
    onWholeShowChanged: syncComments()

    // the row Up and Down in the filter reached, which Enter plays
    property int pickRow: -1
    readonly property bool unmatched: filterText !== "" && pickRow < 0
    property bool empty: true
    function stepMatch(by) {
        for (let row = pickRow + by; row >= 0 && row < tree.rows; row += by) {
            const index = tree.index(row, 0)
            if (App.playlist.hasChildren(index) || isOut(index)) continue
            pickRow = row
            tree.positionViewAtRow(row, TableView.Contain)
            return
        }
    }
    function playPick() {
        if (pickRow < 0) return
        const index = tree.index(pickRow, 0)
        filterField.text = ""
        App.playlist.loadIndex(index)
        sideBar.editorReleased()
    }

    onFilterTextChanged: {
        tree.forceLayout()
        pickRow = -1
        if (filterText.length > 0) {
            tree.expandRecursively()
            tree.forceLayout()
            treeHasExpanded = true
            tree.contentY = 0
            tree.returnToBounds()
            stepMatch(1)
        } else {
            tree.collapseRecursively()
            scrollToIndex(looked >= 0 ? App.playlist.currentChild(tree.rootIndex) : selection.currentIndex)
        }
    }

    function openShow() { App.openShowInfo(showLink, showProvider, showName) }
    component HeadMenu: TapHandler { acceptedButtons: Qt.RightButton; enabled: !sideBar.empty; onTapped: rowMenu.made().openFor(App.playlist.index(sideBar.home, 0)) }

    function clearList() {
        if (App.playlist.clear() === 0) return
        const key = App.playlist.lastRemoval()
        Ui.offerUndo(qsTr("Playlist cleared."), () => App.playlist.restoreRemoved(key), () => App.playlist.forgetRemoved(key))
    }
    function removeRow(index, name) {
        if (!App.playlist.take(index)) return
        const key = App.playlist.lastRemoval()
        Ui.offerUndo(qsTr("Removed “%1”.").arg(name), () => App.playlist.restoreRemoved(key), () => App.playlist.forgetRemoved(key))
    }

    function anyExpanded() {
        for (let r = 0; r < tree.rows; r++)
            if (tree.isExpanded(r)) return true
        return false
    }

    function toggleExpand() {
        if (anyExpanded()) { tree.collapseRecursively(); tree.contentY = 0 }
        else tree.expandRecursively()
        tree.forceLayout()
        treeHasExpanded = anyExpanded()
    }

    Skinned { id: look; anchors.fill: parent; part: "SideList"; control: sideBar }

    Item {
        id: header
        // the window's own buttons lie over its top
        readonly property real starts: Ui.sp(Ui.fullscreen ? 14 : 52)
        anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: starts
                  leftMargin: look.skin?.inset ?? Ui.sp(14); rightMargin: Ui.sp(14) }
        height: headerColumn.implicitHeight

        ColumnLayout {
            id: headerColumn
            width: parent.width
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                // as high as the cover, before there is one too
                Layout.preferredHeight: Ui.sp(62)
                spacing: Ui.sp(12)

                CoverImage {
                    visible: sideBar.showCover !== ""
                    Layout.preferredWidth: Ui.sp(44)
                    Layout.preferredHeight: Ui.sp(62)
                    radius: 0
                    source: sideBar.showCover
                    decodeWidth: 120
                    TapHandler { enabled: sideBar.showLink !== ""; onTapped: sideBar.openShow() }
                    HeadMenu {}
                    HoverHandler { enabled: sideBar.showLink !== ""; cursorShape: Qt.PointingHandCursor }
                    Rectangle {
                        anchors.fill: parent
                        color: Theme.inkLight
                        opacity: showHover.hovered ? 0.1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Ui.sp(2)
                    HeadMenu {}
                    MarqueeText {
                        Layout.fillWidth: true
                        text: sideBar.showName !== "" ? sideBar.showName : qsTr("Playlist")
                        fontSize: Theme.look.player.listName
                        color: showHover.hovered ? Theme.onOverlayAccent : Theme.onOverlay
                        horizontalAlignment: Text.AlignLeft
                        Item {
                            width: Math.min(parent.width, parent.contentWidth)
                            height: parent.height
                            visible: sideBar.showLink !== ""
                            HoverHandler { id: showHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: sideBar.openShow() }
                        }
                    }
                    component Note: Text {
                        Layout.fillWidth: true
                        visible: sideBar.episode !== ""
                        textFormat: Text.PlainText
                        color: Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                    Note { text: sideBar.episode }
                    // its line is there before the length is known
                    Note {
                        text: sideBar.remaining || " "
                        opacity: sideBar.remaining !== "" ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                    }
                }

                RowLayout {
                    // apart, or a slip empties the list
                    spacing: Ui.sp(10)
                    // the strip at the foot has it, but for a lone list that nothing plays from
                    IconButton { visible: !queue.visible && (sideBar.viewed?.removable ?? false); iconName: "clear"; tip: qsTr("Clear playlist"); onClicked: sideBar.clearList() }
                    IconButton { iconName: "x"; tip: Ui.tipWithKey(qsTr("Close sidebar"), "playlist"); onClicked: sideBar.hideRequested() }
                }
            }

            TabStrip {
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(12)
                stacked: true
                parts: [{ key: "episodes", label: qsTr("Episodes"), icon: "list-video" }]
                       .concat(sideBar.hasComments ? [{ key: "comments", label: episodeComments.reviews ? qsTr("Reviews") : qsTr("Comments"),
                                                        icon: "message-circle" }] : [])
                       .concat([{ key: "danmaku", label: qsTr("Danmaku"), icon: "danmaku" },
                                { key: "lines", label: qsTr("Subtitles"), icon: "captions" }])
                current: sideBar.shownTab
                onPicked: key => sideBar.showTab(key)
            }

            RowLayout {
                visible: sideBar.shownTab === "episodes" && sideBar.looked >= 0
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(10)
                spacing: Ui.sp(8)
                IconButton { iconName: "chevron-left"; tip: qsTr("Back"); onClicked: sideBar.look(-1) }
                MarqueeText {
                    Layout.fillWidth: true
                    text: sideBar.viewed?.title ?? ""
                    color: Theme.onOverlay
                    horizontalAlignment: Text.AlignLeft
                }
                AppButton { compact: true; text: qsTr("Play"); iconName: "play"; onClicked: App.playlist.loadIndex(tree.rootIndex) }
            }

            RowLayout {
                visible: sideBar.shownTab === "episodes"
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(10)
                spacing: Ui.sp(4)

                AppTextField {
                    id: filterField
                    Layout.fillWidth: true
                    iconName: "search"
                    placeholderText: qsTr("Filter episodes")
                    showClearButton: true
                    onTextChanged: sideBar.filterText = text
                    onUnfocused: sideBar.editorReleased()
                    Keys.onUpPressed: sideBar.stepMatch(-1)
                    Keys.onDownPressed: sideBar.stepMatch(1)
                    Keys.onReturnPressed: sideBar.playPick()
                    Keys.onEnterPressed: sideBar.playPick()
                }
                IconButton { iconName: "locate-fixed"; tip: qsTr("Scroll to current"); onClicked: sideBar.showCurrent() }
                IconButton {
                    visible: sideBar.folds
                    iconName: sideBar.treeHasExpanded ? "list-chevrons-down-up" : "list-chevrons-up-down"
                    tip: sideBar.treeHasExpanded ? qsTr("Collapse all") : qsTr("Expand all")
                    onClicked: sideBar.toggleExpand()
                }
            }
        }
    }

    Connections {
        target: App.playlist
        function onRowsInserted() { Qt.callLater(sideBar.read) }
        function onRowsRemoved() { Qt.callLater(sideBar.read) }
        function onRowsMoved() { Qt.callLater(sideBar.read) }
        function onModelReset() { Qt.callLater(sideBar.read) }
        function onDataChanged() { Qt.callLater(sideBar.read) }
        function onStepsChanged() { Qt.callLater(sideBar.read) }
        function onCurrentItemChanged(index) {
            selection.clear()
            selection.setCurrentIndex(index, ItemSelectionModel.NoUpdate)
            let cur = index
            while (cur.valid) {
                selection.select(cur, ItemSelectionModel.Select)
                cur = cur.parent
            }
            sideBar.looked = -1
            sideBar.read()
            // what a search opened stays open
            if (sideBar.filterText === "") tree.collapseRecursively()
            sideBar.scrollToIndex(index)
            // no show is listed between shows (after a Clear), which keeps the pick
            if (sideBar.showLink !== "" && sideBar.showLink !== sideBar.threadShow) {
                sideBar.threadShow = sideBar.showLink
                sideBar.wholeShow = false
            }
            sideBar.syncComments()
        }
    }
    property var pendingScrollIndex: null

    Timer {
        id: scrollTimer
        interval: 50
        repeat: true
        property int tries: 0
        property real lastWidth: -1
        function begin() { tries = 0; lastWidth = -1; restart() }
        onTriggered: {
            if (!sideBar.pendingScrollIndex) { stop(); return }
            const settled = (sideBar.width === lastWidth)
            lastWidth = sideBar.width
            if (settled && sideBar.applyScroll(sideBar.pendingScrollIndex)) {
                sideBar.pendingScrollIndex = null
                stop()
            } else if (++tries > 40) {
                stop()
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            scrollToIndex(pendingScrollIndex ? pendingScrollIndex : selection.currentIndex)
            syncComments()
        }
    }

    function applyScroll(index) {
        if (!visible || width <= 0 || tree.height <= 0) return false
        tree.expandToIndex(index)
        tree.forceLayout()
        const row = tree.rowAtIndex(index)
        if (row < 0) return false
        tree.positionViewAtRow(row, TableView.AlignVCenter)
        treeHasExpanded = anyExpanded()
        return true
    }

    function isOut(index) { return (!App.settings.showExtras || filterText !== "") && App.playlist.isFilteredOut(index, filterText) }
    readonly property bool extras: App.settings.showExtras
    onExtrasChanged: tree.forceLayout()
    function showCurrent() {
        if (looked >= 0) sideBar.look(-1)
        else scrollToIndex(selection.currentIndex)
    }
    function scrollToIndex(index) {
        if (index === undefined || index === null || !index.valid) return
        if (filterText.length > 0 && App.playlist.isFilteredOut(index, filterText))
            filterField.text = ""
        pendingScrollIndex = index
        if (applyScroll(index)) pendingScrollIndex = null
        else if (visible) scrollTimer.begin()
    }

    Later {
        id: commentsSlot
        readonly property bool due: sideBar.commentsShown && sideBar.visible
        onDueChanged: if (due) made()
        visible: sideBar.commentsShown
        anchors { top: header.bottom; left: header.left; right: header.right; bottom: parent.bottom; topMargin: Ui.sp(10) }
        CommentsView {
            thread: episodeComments
            compact: true
            threadControl: sideBar.threads.show && sideBar.threads.episodes ? threadScope : null
            onSeekRequested: seconds => sideBar.player.seek(seconds)
        }
    }
    Component {
        id: threadScope
        Segmented {
            parts: [{ key: "episode", label: qsTr("This episode") }, { key: "show", label: qsTr("Whole show") }]
            current: sideBar.wholeShow ? "show" : "episode"
            onPicked: key => sideBar.wholeShow = key === "show"
        }
    }

    // built when first shown, then kept with its search and place
    Loader {
        id: danmakuLoader
        readonly property bool shown: sideBar.visible && sideBar.shownTab === "danmaku"
        anchors { top: header.bottom; left: header.left; right: header.right; bottom: parent.bottom; topMargin: Ui.sp(10) }
        active: false
        visible: shown
        onShownChanged: if (shown) active = true
        sourceComponent: DanmakuListTab {
            player: sideBar.player
            onEditorReleased: sideBar.editorReleased()
            onFindRequested: sideBar.panelRequested("danmakufind")
        }
    }
    Loader {
        id: linesLoader
        readonly property bool shown: sideBar.visible && sideBar.shownTab === "lines"
        anchors { top: header.bottom; left: header.left; right: header.right; bottom: parent.bottom; topMargin: Ui.sp(10) }
        active: false
        visible: shown
        onShownChanged: if (shown) active = true
        sourceComponent: SubtitleListTab {
            player: sideBar.player
            onEditorReleased: sideBar.editorReleased()
            onTracksRequested: sideBar.panelRequested("subs")
        }
    }

    Later {
        id: rowMenu
        anchors.fill: parent
        AppMenu {
            id: rowActions
            modal: true
            minWidth: Ui.sp(150)
            property var index: null
            // as Playlist::rowAt tells of it
            property var row: ({ list: false, local: false, watched: false, removable: false, showLink: "", pageUrl: "" })
            readonly property int place: index && !index.parent.valid ? index.row : -1
            property int downloadState: -1

            function openFor(index) {
                rowActions.index = index
                row = App.playlist.rowAt(index)
                downloadState = row.list ? -1 : App.rowDownloadState(index)
                popup()
            }

            Connections {
                target: App.playlist
                function onRowsInserted() { rowActions.close() }
                function onRowsRemoved() { rowActions.close() }
                function onRowsMoved() { rowActions.close() }
                function onModelReset() { rowActions.close() }
                function onLayoutChanged() { rowActions.close() }
            }

            // Menu.removeAction destroys an action, so hide items by shown (AppMenu)
            Action {
                text: qsTr("Play")
                icon.name: "play"
                onTriggered: App.playlist.loadIndex(rowActions.index)
            }
            Action {
                property bool shown: rowActions.row.showLink !== ""
                text: qsTr("Show details")
                icon.name: "details"
                onTriggered: App.openShowInfo(rowActions.row.showLink, rowActions.row.provider, rowActions.row.title)
            }
            Action {
                property bool shown: !rowActions.row.list && rowActions.row.showLink !== ""
                text: rowActions.row.watched ? qsTr("Mark unwatched") : qsTr("Mark watched")
                icon.name: rowActions.row.watched ? "eye-off" : "eye"
                onTriggered: App.toggleWatched(rowActions.index)
            }
            Action {
                property bool shown: rowActions.downloadState === 0
                text: qsTr("Download")
                icon.name: "download"
                onTriggered: App.downloadRow(rowActions.index)
            }
            Action {
                property bool shown: rowActions.downloadState > 0
                text: qsTr("Show in Downloads")
                icon.name: "download-done"
                onTriggered: Ui.gotoPage(MainWindow.Downloads)
            }
            Action {
                // the top of what comes next, right after the list that plays
                readonly property int top: rowActions.place > sideBar.home ? sideBar.home + 1 : 0
                property bool shown: rowActions.place >= 0 && rowActions.place !== sideBar.home && rowActions.place !== top
                text: qsTr("Move to top")
                icon.name: "arrow-up"
                onTriggered: App.playlist.moveRoot(rowActions.place, top)
            }
            Action {
                property bool shown: rowActions.place >= 0 && rowActions.place !== sideBar.home && rowActions.place < App.playlist.rowCount() - 1
                text: qsTr("Move to bottom")
                icon.name: "arrow-down"
                onTriggered: App.playlist.moveRoot(rowActions.place, App.playlist.rowCount() - 1)
            }
            Action {
                property bool shown: rowActions.row.pageUrl !== ""
                text: qsTr("Copy link")
                icon.name: "link"
                onTriggered: App.copyToClipboard(rowActions.row.pageUrl)
            }
            Action {
                property bool shown: rowActions.row.local
                text: qsTr("Show in folder")
                icon.name: "folder-open"
                onTriggered: App.downloads.showInFolder(rowActions.row.link)
            }
            TextMenu.Separator { shown: rowActions.row.removable }
            Action {
                property bool shown: rowActions.row.removable
                property bool destructive: true
                text: qsTr("Remove")
                icon.name: "x"
                onTriggered: sideBar.removeRow(rowActions.index, rowActions.row.name)
            }
        }
    }

    TreeView {
        id: tree
        visible: sideBar.shownTab === "episodes" && !sideBar.unmatched
        model: App.playlist
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        boundsMovement: Flickable.StopAtBounds
        keyNavigationEnabled: false
        smooth: false
        pointerNavigationEnabled: false
        selectionBehavior: TableView.SelectRows

        rowHeightProvider: function(row) {
            if (sideBar.filterText.length === 0 && App.settings.showExtras) return -1
            return sideBar.isOut(tree.index(row, 0)) ? 0 : -1
        }

        anchors { top: header.bottom; left: header.left; right: header.right; bottom: queue.top; topMargin: Ui.sp(8) }

        ScrollBar.vertical: AppScrollBar {
            parent: tree.parent
            anchors { top: tree.top; bottom: tree.bottom; left: tree.right; leftMargin: Ui.sp(2) }
        }

        selectionModel: ItemSelectionModel {
            id: selection
            model: App.playlist
        }

        delegate: Item {
            id: del
            required property bool isCurrentIndex
            required property bool isLoading
            required property string display
            required property string line
            required property string still
            required property bool pictured
            required property real aired
            required property int newSeason
            required property bool isDeletable
            required property bool isWatched
            required property bool isLocal
            required property string link
            required property real progress
            required property TreeView treeView
            required property bool expanded
            required property bool hasChildren
            required property int depth
            required property int row
            required property bool selected
            required property var index

            readonly property bool filteredOut: sideBar.isOut(del.index)
            readonly property bool now: selected && !hasChildren
            readonly property bool begun: !hasChildren && progress > 0.02 && progress < 0.97
            readonly property bool dim: isWatched && !hasChildren && !now
            readonly property string stands: hasChildren || isLoading ? "" : now ? sideBar.remaining
                                             : begun && !isWatched ? Math.round(progress * 100) + "%" : aired > 0 && (pictured || !isWatched) ? Ui.airDay(aired) : ""
            implicitWidth: tree.width
            implicitHeight: seasonHead.height + Ui.sp(hasChildren ? 42 : pictured ? 56 : 40)
            clip: true
            visible: !filteredOut

            function activate() {
                if (!del.hasChildren) {
                    App.playlist.loadIndex(del.index)
                    return
                }
                if (del.treeView.isExpanded(del.row))
                    del.treeView.collapse(del.row)
                else {
                    del.treeView.expand(del.row)
                    sideBar.scrollToIndex(App.playlist.currentChild(del.index))
                }
                sideBar.treeHasExpanded = sideBar.anyExpanded()
            }
            function openMenu() { rowMenu.made().openFor(del.index) }

            Item {
                id: seasonHead
                width: parent.width
                height: del.newSeason > 0 ? Ui.sp(34) : 0
                visible: height > 0
                Text {
                    anchors { left: parent.left; bottom: parent.bottom; bottomMargin: Ui.sp(6) }
                    text: qsTr("Season %1").arg(del.newSeason)
                    color: Theme.onOverlayAccent
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                }
            }

            ListRow {
                id: rowBox
                anchors { top: seasonHead.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                lined: !Theme.look.plainRows
                current: del.now
                hovered: rowHover.hovered
                keyed: del.row === sideBar.pickRow

                HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    acceptedModifiers: Qt.NoModifier
                    onTapped: point => {
                        if (!delBtn.visible || !delBtn.contains(delBtn.mapFromItem(rowBox, point.position)))
                            del.activate()
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: del.openMenu()
                }

                Item {
                    id: front
                    // from the data, as a reused row out of sight does not tell what it shows now
                    width: del.hasChildren ? Ui.sp(18) : del.pictured ? Ui.sp(76) : 0
                    height: parent.height
                    anchors { left: parent.left; leftMargin: Ui.sp(9) + Ui.sp(16) * del.depth }
                    // not dimmed where the theme's picture itself says it was seen
                    opacity: del.dim && !picture.skin?.draws ? 0.6 : 1
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: del.hasChildren && !del.isLocal
                        name: "chevron-right"
                        size: Ui.sp(18)
                        rotation: del.expanded ? 90 : 0
                        color: rowBox.ink
                        Behavior on rotation { NumberAnimation { duration: Theme.dur(120) } }
                    }
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: del.hasChildren && del.isLocal
                        name: del.expanded ? "folder-open" : "folder"
                        size: Ui.sp(18)
                        color: rowBox.ink
                    }
                    Skinned {
                        id: picture
                        readonly property string still: del.still
                        readonly property bool now: del.now
                        readonly property bool seen: del.isWatched && !del.now
                        readonly property real played: del.begun ? del.progress : 0
                        anchors.verticalCenter: parent.verticalCenter
                        visible: del.pictured && !del.hasChildren
                        width: Ui.sp(76)
                        height: Ui.sp(43)
                        part: "Still"
                        control: picture
                    }
                }
                Column {
                    anchors {
                        left: front.right; right: end.left; verticalCenter: parent.verticalCenter
                        leftMargin: front.width > 0 ? Ui.sp(11) : 0; rightMargin: Ui.sp(10)
                    }
                    opacity: del.dim ? 0.6 : 1
                    MarqueeText {
                        id: name
                        width: parent.width
                        text: del.hasChildren ? del.display : del.line
                        color: rowBox.ink
                        horizontalAlignment: Text.AlignLeft
                        active: rowHover.hovered
                        marqueeSpeed: 50
                    }
                    Text {
                        visible: picture.visible && text !== ""
                        text: del.stands
                        color: del.now ? rowBox.ink : Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
                Tip {
                    visible: rowHover.hovered && name.isOverflow && Theme.reduceMotion
                    text: name.text
                }
                Row {
                    id: end
                    // with nothing left to show a Row keeps the width it had
                    width: visibleChildren.length > 0 ? implicitWidth : 0
                    anchors { right: parent.right; rightMargin: Ui.sp(delBtn.visible ? 2 : 9); verticalCenter: parent.verticalCenter }
                    spacing: Ui.sp(6)
                    AppSpinner {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: del.isLoading
                        running: visible
                        width: Ui.sp(20)
                        height: width
                        color: rowBox.ink
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !picture.visible && text !== ""
                        text: del.stands
                        color: del.now ? rowBox.ink : Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                    AppIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: del.isWatched && !del.hasChildren
                        name: "check"
                        size: Ui.sp(17)
                        color: del.now ? rowBox.ink : Theme.onOverlayDim
                    }
                    IconButton {
                        id: delBtn
                        size: "small"
                        visible: !del.selected && del.isDeletable
                        iconName: "x"
                        destructive: true
                        tip: qsTr("Remove")
                        onClicked: sideBar.removeRow(del.index, del.display)
                    }
                }
                ProgressLine {
                    visible: del.begun && !picture.visible
                    onPicture: true
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: Ui.sp(3)
                    progress: del.progress
                }
            }
        }
    }

    EmptyState {
        anchors { left: tree.left; right: tree.right; verticalCenter: tree.verticalCenter }
        visible: sideBar.shownTab === "episodes" && (sideBar.empty || sideBar.unmatched)
        icon: sideBar.empty ? "list-video" : "search"
        title: sideBar.empty ? qsTr("No episodes") : qsTr("No matches")
        titleColor: Theme.onOverlayMuted
    }

    QueueStrip {
        id: queue
        anchors { left: header.left; right: header.right; bottom: parent.bottom; bottomMargin: Ui.sp(6) }
        visible: rows.length > 0 && sideBar.shownTab === "episodes"
        room: sideBar.height - header.y - header.height
        shows: sideBar.shows.filter(show => show.row !== sideBar.home)
        coming: App.playlist.coming
        looked: sideBar.looked
        onLookRequested: row => sideBar.look(row)
        onMenuRequested: row => rowMenu.made().openFor(App.playlist.index(row, 0))
        onRemoveRequested: (row, name) => sideBar.removeRow(App.playlist.index(row, 0), name)
        onClearRequested: sideBar.clearList()
    }

    Item {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Ui.sp(10)
        z: 3
        Accessible.ignored: true
        Rectangle {
            height: parent.height
            width: Ui.sp(3)
            color: Theme.onOverlayAccent
            opacity: puller.active || edgeHover.hovered ? 0.8 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
        }
        HoverHandler { id: edgeHover; cursorShape: Qt.SizeHorCursor }
        DragHandler {
            id: puller
            property real startWidth: 0
            target: null
            yAxis.enabled: false
            cursorShape: Qt.SizeHorCursor
            onActiveChanged: {
                if (active) startWidth = sideBar.width
                else sideBar.widthSettled()
            }
            onTranslationChanged: if (active) sideBar.widthDragged(startWidth - activeTranslation.x)
        }
        TapHandler { onDoubleTapped: sideBar.widthReset() }
    }
}
