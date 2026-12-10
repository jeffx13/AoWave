pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import App

ApplicationWindow {
    id: root

    // the window's own screen minus its taskbar; Screen.desktopAvailable* spans every monitor
    function area() { return App.availableRect(root) }
    function fitWidth(w)  { return Math.max(Ui.minWidth,  Math.min(w, area().width)) }
    function fitHeight(h) { return Math.max(Ui.minHeight, Math.min(h, area().height)) }

    minimumWidth: Ui.pipMode ? root.pipMinWidth : Math.min(Ui.minWidth, area().width)
    minimumHeight: Ui.pipMode ? Math.round(root.pipMinWidth / 2.4) : Math.min(Ui.minHeight, area().height)
    width: fitWidth(Ui.defaultWidth)
    height: fitHeight(Ui.defaultHeight)
    x: area().x + (area().width - width) / 2
    y: area().y + (area().height - height) / 2

    visible: true
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowMinimizeButtonHint
    property bool quitAsked: false
    onClosing: (close) => {
        if (!quitAsked && App.downloads.active > 0) {
            close.accepted = false
            // the question would open unseen under the cover, on the taskbar or in the small window
            if (Ui.covered) return root.coverAndMinimise()
            if (Ui.pipMode) root.togglePip()
            if (root.visibility === Window.Minimized) App.showWindow()
            quitDialog.made().open()
            return
        }
        // a note or field still being typed in is kept only as it loses the focus
        if (activeFocusItem) activeFocusItem.focus = false
        // what waits for its Undo is done before anything is saved
        toast.settle()
        App.playlist.saveProgress()
        App.playlist.keepFrame(true)
        savePipRect()
        const restored = chromeVisible && !Ui.maximised
        const w = restored ? width : savedW
        const h = restored ? height : savedH
        // the size watch would centre the window as it closes
        sizeWatch.enabled = false
        App.settings.windowWidth = Math.round(w)
        App.settings.windowHeight = Math.round(h)
    }

    Connections {
        id: sizeWatch
        target: App.settings
        function onWindowSizeChanged() {
            const area = root.area()
            root.savedW = root.fitWidth(App.settings.windowWidth)
            root.savedH = root.fitHeight(App.settings.windowHeight)
            root.savedX = area.x + Math.round((area.width - root.savedW) / 2)
            root.savedY = area.y + Math.round((area.height - root.savedH) / 2)
            if (root.chromeVisible && !Ui.maximised) root.restoreGeometry()
        }
    }

    readonly property bool onPlayer: Ui.page === MainWindow.Player

    color: "transparent"
    background: Rectangle { color: root.onPlayer ? "black" : Theme.background }

    Binding { target: Theme; property: "name";         value: App.settings.themeName }
    Binding { target: Theme; property: "reduceMotion"; value: App.settings.reduceMotion }
    Binding { target: Theme; property: "daylight";     value: App.settings.daylight }
    Binding { target: Theme; property: "alive";        value: root.active && App.screenOn && !(Ui.mpv && Ui.mpv.state === MpvPlayer.Playing) }
    Binding { target: Ui; property: "uiScale";    value: App.settings.uiScale }
    Binding { target: Ui; property: "textScale";  value: App.settings.textScale }
    Binding { target: Sounds; property: "hushed"; value: !Theme.alive }

    readonly property var navOrder: [
        MainWindow.Browse, MainWindow.Details, MainWindow.Library, MainWindow.Player,
        MainWindow.Downloads, MainWindow.History, MainWindow.Settings
    ]

    function stepPage(delta) {
        if (root.onPlayer && mpvPage.stepTabs(delta)) return
        // Logs opens from Settings
        let at = navOrder.indexOf(Ui.page === MainWindow.Logs ? MainWindow.Settings : Ui.page)
        for (let i = 0; i < navOrder.length; ++i) {
            at = (at + delta + navOrder.length) % navOrder.length
            const page = navOrder[at]
            if (page === MainWindow.Details && !App.show.exists) continue
            gotoPage(page)
            return
        }
    }

    property real savedX: x
    property real savedY: y
    property real savedW: width
    property real savedH: height

    function saveGeometry() {
        savedX = x
        savedY = y
        savedW = width
        savedH = height
    }

    function applyGeometry(nx, ny, nw, nh) {
        // setGeometry moves at once, as setting them one by one shows the window between places
        setGeometry(Math.round(nx), Math.round(ny), Math.round(nw), Math.round(nh))
        // self-assigning drops any binding these began with
        x = x
        y = y
        width = width
        height = height
    }

    function restoreGeometry() {
        applyGeometry(savedX, savedY, savedW, savedH)
    }

    function fillDesktop() {
        const area = root.area()
        applyGeometry(area.x, area.y, area.width, area.height)
    }

    function fillScreen() {
        applyGeometry(Screen.virtualX, Screen.virtualY, Screen.width, Screen.height)
        raise()
    }

    // another resolution, a monitor gone or back, a moved taskbar
    readonly property string ground: [Screen.virtualX, Screen.virtualY, Screen.width, Screen.height,
                                      Screen.desktopAvailableWidth, Screen.desktopAvailableHeight].join()
    onGroundChanged: if (Ui.maximised || Ui.fullscreen) groundLater.restart()
    // Windows moves the window itself first
    Timer {
        id: groundLater
        interval: 400
        onTriggered: {
            if (root.visibility === Window.Minimized) return
            if (Ui.fullscreen) root.fillScreen()
            else if (Ui.maximised) root.fillDesktop()
        }
    }

    function toggleMaximised() {
        if (Ui.pipMode || Ui.fullscreen) return

        if (Ui.maximised) {
            Ui.maximised = false
            restoreGeometry()
        } else {
            saveGeometry()
            Ui.maximised = true
            fillDesktop()
        }
    }

    function pullOff(press, pointer) {
        Ui.maximised = false
        applyGeometry(Math.round(x + pointer.x - savedW * press.x / width), Math.round(y + pointer.y - press.y), savedW, savedH)
    }

    function toggleFullscreen() {
        if (Ui.fullscreen) {
            Ui.fullscreen = false
            if (Ui.maximised) fillDesktop()
            else                   restoreGeometry()
        } else {
            if (!Ui.maximised) saveGeometry()
            Ui.fullscreen = true
            fillScreen()
        }
    }

    property int pipReturnPage: MainWindow.Player
    property bool pipAuto: false
    property bool pipWasMaximised: false
    property bool pipWasFullscreen: false
    // where the window stood, which may be another monitor than the small one's
    property rect pipFrom
    property real pipSince: 0
    readonly property real pipMinWidth: Ui.sp(240)
    readonly property real pipMargin: 16
    // of picture-in-picture and of the small player
    readonly property real videoShape: Ui.mpv && Ui.mpv.videoAspect > 0
                                       ? Math.max(0.75, Math.min(2.4, Ui.mpv.videoAspect)) : 16 / 9

    function togglePip(auto) {
        if (Ui.pipMode) {
            pipSettle.stop()
            savePipRect()
            App.setPipWindow(root, false)
            Ui.pipMode = false
            pipAuto = false
            Ui.maximised = pipWasMaximised
            Ui.fullscreen = pipWasFullscreen

            if (Ui.fullscreen || Ui.maximised) {
                applyGeometry(pipFrom.x, pipFrom.y, pipFrom.width, pipFrom.height)
                if (Ui.fullscreen) raise()
                // that monitor may be gone or of another size by now
                groundLater.restart()
            } else {
                restoreGeometry()
            }
            // neither step is one the user would go back to
            if (pipReturnPage !== MainWindow.Player) gotoPage(pipReturnPage, true)
        } else {
            if (!Ui.maximised && !Ui.fullscreen) saveGeometry()
            pipWasMaximised = Ui.maximised
            pipWasFullscreen = Ui.fullscreen
            pipFrom = Qt.rect(x, y, width, height)
            Ui.fullscreen = false
            Ui.maximised = false
            pipReturnPage = Ui.page
            pipAuto = auto === true
            pipSince = Date.now()
            gotoPage(MainWindow.Player, true)
            Ui.pipMode = true
            const r = pipRect()
            applyGeometry(r.x, r.y, r.width, r.height)
            // natively, not by flags: changing flags re-shows the window and steals focus
            App.setPipWindow(root, true)
            if (root.active) App.focusPreviousWindow(root)
        }
    }

    // where it was left, within a monitor's area, which need not start at 0,0
    function pipRect() {
        const saved = String(App.settings.value("pip/rect", "")).split(",").map(Number)
        const known = saved.length === 4 && saved.every(n => isFinite(n)) && saved[2] > 0
        const there = known ? App.availableAt(Qt.point(saved[0] + saved[2] / 2, saved[1] + saved[3] / 2)) : Qt.rect(0, 0, 0, 0)
        const area = there.width > 0 ? there : root.area(), areaW = area.width, areaH = area.height
        const w = Math.round(Math.max(pipMinWidth, Math.min(known ? saved[2] : areaW * 0.33,
                                                             areaW * 0.8, areaH * 0.8 * videoShape)) / 4) * 4
        const h = Math.round(w / videoShape)
        let nx = areaW - w - pipMargin, ny = areaH - h - pipMargin
        if (known) {
            const sx = saved[0] - area.x, sy = saved[1] - area.y
            nx = sx + saved[2] / 2 > areaW / 2 ? sx + saved[2] - w : sx
            ny = sy + saved[3] / 2 > areaH / 2 ? sy + saved[3] - h : sy
        }
        return Qt.rect(area.x + Math.max(0, Math.min(nx, areaW - w)),
                       area.y + Math.max(0, Math.min(ny, areaH - h)), w, h)
    }
    function savePipRect() {
        if (Ui.pipMode)
            App.settings.setValue("pip/rect", [x, y, width, height].map(Math.round).join(","))
    }
    function resizePip(newWidth) {
        const area = root.area()
        const w = Math.round(Math.max(pipMinWidth, Math.min(newWidth, area.width * 0.8,
                                                            area.height * 0.8 * videoShape)) / 4) * 4
        const h = Math.round(w / videoShape)
        const right = x + width / 2 > area.x + area.width / 2, bottom = y + height / 2 > area.y + area.height / 2
        applyGeometry(right ? x + width - w : x, bottom ? y + height - h : y, w, h)
    }
    function movePip() {
        pipSettle.stop()
        startSystemMove()
    }
    function settlePip() {
        // a drag still held as picture-in-picture ends must not move the restored window
        if (!Ui.pipMode) return
        const area = root.area(), areaW = area.width, areaH = area.height
        const snap = Ui.sp(40)
        let nx = Math.max(0, Math.min(x - area.x, areaW - width))
        let ny = Math.max(0, Math.min(y - area.y, areaH - height))
        if (nx < snap) nx = pipMargin
        else if (areaW - width - nx < snap) nx = areaW - width - pipMargin
        if (ny < snap) ny = pipMargin
        else if (areaH - height - ny < snap) ny = areaH - height - pipMargin
        pipSettleX.to = area.x + nx
        pipSettleY.to = area.y + ny
        pipSettle.restart()
    }
    ParallelAnimation {
        id: pipSettle
        NumberAnimation { id: pipSettleX; target: root; property: "x"; duration: Theme.dur(180); easing.type: Easing.OutCubic }
        NumberAnimation { id: pipSettleY; target: root; property: "y"; duration: Theme.dur(180); easing.type: Easing.OutCubic }
        onFinished: root.savePipRect()
    }
    onVideoShapeChanged: if (Ui.pipMode) resizePip(width)

    readonly property bool chromeVisible: !(Ui.pipMode || Ui.fullscreen)

    readonly property bool autoPipReady: App.settings.autoPip && !App.quiet && !Ui.pipMode && !bossScreen.visible
                                         && !!Ui.mpv && Ui.mpv.state === MpvPlayer.Playing
    onVisibilityChanged: (visibility) => {
        if (visibility !== Window.Minimized || !autoPipReady) return
        App.restoreWithoutFocus(root)
        togglePip(true)
    }
    Timer {
        interval: 700
        repeat: true
        running: root.autoPipReady && root.visible && !root.active && root.visibility !== Window.Minimized
        onTriggered: if (App.coveredFraction(root) > 0.8) root.togglePip(true)
    }
    onActiveChanged: {
        if (active && Ui.pipMode && pipAuto && Date.now() - pipSince > 1000 && !pipOverlay.hovered)
            togglePip()
    }

    Component.onCompleted: {
        Ui.root = root

        if (App.launchedToPlay) {
            if (!App.quiet) root.requestActivate()
            Ui.page = MainWindow.Player
            MainWindow.setPage(MainWindow.Player)
            history = [MainWindow.Player]
            historyShows = [null]
        }

        deferredStartupTimer.start()
    }

    property var history: [MainWindow.Browse]
    // a Details step's show {link, provider, title, cover}, so Back and Forward open it again
    property var historyShows: [null]
    property int historyIndex: 0
    function currentShowStep() {
        const provider = App.show.provider
        return { link: App.show.link, provider: provider ? provider.name : "", title: App.show.title, cover: App.show.coverUrl }
    }
    function pushHistory(page) {
        history.splice(historyIndex + 1)
        historyShows.splice(historyIndex + 1)
        history.push(page)
        historyShows.push(page === MainWindow.Details ? currentShowStep() : null)
        historyIndex = history.length - 1
    }
    Connections {
        target: App.show
        function onShowChanged() {
            const step = root.historyShows[root.historyIndex]
            if (App.show.exists && Ui.page === MainWindow.Details && step && step.link !== App.show.link)
                root.pushHistory(MainWindow.Details)
        }
    }

    property string nowPlayingTitle: ""
    property string nowPlayingEpisode: ""
    readonly property bool nowPlayingActive: !!Ui.mpv
        && (Ui.mpv.state !== MpvPlayer.Stopped || Ui.mpv.isLoading || App.playlist.isLoading)
    Connections {
        target: App.playlist
        function onCurrentItemChanged() {
            root.nowPlayingTitle = App.playlist.currentShowName()
            const episode = App.playlist.currentItemName()
            // a film's one part goes by the film's name
            root.nowPlayingEpisode = episode === root.nowPlayingTitle ? "" : episode.replace(/\s*\n\s*/g, "  ")
        }
    }

    function gotoPage(page, isHistory = false, backwards = false) {
        // picture-in-picture shows only the player; a page asked for outright leaves it through showPage
        if (Ui.fullscreen || Ui.page === page || (Ui.pipMode && page !== MainWindow.Player)) return
        if (page === MainWindow.Details && !App.show.exists) return

        if (page === MainWindow.Player)
            Ui.mpv.peek(2000)
        else
            pageTurn.go(!Theme.alive || root.onPlayer ? null : pageStack.loaderOf(Ui.page), backwards)

        Ui.page = page
        MainWindow.setPage(page)
        if (!isHistory) pushHistory(page)
    }

    function showPage(page) {
        if (Ui.pipMode) togglePip()
        if (Ui.fullscreen) toggleFullscreen()
        gotoPage(page)
    }

    function goHistory(delta) {
        if (Ui.fullscreen || Ui.pipMode) return
        if (delta < 0 && root.onPlayer && mpvPage.waits) mpvPage.dropWaiting()
        if (delta < 0 && Ui.page === MainWindow.Browse && Ui.browseInside) {
            (pageStack.loadedPage(MainWindow.Browse) as BrowsePage).goBack()
            return
        }
        const missing = step => step && step.link !== App.show.link && App.providers.indexOf(step.provider) < 0
        let at = historyIndex + delta
        while (at >= 0 && at < history.length && missing(historyShows[at])) at += delta
        if (at < 0 || at >= history.length) return
        historyIndex = at
        const step = historyShows[at]
        gotoPage(history[at], true, delta < 0)
        if (step && step.link !== App.show.link) {
            const details = pageStack.loadedPage(MainWindow.Details) as DetailsPage
            if (details) details.restoreNext = step.link
            App.openShowInfo(step.link, step.provider, step.title, step.cover)
        }
    }

    Connections {
        target: Ui
        function onPageChanged() { Qt.callLater(root.focusCurrentPage) }
    }

    // a text field that lets go of focus leaves it on its page's loader, where the page's keys go unheard
    onActiveFocusItemChanged: if (activeFocusItem && activeFocusItem.parent === pageStack) Qt.callLater(focusStranded)
    // a box opened by the same press has the keys by now
    function focusStranded() { if (activeFocusItem?.parent === pageStack) focusCurrentPage() }

    // Qt leaves the keys with a control that hides, such as a button whose work is done
    readonly property bool keysHidden: !!activeFocusItem && !activeFocusItem.visible
    onKeysHiddenChanged: if (keysHidden) Qt.callLater(freeKeys)
    function freeKeys() {
        if (!keysHidden) return
        const held = []
        let at = activeFocusItem
        for (; at && at.parent !== pageStack; at = at.parent) held.push(at)
        // a page hidden as a whole has the keys back when it shows
        if (at && !at.visible) return
        // a page that is a focus scope would hand them back to the control
        if (at) for (const item of held) item.focus = false
        focusCurrentPage()
    }

    function focusCurrentPage() {
        if (bossScreen.visible) return
        if (root.onPlayer) { mpvPage.forceActiveFocus(); return }
        const page = pageStack.loaderOf(Ui.page)?.item as Item
        if (page?.visible) page.forceActiveFocus()
    }

    TitleBar {
        id: titleBar
        Place.over: root.onPlayer
        height: root.chromeVisible ? Ui.barHeight : 0
        z: 6
        anchors { top: parent.top; left: contentArea.left; right: parent.right }
        title: Ui.page === MainWindow.Details || Ui.page === MainWindow.Library ? Ui.barTitle : ""
        titleOpens: Ui.page === MainWindow.Library ? qsTr("Lists") : ""
        opacity: root.onPlayer && !mpvPage.controlsShown ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.dur(200) } }
        HoverHandler { enabled: root.onPlayer; onPointChanged: mpvPage.peek() }

        canGoBack: root.historyIndex > 0 || (Ui.page === MainWindow.Browse && Ui.browseInside)
        canGoForward: root.historyIndex + 1 < root.history.length
        // the mini player says the same and has the same buttons
        readonly property bool pill: root.nowPlayingActive && !root.onPlayer && !root.miniPlayer
        nowPlayingTitle: pill ? root.nowPlayingTitle : ""
        nowPlayingEpisode: pill ? root.nowPlayingEpisode : ""

        // a maximised window fills the work area by hand, so a move would leave it marked maximised
        onMoveRequested: if (!Ui.maximised) root.startSystemMove()
        onPulled: (press, pointer) => {
            root.pullOff(press, pointer)
            root.startSystemMove()
        }
        onMaximiseToggled: root.toggleMaximised()
        onMinimiseRequested: root.autoPipReady ? root.togglePip(true) : root.showMinimized()
        onCloseRequested: root.close()
        onHistoryStep: (delta) => root.goHistory(delta)
        onPlayerRequested: root.gotoPage(MainWindow.Player)
        trouble: notifier.folded
        onTroubleRequested: notifier.open()
        canPrevious: mpvPage.canPrevious
        canNext: mpvPage.canNext
        onEpisodeStep: (delta) => root.miniStep(delta)
    }

    Item {
        id: contentArea
        anchors {
            top: parent.top
            left: parent.left
            leftMargin: root.chromeVisible ? sideBar.docked : 0
            right: parent.right
            bottom: parent.bottom
        }
    }

    SideBar {
        id: sideBar
        z: 5
        chromeVisible: root.chromeVisible
        anchors {
            left: parent.left
            top: parent.top
            bottom: parent.bottom
        }
        onPageRequested: (page) => Ui.page === page ? root.focusCurrentPage() : root.gotoPage(page)
    }

    Rectangle {
        z: 4
        anchors { left: sideBar.right; top: sideBar.top; bottom: sideBar.bottom }
        width: 12
        opacity: Math.min(1, (sideBar.width - sideBar.docked) / 40)
        visible: opacity > 0 && Theme.look.lead === 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha("black", 0.3) }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    Timer {
        id: deferredStartupTimer
        interval: 3000
        repeat: false
        onTriggered: App.library.fetchUnwatchedEpisodes(App.library.libraryType)
    }

    Timer {
        interval: 3 * 60 * 60 * 1000
        repeat: true
        running: true
        onTriggered: App.library.fetchUnwatchedEpisodes(0, true)
    }

    Connections {
        target: App.library
        function onNewEpisodesFound(shows) {
            const listed = Ui.page === MainWindow.Library && !App.library.searchAllLists ? App.library.libraryType : -1
            Ui.newEpisodeLinks = Array.from(new Set(Ui.newEpisodeLinks.concat(shows.map(show => show.link).filter(link => App.library.libraryTypeOf(link) !== listed))))
        }
        function onPassedOver(link, rows) {
            root.offerUndo(rows.length === 1 ? qsTr("The episode before counts as watched too.")
                                             : qsTr("The %1 episodes before count as watched too.").arg(rows.length),
                           () => App.library.unmarkPassedOver(link, rows))
        }
    }

    Item {
        z: 1
        anchors.fill: contentArea
        // disabled so that keys miss the page under the finale
        enabled: !finale.shown
        // or the player beneath feels the pointer, and shows its bar's tips over the page
        HoverHandler { blocking: true; cursorShape: Qt.ArrowCursor }
        opacity: root.onPlayer ? 0 : 1
        visible: opacity > 0.001
        Behavior on opacity { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }

        layer.enabled: opacity > 0.001 && opacity < 0.999

        Skinned { id: paper; anchors.fill: parent; part: "Paper"; control: paper }
        Item { id: beneath; anchors { fill: parent; bottomMargin: updateBanner.height } }

        Rectangle {
            id: updateBanner
            property bool hidden: false
            visible: App.updateVersion !== "" && !hidden
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
            height: visible ? Ui.sp(50) : 0
            z: 1
            color: Theme.surfaceRaised
            Rectangle { width: parent.width; height: 1.5; color: Theme.pal.key }

            RowLayout {
                anchors { fill: parent; leftMargin: Ui.pageMargin; rightMargin: Ui.sp(12) }
                spacing: Ui.sp(10)
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Version %1 is available.").arg(App.updateVersion)
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    elide: Text.ElideRight
                }
                AppButton {
                    id: updateButton
                    text: qsTr("Get update")
                    compact: true
                    Tip { text: qsTr("Opens the release page"); visible: updateButton.hovered }
                    onClicked: Qt.openUrlExternally(App.updateUrl)
                }
                IconButton {
                    iconName: "x"
                    tip: qsTr("Hide until restart")
                    onClicked: updateBanner.hidden = true
                }
            }
        }

        Item {
            id: pageStack
            anchors { fill: parent; leftMargin: Ui.sp(Theme.look.lead); bottomMargin: updateBanner.height }
            // a full-page loader or error lies on bare paper, so the page under it fades out
            opacity: 1 - notifier.instead

            readonly property var pages: [
                { page: MainWindow.Browse,   file: "Pages/BrowsePage.qml" },
                { page: MainWindow.Details,   file: "Pages/DetailsPage.qml" },
                { page: MainWindow.Library,   file: "Pages/LibraryPage.qml" },
                { page: MainWindow.Downloads, file: "Pages/DownloadsPage.qml" },
                { page: MainWindow.Logs,      file: "Pages/LogsPage.qml" },
                { page: MainWindow.Settings,  file: "Pages/SettingsPage.qml" },
                { page: MainWindow.History,   file: "Pages/HistoryPage.qml" }
            ]
            function placeOf(page) { return pages.findIndex(entry => entry.page === page) }

            // what no field, button or page wanted plays and pauses the mini player
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape && root.closeNote()) { event.accepted = true; return }
                if (!root.miniPlayer || event.isAutoRepeat || Ui.recordingKey) return
                if (App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers), "player") !== "playPause") return
                root.playPause()
                event.accepted = true
            }
            readonly property int currentIndex: Math.max(0, placeOf(Ui.page))

            function loaderOf(page) { return pageLoaders.itemAt(placeOf(page)) as Loader }
            function loadedPage(page) {
                const loader = loaderOf(page)
                if (!loader) return null
                loader.active = true
                return loader.item
            }
            function settingsPage() { return loadedPage(MainWindow.Settings) as SettingsPage }

            Repeater {
                id: pageLoaders
                model: pageStack.pages
                delegate: Loader {
                    id: pageLoader
                    required property int index
                    required property var modelData
                    readonly property bool current: pageStack.currentIndex === index && !root.onPlayer
                    visible: pageStack.currentIndex === index || pageTurn.leaving === pageLoader
                    // out of sight it keeps its size, or a window being resized would lay out every page
                    Binding on width { when: pageLoader.visible; value: pageStack.width; restoreMode: Binding.RestoreNone }
                    Binding on height { when: pageLoader.visible; value: pageStack.height; restoreMode: Binding.RestoreNone }
                    active: false
                    source: active ? modelData.file : ""
                    Component.onCompleted: if (current) active = true
                    function focusPage() {
                        const page = item as Item
                        if (page) page.forceActiveFocus()
                    }
                    onCurrentChanged: {
                        if (!current) return
                        if (!pageTurn.going) arrival.restart()
                        if (!active) active = true
                        else focusPage()
                    }
                    onLoaded: {
                        // Tab goes on into the page, where it would begin at the title bar else
                        (item as Item).activeFocusOnTab = true
                        if (current) focusPage()
                    }

                    transform: Translate { id: rise }
                    ParallelAnimation {
                        id: arrival
                        NumberAnimation { target: pageLoader; property: "opacity"; from: 0; to: 1
                                          duration: Theme.dur(180); easing.type: Easing.OutCubic }
                        NumberAnimation { target: rise; property: "y"; from: Theme.reduceMotion ? 0 : 10; to: 0
                                          duration: Theme.dur(220); easing.type: Easing.OutCubic }
                    }
                }
            }
        }
        PageTurn { id: pageTurn; anchors.fill: pageStack; pages: pageStack }
    }

    Finale {
        id: finale
        z: 4.5
        onVisibleChanged: Ui.finished = visible
        anchors.fill: contentArea
        onShownChanged: if (!shown) Qt.callLater(root.focusCurrentPage)
        Connections {
            target: Ui
            function onPageChanged() { finale.close() }
        }
        Connections {
            target: App.playlist
            function onShowFinished(link) {
                Ui.rejoice()
                if (Ui.pipMode || Ui.covered) return
                const show = App.library.finishedShow(link)
                show.shots = App.playlist.stills(link).map(shot => Object.assign(shot, { at: show.seen?.[shot.row] ?? 0 }))
                finale.present(show)
                // a skipped ending would play on behind it
                if (finale.shown) Ui.mpv.pause()
            }
            // a video opened from outside would play behind it
            function onIsLoadingChanged() { if (App.playlist.isPlayRequested) finale.close() }
            function onCurrentItemChanged(index) { if (index.valid) finale.close() }
        }
    }
    Playground {
        id: playground
        z: 4.2
        anchors { fill: contentArea; bottomMargin: updateBanner.height }
        under: beneath
        covered: notifier.instead > 0 || finale.shown || tonight.open || Ui.pipMode
    }
    Timer {
        interval: 30000
        repeat: true
        running: playground.lively
        onTriggered: if (Math.random() < 0.05) Ui.visit()
    }
    Vanish { id: leaving; z: 4.3; anchors.fill: contentArea }
    function vanish(cards, act) { leaving.take(cards, act) }
    function unvanish() { leaving.bring() }
    PickTonight {
        id: tonight
        z: 120
        anchors.fill: contentArea
        onOpenChanged: if (!open) Qt.callLater(root.focusCurrentPage)
        Connections { target: Ui; function onPageChanged() { tonight.close() } }
    }
    function pickTonight() { tonight.ask() }
    Loader {
        z: 150
        anchors.fill: parent
        active: Secrets.playing !== ""
        sourceComponent: Item {
            id: surprise
            readonly property string secret: Secrets.playing
            function end() { Secrets.playing = "" }
            Connections { target: Theme; function onNameChanged() { surprise.end() } }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: surprise.end()
            }
            // over it, so that a button of its own can be pressed
            Skinned { anchors.fill: parent; part: "Hidden"; control: surprise }
        }
    }

    property bool miniDismissed: false
    onOnPlayerChanged: if (onPlayer) miniDismissed = false
    readonly property bool miniPlayer: App.settings.miniPlayer && !onPlayer && !Ui.pipMode && !miniDismissed
                                       && nowPlayingActive
    readonly property real miniMargin: Ui.sp(16)
    readonly property real miniWidth: Math.round(Math.max(Ui.sp(220),
                                          Math.min(App.settings.miniWidth, contentArea.width * 0.6,
                                                   contentArea.height * 0.6 * videoShape)) / 4) * 4
    readonly property real miniHeight: Math.round(miniWidth / videoShape)
    readonly property bool miniRight: App.settings.miniCorner % 2 === 1
    readonly property bool miniBottom: App.settings.miniCorner >= 2
    property bool miniDragging: false
    property bool miniSnapping: false
    property point miniDragPos
    readonly property real miniX: miniDragging ? miniDragPos.x
        : miniRight ? contentArea.x + contentArea.width - miniWidth - miniMargin : contentArea.x + miniMargin
    readonly property real miniFoot: contentArea.y + contentArea.height - updateBanner.height
    Binding { target: Ui; property: "miniRoom"; value: root.miniPlayer && root.miniBottom ? root.miniHeight + 2 * root.miniMargin : 0 }
    readonly property real miniY: miniDragging ? miniDragPos.y
        : miniBottom ? miniFoot - miniHeight - miniMargin : contentArea.y + Ui.barHeight + miniMargin

    Timer { id: miniSnapTimer; interval: 260; onTriggered: root.miniSnapping = false }

    // the same step as the player's, so its end pills and second press apply here too
    function playPause() { mpvPage.playPause() }
    function miniStep(offset) { mpvPage.step(offset, true) }

    PlayerPage {
        id: mpvPage
        enabled: (root.onPlayer || Ui.pipMode) && !finale.shown
        compact: root.miniPlayer
        away: (!root.onPlayer && !Ui.pipMode && !root.miniPlayer) || root.visibility === Window.Minimized
        // over what a theme draws on the page, under the side bar
        z: compact ? 4.25 : 0
        x: compact ? root.miniX : contentArea.x
        y: compact ? root.miniY : contentArea.y
        width: compact ? root.miniWidth : contentArea.width
        height: compact ? root.miniHeight : contentArea.height
        Behavior on x { enabled: root.miniSnapping; NumberAnimation { duration: Theme.dur(240); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: root.miniSnapping; NumberAnimation { duration: Theme.dur(240); easing.type: Easing.OutCubic } }
        pipControls: pipOverlay.controls

        // under the page's mouse area, as on the overlay this would take a double-click's presses
        DragHandler {
            id: pipMover
            enabled: Ui.pipMode
            target: null
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: active ? root.movePip() : root.settlePip()
        }
    }

    RectangularShadow {
        visible: root.miniPlayer
        z: 4.24
        x: mpvPage.x
        y: mpvPage.y
        width: mpvPage.width
        height: mpvPage.height
        offset.y: Ui.sp(6)
        blur: Ui.sp(28)
        color: Theme.pal.scrim
    }

    Item {
        id: miniOverlay
        objectName: "miniOverlay"
        Place.over: true
        visible: root.miniPlayer
        z: 4.26
        x: mpvPage.x
        y: mpvPage.y
        width: mpvPage.width
        height: mpvPage.height
        readonly property bool active: miniHover.hovered || root.miniDragging || miniGrip.pressed
        readonly property bool loading: !!Ui.mpv && (Ui.mpv.isLoading || App.playlist.isLoading)
        readonly property bool busy: loading || (Ui.mpv?.buffering ?? false)

        HoverHandler { id: miniHover }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: root.miniDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            property point pressAt
            property point startAt
            onPressed: (mouse) => {
                pressAt = mapToItem(root.contentItem, mouse.x, mouse.y)
                startAt = Qt.point(mpvPage.x, mpvPage.y)
            }
            onPositionChanged: (mouse) => {
                const at = mapToItem(root.contentItem, mouse.x, mouse.y)
                if (!root.miniDragging && Math.hypot(at.x - pressAt.x, at.y - pressAt.y) < 6) return
                root.miniDragging = true
                root.miniDragPos = Qt.point(
                    Math.max(contentArea.x, Math.min(contentArea.x + contentArea.width - mpvPage.width,
                                                     startAt.x + at.x - pressAt.x)),
                    Math.max(contentArea.y, Math.min(root.miniFoot - mpvPage.height, startAt.y + at.y - pressAt.y)))
            }
            onReleased: {
                if (!root.miniDragging) { root.gotoPage(MainWindow.Player); return }
                const right = mpvPage.x + mpvPage.width / 2 > contentArea.x + contentArea.width / 2
                const bottom = mpvPage.y + mpvPage.height / 2 > contentArea.y + contentArea.height / 2
                root.miniSnapping = true
                App.settings.miniCorner = (bottom ? 2 : 0) + (right ? 1 : 0)
                root.miniDragging = false
                miniSnapTimer.restart()
            }
            onCanceled: root.miniDragging = false
            onWheel: (wheel) => mpvPage.wheelVolume(wheel.angleDelta.y)
        }

        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Math.min(parent.height * 0.45, Ui.sp(52))
            opacity: miniOverlay.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.overlayScrimMid }
                GradientStop { position: 1.0; color: "transparent" }
            }
            Text {
                anchors { left: parent.left; right: miniWindowButtons.left; top: parent.top
                          leftMargin: root.miniBottom && root.miniRight ? Ui.sp(30) : Ui.sp(12)
                          rightMargin: 6; topMargin: Ui.sp(9) }
                text: root.nowPlayingEpisode !== "" ? root.nowPlayingTitle + " · " + root.nowPlayingEpisode
                                                    : root.nowPlayingTitle
                color: Theme.onOverlay
                font.pixelSize: Ui.tp(Theme.bodySize)
                elide: Text.ElideRight
            }
            Row {
                id: miniWindowButtons
                anchors { right: parent.right; top: parent.top; margins: 4
                          rightMargin: root.miniBottom && !root.miniRight ? Ui.sp(28) : 4 }
                IconButton {
                    iconName: "picture-in-picture"
                    tip: Ui.tipWithKey(qsTr("Back to the player"), "pagePlayer")
                    variant: "overlay"
                    onClicked: root.gotoPage(MainWindow.Player)
                }
                IconButton {
                    iconName: "x"
                    tip: qsTr("Close and pause")
                    variant: "overlay"
                    onClicked: {
                        App.playlist.hush()
                        root.miniDismissed = true
                    }
                }
            }
        }

        Row {
            anchors.centerIn: parent
            spacing: Ui.sp(10)
            opacity: miniOverlay.active && !miniOverlay.loading ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: "skip-back"
                size: "overlay"
                tip: qsTr("Previous episode")
                variant: "overlay"
                enabled: mpvPage.canPrevious
                onClicked: root.miniStep(-1)
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: Ui.mpv && Ui.mpv.state === MpvPlayer.Playing ? "pause" : "play"
                tip: Ui.tipWithKey(Ui.mpv && Ui.mpv.state === MpvPlayer.Playing ? qsTr("Pause") : qsTr("Play"), "playPause")
                size: "play"
                variant: "accent"
                onClicked: Ui.mpv.togglePlayPause()
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: "skip-forward"
                size: "overlay"
                tip: qsTr("Next episode")
                variant: "overlay"
                enabled: mpvPage.canNext
                onClicked: root.miniStep(1)
            }
        }

        AppSpinner {
            id: miniSpinner
            anchors.centerIn: parent
            visible: miniOverlay.busy && !(miniOverlay.active && !miniOverlay.loading)
        }
        ComingName {
            anchors { horizontalCenter: parent.horizontalCenter; top: miniSpinner.bottom; topMargin: Ui.sp(6) }
            visible: miniSpinner.visible && text !== ""
            room: miniOverlay.width - Ui.sp(20)
            text: mpvPage.coming
        }

        Item {
            id: miniProgress
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                      // past the grip where that sits at the bottom
                      leftMargin: root.miniRight && !root.miniBottom ? Ui.sp(26) : 0
                      rightMargin: !root.miniRight && !root.miniBottom ? Ui.sp(26) : 0 }
            height: Ui.sp(28)
            readonly property real fraction: Ui.mpv && Ui.mpv.duration > 0
                                             ? Math.min(1, Ui.mpv.time / Ui.mpv.duration) : 0
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Ui.sp(miniSeek.containsMouse ? 7 : miniOverlay.active ? 5 : 3)
                color: Theme.overlayFillActive
                Behavior on height { NumberAnimation { duration: Theme.dur(120) } }
                Rectangle {
                    width: parent.width * miniProgress.fraction
                    height: parent.height
                    color: Theme.onOverlayAccent
                }
            }
            MouseArea {
                id: miniSeek
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: (mouse) => {
                    if (Ui.mpv && Ui.mpv.duration > 0)
                        Ui.mpv.seek(Ui.mpv.duration * Math.max(0, Math.min(1, mouse.x / width)))
                }
            }
        }

        Item {
            width: Ui.sp(26)
            height: width
            x: root.miniRight ? 0 : parent.width - width
            y: root.miniBottom ? 0 : parent.height - height
            opacity: miniOverlay.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            AppIcon {
                anchors.centerIn: parent
                name: "move-diagonal-2"
                size: Ui.sp(14)
                color: Theme.onOverlay
                rotation: root.miniRight === root.miniBottom ? 0 : 90
            }
            MouseArea {
                id: miniGrip
                anchors.fill: parent
                hoverEnabled: true
                Accessible.role: Accessible.Grip
                Accessible.name: qsTr("Resize")
                Loader {
                    active: miniGrip.containsMouse
                    sourceComponent: AppToolTip { parent: miniGrip; text: qsTr("Resize"); visible: true }
                }
                cursorShape: root.miniRight === root.miniBottom ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                property real startX
                property real startWidth
                onPressed: (mouse) => {
                    startX = mapToItem(root.contentItem, mouse.x, 0).x
                    startWidth = root.miniWidth
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return
                    const dx = mapToItem(root.contentItem, mouse.x, 0).x - startX
                    App.settings.miniWidth = Math.round(startWidth + (root.miniRight ? -dx : dx))
                }
            }
        }
    }

    PipOverlay {
        id: pipOverlay
        visible: Ui.pipMode
        moving: pipMover.active
        asks: mpvPage.asksNext
        coming: mpvPage.coming
        z: 3
        x: mpvPage.x
        y: mpvPage.y
        width: mpvPage.width
        height: mpvPage.height
    }

    QuickSearch {
        id: quickSearch
        anchors.fill: parent
        z: 200
        onSearched: (query) => Ui.searchProviders(query, true)
        onOpenChanged: {
            if (open) return
            settingsSource?.doneFinding()
            Qt.callLater(root.focusCurrentPage)
        }
        property SettingsPage settingsSource: null
        // Settings is built on the first query, not on opening, which mostly picks a recent show
        findSettings: q => {
            if (!settingsSource) Qt.callLater(() => quickSearch.settingsSource = pageStack.settingsPage())
            return settingsSource ? settingsSource.find(q) : []
        }
        onSettingsSourceChanged: if (settingsSource && open) lookInSettings()
        // its pages are made a slice at a time, so the rest of what it found comes a moment later
        Connections {
            target: quickSearch.settingsSource
            function onFoundMore() { quickSearch.lookInSettings() }
        }
        onShowRequested: (link, provider, title) => {
            if (Ui.fullscreen) root.toggleFullscreen()
            App.openShowInfo(link, provider, title)
        }
        onSettingRequested: at => {
            root.showPage(MainWindow.Settings)
            const page = pageStack.settingsPage()
            if (page) page.reveal(at)
        }
        onActionRequested: (id) => {
            switch (id) {
            case "markWatched":      App.toggleWatched(); break
            case "toggleDanmaku":
                if (Ui.mpv && Ui.mpv.hasDanmaku) {
                    Ui.mpv.danmakuShown = !Ui.mpv.danmakuShown
                } else {
                    App.settings.danmakuEnabled = !App.settings.danmakuEnabled
                    toast.show(App.settings.danmakuEnabled ? qsTr("Danmaku on for every show") : qsTr("Danmaku off for every show"), "", "done")
                }
                break
            case "danmakuSettings":
                if (Ui.mpv && Ui.mpv.hasDanmaku) {
                    root.gotoPage(MainWindow.Player)
                    mpvPage.openDanmakuTab()
                } else {
                    root.openSettings("danmaku")
                }
                break
            case "migrate": {
                root.showPage(MainWindow.Details)
                const details = pageStack.loadedPage(MainWindow.Details) as DetailsPage
                if (details) details.openMigrate()
                break
            }
            case "privateViewing":   App.playlist.privateViewing = !App.playlist.privateViewing; break
            case "openMpvConf":      Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir + "/mpv/mpv.conf")); break
            case "openSettings":     Qt.openUrlExternally(Ui.fileUrl(App.settings.path)); break
            case "connectTracker":   root.openSettings("trackers"); break
            case "pickTonight":      root.pickTonight(); break
            case "reloadEpisode":    App.playlist.reload(); break
            }
        }
    }

    Toast {
        id: toast
        under: Math.max(root.miniRight ? Ui.miniRoom : 0, notifier.footRoom)
    }
    // a note that folds by itself takes no keys, so Escape reaches it from what had nothing to leave
    function closeNote() {
        if (!(notifier.folds && notifier.opened)) return false
        notifier.close()
        return true
    }
    Connections {
        target: App.playlist
        function onPrivateViewingChanged() {
            if (Ui.mpv && (root.onPlayer || Ui.pipMode || root.miniPlayer))
                Ui.mpv.showText(App.playlist.privateViewing ? qsTr("Private viewing on") : qsTr("Private viewing off"),
                                App.playlist.privateViewing ? "eye-off" : "eye")
        }
    }
    function offerUndo(message, undo, commit, lasts, cover) { toast.offerUndo(message, undo, commit, lasts, cover) }
    function showInfo(message, key) { toast.show(message, "", "info", key) }
    function offerAction(message, text, action, key) { toast.offerAction(message, "", text, action, key) }

    // card names the card to scroll to and flash, or part of its title
    function openSettings(category, card) {
        root.showPage(MainWindow.Settings)
        const page = pageStack.settingsPage()
        if (page) page.open(category, card ?? "")
    }
    function showWarning(message, header, action) {
        switch (action) {
        case "openAccounts":       toast.offerAction(message, header, qsTr("Sign in"), () => root.openSettings("providers", header)); break
        case "openPlayerSettings": toast.offerAction(message, header, qsTr("Settings"), () => root.openSettings("providers", qsTr("Tools"))); break
        case "openProviders":      toast.offerAction(message, header, qsTr("Settings"), () => root.openSettings("providers")); break
        case "gotoLogs":           toast.offerAction(message, header, qsTr("View logs"), () => root.showPage(MainWindow.Logs)); break
        default:                   toast.show(message, header, "warning")
        }
    }

    Connections {
        target: App
        function onPickedWatched(episodes, before, watched) {
            if (episodes === 0) { toast.show(qsTr("All watched"), "", "info"); return }
            root.offerUndo(before[0]?.said ?? (!watched ? qsTr("Marked 1 episode unwatched.") : episodes === 1 ? qsTr("Marked 1 episode watched.")
                                                                                                                 : qsTr("Marked %1 episodes watched.").arg(episodes)),
                           () => App.undoWatched(before), () => App.keepWatched(before))
        }
    }
    Connections {
        target: App.links
        function onTold(message, change) { root.offerUndo(message, () => App.links.undo(change)) }
        function onSeenAgain(show, title) {
            toast.offer(qsTr("“%1” is completed on your lists. Count this as a rewatch?").arg(title), qsTr("Rewatch"),
                        () => App.links.replay(show), () => App.links.letBe(show), 12000)
        }
    }
    Connections {
        id: queuedToast
        target: App.downloads
        property int total: 0
        property int already: 0
        // the episodes the showing message has counted
        property var counted: ({})
        function onQueued(added, skipped, newKeys, oldKeys) {
            if (!toast.showing("queued")) {
                queuedToast.total = queuedToast.already = 0
                queuedToast.counted = {}
            }
            queuedToast.total += added
            for (const key of newKeys) queuedToast.counted[key] = true
            queuedToast.already += oldKeys.filter(key => !queuedToast.counted[key]).length
            for (const key of oldKeys) queuedToast.counted[key] = true
            const total = queuedToast.total, already = queuedToast.already
            const queued = total === 1 ? qsTr("Queued 1 episode.") : qsTr("Queued %1 episodes.").arg(total)
            const message = total === 0 ? (already === 1 ? qsTr("Already downloaded or queued.")
                                                         : qsTr("All %1 are downloaded or queued already.").arg(already))
                          : already === 0 ? queued
                          : queued + " " + qsTr("%1 already downloaded or queued.").arg(already)
            if (Ui.page === MainWindow.Downloads) toast.show(message, "", "done", "queued")
            else toast.offerAction(message, "", qsTr("Show"), () => root.showPage(MainWindow.Downloads), "queued")
        }
    }
    Connections {
        id: appended
        target: App.playlist
        property int total: 0
        function onQueueing(name) {
            if (!toast.showing("appended")) appended.total = 0
            appended.tell(qsTr("Queuing “%1”…").arg(name))
        }
        function onQueued(name, already) {
            if (!toast.showing("appended")) appended.total = 0
            if (!already) ++appended.total
            appended.tell(already ? qsTr("“%1” is already in the playlist.").arg(name)
                          : appended.total === 1 ? qsTr("Queued “%1”.").arg(name) : qsTr("Queued %1 titles.").arg(appended.total))
        }
        function tell(message) {
            if (root.onPlayer) toast.show(message, "", "done", "appended")
            else toast.offerAction(message, "", qsTr("Show"), () => { root.gotoPage(MainWindow.Player); mpvPage.showEpisodes() }, "appended")
        }
    }
    Timer {
        running: true
        interval: 2000
        onTriggered: {
            const paused = App.downloads.paused
            if (paused > 0 && App.downloads.active === 0)
                toast.offerAction(paused === 1 ? qsTr("1 download is paused.") : qsTr("%1 downloads are paused.").arg(paused),
                                  qsTr("Downloads"), qsTr("Resume"), () => App.downloads.resumeAll())
        }
    }

    Later {
        id: quitDialog
        ConfirmDialog {
            id: quitting
            text: App.downloads.active === 1 ? qsTr("1 download is not finished. Quit and pause it?")
                                             : qsTr("%1 downloads are not finished. Quit and pause them?").arg(App.downloads.active)
            action: qsTr("Quit")
            harmless: true
            onConfirmed: {
                root.quitAsked = true
                root.close()
            }
            // the last one ended while it asked, so there is nothing left to ask about
            readonly property int unfinished: App.downloads.active
            onUnfinishedChanged: if (unfinished === 0 && opened) {
                close()
                root.quitAsked = true
                root.close()
            }
        }
    }
    // text fields take Ctrl+Z first and the Player uses it to skip back, so toasts get a button
    Shortcut {
        sequences: [StandardKey.Undo]
        enabled: toast.undoAction !== null && (!root.onPlayer || Ui.pipMode) && !Ui.recordingKey
        onActivated: toast.undo()
    }

    Notifier {
        id: notifier
        lift: root.miniRight ? Ui.miniRoom : 0
        home: Qt.point(titleBar.x + titleBar.troubleX, titleBar.height / 2)
        pageLeft: contentArea.x
        cover: shown.action === "" ? "" : mpvPage.asked.cover ?? ""
        onLogsRequested: root.showPage(MainWindow.Logs)
        onClosed: if (!Ui.covered) root.focusCurrentPage()
    }

    // built the first time it shows, then kept so it reopens on the same tab
    Loader {
        id: bossScreen
        // beside Qt's popup layer and above it, so a menu or dialog left open stays under the sheet
        parent: Overlay.overlay?.parent ?? root.contentItem
        anchors.fill: parent
        z: (Overlay.overlay?.z ?? 0) + 1
        visible: false
        active: false
        // or the pointer would be the one of the page under it
        HoverHandler { cursorShape: Qt.ArrowCursor }
        Binding { target: Ui; property: "covered"; value: bossScreen.visible }
        Binding { target: App; property: "covered"; value: bossScreen.visible }
        onVisibleChanged: {
            if (!visible) {
                root.focusCurrentPage()
                return
            }
            active = true
            const sheet = item as Item
            sheet.forceActiveFocus()
        }
        sourceComponent: CheatSheet {
            passes: event => ["bossKey", "bossScreen", "close"].includes(
                App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers)))
            onHideRequested: bossScreen.visible = false
            onMoveRequested: if (!Ui.maximised) root.startSystemMove()
        }
    }

    Connections {
        target: MainWindow
        function onErrorReported(message, header, action) {
            Ui.worry()
            // an error about an episode asked for shows in the player, where it was to play
            if (action === "play" && root.onPlayer && !Ui.pipMode && !Ui.covered) {
                mpvPage.failure = message
                // lets the next try show the same message again
                MainWindow.notificationClosed()
            } else notifier.show(message, header, action)
        }
        function onInfoReported(message, header)  { toast.show(message, header, "info") }
        function onDoneReported(message)          { toast.show(message, "", "done") }
        function onWarningReported(message, header, action) { root.showWarning(message, header, action) }
        // playback starts where the player is, picture-in-picture too; any other page was asked for outright
        function onNavigateRequested(page) {
            if (page === MainWindow.Player) {
                mpvPage.called = !root.onPlayer
                root.gotoPage(page)
            } else {
                root.showPage(page)
            }
        }
        function onHistoryStepRequested(delta)    { root.goHistory(delta) }
    }

    readonly property var keys: Ui.recordingKey
        ? Object.keys(App.shortcuts.bindings).reduce((none, action) => { none[action] = []; return none }, {})
        : App.shortcuts.bindings
    Shortcut { sequences: root.keys.forward; onActivated: root.goHistory(1) }
    Shortcut { sequences: root.keys.back;    onActivated: root.goHistory(-1) }
    Shortcut { sequences: root.keys.nextPage;     enabled: !Ui.pipMode; onActivated: root.stepPage(1) }
    Shortcut { sequences: root.keys.previousPage; enabled: !Ui.pipMode; onActivated: root.stepPage(-1) }

    // a popup left open under the cover would block it as a window shortcut
    Shortcut { sequences: root.keys.close; context: Ui.covered ? Qt.ApplicationShortcut : Qt.WindowShortcut; onActivated: root.close() }
    Shortcut {
        sequences: root.keys.reload
        enabled: Ui.page === MainWindow.Details && App.show.exists
        onActivated: App.reloadShow()
    }
    Shortcut { sequences: root.keys.quickSearch; enabled: !Ui.pipMode; onActivated: quickSearch.open = !quickSearch.open }
    Shortcut { sequences: root.keys.pageSearch;    onActivated: root.gotoPage(MainWindow.Browse) }
    Shortcut { sequences: root.keys.pageInfo;      onActivated: root.gotoPage(MainWindow.Details) }
    Shortcut { sequences: root.keys.pageLibrary;   onActivated: root.gotoPage(MainWindow.Library) }
    Shortcut { sequences: root.keys.pagePlayer;    onActivated: root.gotoPage(MainWindow.Player) }
    Shortcut { sequences: root.keys.pageDownloads; onActivated: root.gotoPage(MainWindow.Downloads) }
    Shortcut { sequences: root.keys.pageLogs;      onActivated: root.gotoPage(MainWindow.Logs) }
    Shortcut { sequences: root.keys.pageHistory;   onActivated: root.gotoPage(MainWindow.History) }
    Shortcut { sequences: root.keys.pageSettings;  onActivated: root.gotoPage(MainWindow.Settings) }

    function coverAndMinimise() {
        root.pipWasFullscreen = false
        root.pipWasMaximised = false
        if (Ui.pipMode) root.togglePip()
        if (Ui.fullscreen) root.toggleFullscreen()
        if (Ui.maximised) root.toggleMaximised()
        bossScreen.visible = true
        root.lower()
        root.showMinimized()
        App.playlist.hush()
    }
    // an open menu or dialog blocks window shortcuts, but never these
    Shortcut { sequences: root.keys.bossKey; context: Qt.ApplicationShortcut; onActivated: root.coverAndMinimise() }
    Shortcut {
        sequences: root.keys.bossScreen
        context: Qt.ApplicationShortcut
        onActivated: bossScreen.visible = !bossScreen.visible
    }
}
