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
            quitDialog.open()
            return
        }
        App.playlist.saveProgress()
        const restored = chromeVisible && !Ui.maximised
        const w = restored ? width : savedW
        const h = restored ? height : savedH
        App.settings.windowWidth = Math.round(w)
        App.settings.windowHeight = Math.round(h)
    }

    Connections {
        target: App.settings
        function onWindowSizeChanged() {
            const w = root.fitWidth(App.settings.windowWidth)
            const h = root.fitHeight(App.settings.windowHeight)
            root.savedW = w
            root.savedH = h
            if (!root.chromeVisible || Ui.maximised) return
            const area = root.area()
            root.applyGeometry(area.x + Math.round((area.width - w) / 2),
                               area.y + Math.round((area.height - h) / 2), w, h)
        }
    }

    readonly property bool onPlayer: Ui.page === MainWindow.Player

    color: "transparent"
    background: Rectangle { color: root.onPlayer ? "black" : Theme.background }

    Binding { target: Theme; property: "name";         value: App.settings.themeName }
    Binding { target: Theme; property: "reduceMotion"; value: App.settings.reduceMotion }
    Binding { target: Theme; property: "highContrast"; value: App.settings.highContrast }
    Binding { target: Theme; property: "customAccent"; value: App.settings.accentColor }
    Binding { target: Ui; property: "uiScale";    value: App.settings.uiScale }

    readonly property var navOrder: [
        MainWindow.Explore, MainWindow.Details, MainWindow.Library, MainWindow.Player,
        MainWindow.Downloads, MainWindow.History, MainWindow.Logs, MainWindow.Settings
    ]

    function stepPage(delta) {
        let at = navOrder.indexOf(Ui.page)
        if (at < 0) at = 0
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
        x = nx
        y = ny
        width = nw
        height = nh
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

    function toggleFullscreen() {
        if (Ui.pipMode) {
            pipWasFullscreen = true
            togglePip()
            return
        }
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
    property real pipSince: 0
    readonly property real pipMinWidth: Ui.sp(240)
    readonly property real pipMargin: 16
    readonly property real pipAspect: Ui.mpv && Ui.mpv.videoAspect > 0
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

            if (Ui.fullscreen)      fillScreen()
            else if (Ui.maximised)  fillDesktop()
            else                    restoreGeometry()
            if (pipReturnPage !== MainWindow.Player) gotoPage(pipReturnPage)
        } else {
            if (!Ui.maximised && !Ui.fullscreen) saveGeometry()
            pipWasMaximised = Ui.maximised
            pipWasFullscreen = Ui.fullscreen
            Ui.fullscreen = false
            Ui.maximised = false
            pipReturnPage = Ui.page
            pipAuto = auto === true
            pipSince = Date.now()
            gotoPage(MainWindow.Player)
            Ui.pipMode = true
            const r = pipRect()
            applyGeometry(r.x, r.y, r.width, r.height)
            // natively, not by flags: changing flags re-shows the window and steals focus
            App.setPipWindow(root, true)
            if (root.active) App.focusPreviousWindow(root)
        }
    }

    // positions within the area, which need not start at 0,0
    function pipRect() {
        const area = root.area(), areaW = area.width, areaH = area.height
        const saved = String(App.settings.value("pip/rect", "")).split(",").map(Number)
        const known = saved.length === 4 && saved.every(n => isFinite(n)) && saved[2] > 0
        const w = Math.round(Math.max(pipMinWidth, Math.min(known ? saved[2] : areaW * 0.33,
                                                             areaW * 0.8, areaH * 0.8 * pipAspect)) / 4) * 4
        const h = Math.round(w / pipAspect)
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
                                                            area.height * 0.8 * pipAspect)) / 4) * 4
        const h = Math.round(w / pipAspect)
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
    onPipAspectChanged: if (Ui.pipMode) resizePip(width)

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

        if (App.playlist.playAt(0)) {
            if (!App.quiet) root.requestActivate()
            Ui.page = MainWindow.Player
            MainWindow.setPage(MainWindow.Player)
            history = [MainWindow.Player]
            historyShows = [null]
        }

        deferredStartupTimer.start()
    }

    property var history: [MainWindow.Explore]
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
        // a show opened on Details, from a related show or quick search, is a step of its own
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
            root.nowPlayingEpisode = App.playlist.currentItemName().replace(/\s*\n\s*/g, "  ")
        }
    }

    function gotoPage(page, isHistory = false) {
        // picture-in-picture shows only the player; a page asked for outright leaves it through showPage
        if (Ui.fullscreen || Ui.page === page || (Ui.pipMode && page !== MainWindow.Player)) return
        if (page === MainWindow.Details && !App.show.exists) return

        if (page === MainWindow.Player)
            Ui.mpv.peek(2000)

        Ui.page = page
        MainWindow.setPage(page)
        if (!isHistory) pushHistory(page)
    }

    // a toast's button asks for the page outright, so it leaves picture-in-picture and fullscreen
    function showPage(page) {
        if (Ui.pipMode) togglePip()
        if (Ui.fullscreen) toggleFullscreen()
        gotoPage(page)
    }

    function goHistory(delta) {
        if (Ui.fullscreen || Ui.pipMode) return
        // a step whose show's site is gone is passed over
        const missing = step => step && step.link !== App.show.link && App.providers.indexOf(step.provider) < 0
        let at = historyIndex + delta
        while (at >= 0 && at < history.length && missing(historyShows[at])) at += delta
        if (at < 0 || at >= history.length) return
        historyIndex = at
        const step = historyShows[at]
        gotoPage(history[at], true)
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
    onActiveFocusItemChanged: if (activeFocusItem && activeFocusItem.parent === pageStack) Qt.callLater(focusCurrentPage)

    function focusCurrentPage() {
        if (bossScreen.visible) return
        if (root.onPlayer) { mpvPage.forceActiveFocus(); return }
        for (let i = 0; i < pageStack.children.length; i++) {
            const loader = pageStack.children[i] as Loader
            const page = loader ? loader.item as Item : null
            if (page && page.visible) { page.forceActiveFocus(); return }
        }
    }

    TitleBar {
        id: titleBar
        // its buttons grow with the text size
        height: root.chromeVisible ? Math.max(44, Ui.sp(32) + 4) : 0
        z: 6
        anchors { top: parent.top; left: parent.left; right: parent.right }

        canGoBack: root.historyIndex > 0
        canGoForward: root.historyIndex + 1 < root.history.length
        nowPlayingTitle: root.nowPlayingActive && !root.onPlayer ? root.nowPlayingTitle : ""
        nowPlayingEpisode: root.nowPlayingActive && !root.onPlayer ? root.nowPlayingEpisode : ""

        // a maximised window fills the work area by hand, so a move would leave it marked maximised
        onMoveRequested: if (!Ui.maximised) root.startSystemMove()
        onMaximiseToggled: root.toggleMaximised()
        onMinimiseRequested: root.autoPipReady ? root.togglePip(true) : root.showMinimized()
        onCloseRequested: root.close()
        onHistoryStep: (delta) => root.goHistory(delta)
        onPlayerRequested: root.gotoPage(MainWindow.Player)
        canPrevious: mpvPage.canPrevious
        canNext: mpvPage.canNext
        onEpisodeStep: (delta) => root.miniStep(delta)
    }

    Item {
        id: contentArea
        anchors {
            top: titleBar.bottom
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
            top: titleBar.bottom
            bottom: parent.bottom
        }
        onPageRequested: (page) => root.gotoPage(page)
    }

    Rectangle {
        z: 4
        anchors { left: sideBar.right; top: sideBar.top; bottom: sideBar.bottom }
        width: 12
        opacity: Math.min(1, (sideBar.width - sideBar.docked) / 40)
        visible: opacity > 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha("black", Theme.isLight ? 0.12 : 0.35) }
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

    // a show found again before Library is opened counts once
    property var newEpisodeLinks: ({})
    Connections {
        target: App.library
        function onNewEpisodesFound(shows) {
            if (Ui.page === MainWindow.Library) return
            const links = Ui.newEpisodeShows === 0 ? {} : root.newEpisodeLinks
            for (const show of shows) links[show.link] = true
            root.newEpisodeLinks = links
            Ui.newEpisodeShows = Object.keys(links).length
        }
    }

    Item {
        z: 1
        anchors.fill: contentArea
        opacity: root.onPlayer ? 0 : 1
        visible: opacity > 0.001
        Behavior on opacity { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }

        layer.enabled: opacity > 0.001 && opacity < 0.999

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.background }
                GradientStop { position: 1.0; color: Theme.bgBottom }
            }
        }

        Rectangle {
            id: updateBanner
            property bool hidden: false
            visible: App.updateVersion !== "" && !hidden
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: visible ? Ui.sp(44) : 0
            color: Theme.accentSoft

            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 8 }
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Version %1 is available.").arg(App.updateVersion)
                    color: Theme.textPrimary
                    font.pixelSize: Ui.sp(Theme.bodySize)
                    elide: Text.ElideRight
                }
                AppButton {
                    id: updateButton
                    text: qsTr("Get update")
                    compact: true
                    AppToolTip { text: qsTr("Opens the release page"); visible: updateButton.hovered }
                    onClicked: Qt.openUrlExternally(App.updateUrl)
                }
                IconButton {
                    iconName: "x"
                    tip: qsTr("Hide until restart")
                    onClicked: updateBanner.hidden = true
                }
            }
        }

        StackLayout {
            id: pageStack
            anchors { fill: parent; topMargin: updateBanner.height }

            readonly property var pageOrder: [
                MainWindow.Explore, MainWindow.Details, MainWindow.Library,
                MainWindow.Downloads, MainWindow.Logs, MainWindow.Settings, MainWindow.History
            ]
            currentIndex: Math.max(0, pageOrder.indexOf(Ui.page))

            function loadedPage(page) {
                const loader = pageLoaders.itemAt(pageOrder.indexOf(page)) as Loader
                if (!loader) return null
                loader.active = true
                return loader.item
            }
            function settingsPage() { return loadedPage(MainWindow.Settings) as SettingsPage }

            Repeater {
                id: pageLoaders
                model: [
                    "Pages/ExplorePage.qml",
                    "Pages/DetailsPage.qml",
                    "Pages/LibraryPage.qml",
                    "Pages/DownloadsPage.qml",
                    "Pages/LogsPage.qml",
                    "Pages/SettingsPage.qml",
                    "Pages/HistoryPage.qml"
                ]
                delegate: Loader {
                    id: pageLoader
                    required property int index
                    required property string modelData
                    readonly property bool current: pageStack.currentIndex === index && !root.onPlayer
                    active: false
                    source: active ? modelData : ""
                    Component.onCompleted: if (current) active = true
                    function focusPage() {
                        const page = item as Item
                        if (page) page.forceActiveFocus()
                    }
                    onCurrentChanged: {
                        if (!current) return
                        arrival.restart()
                        if (!active) active = true
                        else focusPage()
                    }
                    onLoaded: if (current) focusPage()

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
    }

    LoadingScreen {
        z: 100
        anchors.fill: contentArea
        readonly property bool cancellablePage: Ui.page === MainWindow.Explore
                                             || Ui.page === MainWindow.Details
                                             || Ui.page === MainWindow.Library
                                             || Ui.page === MainWindow.History
        readonly property bool showLoading: App.show.isLoading && !App.show.isRefreshing
        loading: {
            switch (Ui.page) {
            case MainWindow.Explore:  return showLoading || (App.playlist.isLoading && !Ui.miniHold)
            case MainWindow.Details:    return App.playlist.isLoading || showLoading
            case MainWindow.Library:
            case MainWindow.History: return showLoading || (App.playlist.isLoading && !Ui.miniHold)
            default: return false
            }
        }
        cancellable: cancellablePage
        onCancelled: {
            if (App.explorer.isLoading) App.explorer.cancel()
            if (App.show.isLoading)     App.show.cancel()
            if (App.playlist.isLoading) App.playlist.cancel()
        }
    }

    property bool miniDismissed: false
    onOnPlayerChanged: if (onPlayer) miniDismissed = false
    readonly property bool miniPlayer: App.settings.miniPlayer && !onPlayer && !Ui.pipMode && !miniDismissed
                                       && nowPlayingActive
    readonly property real miniMargin: Ui.sp(16)
    readonly property real miniRadius: Ui.sp(12)
    readonly property real miniAspect: Ui.mpv && Ui.mpv.videoAspect > 0
                                       ? Math.max(0.75, Math.min(2.4, Ui.mpv.videoAspect)) : 16 / 9
    readonly property real miniWidth: Math.round(Math.max(Ui.sp(220),
                                          Math.min(App.settings.miniWidth, contentArea.width * 0.6,
                                                   contentArea.height * 0.6 * miniAspect)) / 4) * 4
    readonly property real miniHeight: Math.round(miniWidth / miniAspect)
    readonly property bool miniRight: App.settings.miniCorner % 2 === 1
    readonly property bool miniBottom: App.settings.miniCorner >= 2
    property bool miniDragging: false
    property bool miniSnapping: false
    property point miniDragPos
    readonly property real miniX: miniDragging ? miniDragPos.x
        : miniRight ? contentArea.x + contentArea.width - miniWidth - miniMargin : contentArea.x + miniMargin
    readonly property real miniY: miniDragging ? miniDragPos.y
        : miniBottom ? contentArea.y + contentArea.height - miniHeight - miniMargin : contentArea.y + miniMargin

    Timer { id: miniSnapTimer; interval: 260; onTriggered: root.miniSnapping = false }

    readonly property bool anyLoading: !!Ui.mpv && (Ui.mpv.isLoading || App.playlist.isLoading)
    onAnyLoadingChanged: if (!anyLoading) Qt.callLater(() => { Ui.miniHold = false })

    // the same step as the player's, so its end pills and second press apply here too
    function playPause() { mpvPage.playPause() }

    function miniStep(offset) {
        Ui.miniHold = true
        mpvPage.step(offset, true)
        if (!anyLoading) Ui.miniHold = false
    }

    PlayerPage {
        id: mpvPage
        enabled: root.onPlayer || Ui.pipMode
        compact: root.miniPlayer
        z: compact ? 2 : 0
        x: compact ? root.miniX : contentArea.x
        y: compact ? root.miniY : contentArea.y
        width: compact ? root.miniWidth : contentArea.width
        height: compact ? root.miniHeight : contentArea.height
        Behavior on x { enabled: root.miniSnapping; NumberAnimation { duration: Theme.dur(240); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: root.miniSnapping; NumberAnimation { duration: Theme.dur(240); easing.type: Easing.OutCubic } }
        videoRadius: compact ? root.miniRadius : 0

        // a drag from anywhere in picture-in-picture, a button too, is Windows' own move
        // under the page's mouse area, since on the overlay it would take the presses a double-click needs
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
        z: 1.5
        x: mpvPage.x
        y: mpvPage.y
        width: mpvPage.width
        height: mpvPage.height
        radius: root.miniRadius
        offset.y: Ui.sp(6)
        blur: Ui.sp(28)
        color: Theme.scrim
    }

    Item {
        id: miniOverlay
        objectName: "miniOverlay"
        visible: root.miniPlayer
        z: 3
        x: mpvPage.x
        y: mpvPage.y
        width: mpvPage.width
        height: mpvPage.height
        readonly property bool active: miniHover.hovered || root.miniDragging || miniGrip.pressed
        readonly property bool busy: !!Ui.mpv && (Ui.mpv.isLoading || App.playlist.isLoading)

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
                    Math.max(contentArea.y, Math.min(contentArea.y + contentArea.height - mpvPage.height,
                                                     startAt.y + at.y - pressAt.y)))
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
        }

        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Math.min(parent.height * 0.45, Ui.sp(52))
            radius: root.miniRadius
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
                font.pixelSize: Ui.sp(Theme.compactSize)
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Row {
                id: miniWindowButtons
                anchors { right: parent.right; top: parent.top; margins: 4
                          rightMargin: root.miniBottom && !root.miniRight ? Ui.sp(28) : 4 }
                IconButton {
                    iconName: "maximize"
                    tip: Ui.tipWithKey(qsTr("Back to the player"), "pagePlayer")
                    variant: "overlay"
                    onClicked: root.gotoPage(MainWindow.Player)
                }
                IconButton {
                    iconName: "x"
                    tip: qsTr("Close and pause")
                    variant: "overlay"
                    onClicked: {
                        if (Ui.mpv && Ui.mpv.state === MpvPlayer.Playing) Ui.mpv.pause()
                        root.miniDismissed = true
                    }
                }
            }
        }

        Row {
            anchors.centerIn: parent
            spacing: Ui.sp(10)
            opacity: miniOverlay.active && !miniOverlay.busy ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: "skip-back"
                size: "overlay"
                tip: Ui.tipWithKey(qsTr("Previous episode"), "previousEpisode")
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
                tip: Ui.tipWithKey(qsTr("Next episode"), "nextEpisode")
                variant: "overlay"
                enabled: mpvPage.canNext
                onClicked: root.miniStep(1)
            }
        }

        AppSpinner {
            anchors.centerIn: parent
            visible: miniOverlay.busy
        }

        Item {
            id: miniProgress
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                      leftMargin: root.miniRadius * 0.6; rightMargin: root.miniRadius * 0.6 }
            height: Ui.sp(14)
            readonly property real fraction: Ui.mpv && Ui.mpv.duration > 0
                                             ? Math.min(1, Ui.mpv.time / Ui.mpv.duration) : 0
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 3 }
                height: miniOverlay.active ? 4 : 3
                radius: height / 2
                color: Theme.overlayFillActive
                Rectangle {
                    width: parent.width * miniProgress.fraction
                    height: parent.height
                    radius: parent.radius
                    color: Theme.accent
                }
            }
            MouseArea {
                anchors.fill: parent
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
                name: "arrow-up-left"
                size: 14
                color: Theme.onOverlay
                rotation: root.miniRight ? (root.miniBottom ? 0 : 270) : (root.miniBottom ? 90 : 180)
            }
            MouseArea {
                id: miniGrip
                anchors.fill: parent
                cursorShape: root.miniRight === root.miniBottom ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                property real startX
                property real startWidth
                onPressed: (mouse) => {
                    startX = mapToItem(root.contentItem, mouse.x, 0).x
                    startWidth = root.miniWidth
                }
                onPositionChanged: (mouse) => {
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
        onSearched: (query) => Ui.searchProviders(query)
        // the page takes the keys back, as it had them before
        onOpenChanged: if (!open) Qt.callLater(root.focusCurrentPage)
        property SettingsPage settingsSource: null
        // Settings is built on the first query, not on opening, which mostly picks a recent show
        findSettings: q => {
            if (!settingsSource) Qt.callLater(() => quickSearch.settingsSource = pageStack.settingsPage())
            return settingsSource ? settingsSource.find(q) : []
        }
        onShowRequested: (link, provider, title) => {
            if (Ui.fullscreen) root.toggleFullscreen()
            App.openShowInfo(link, provider, title)
        }
        onSettingRequested: label => {
            root.showPage(MainWindow.Settings)
            const page = pageStack.settingsPage()
            if (page) page.reveal(label)
        }
        onActionRequested: (id) => {
            switch (id) {
            case "markWatched":      App.playlist.markCurrentWatched(); break
            case "toggleDanmaku":
                // the show playing, else the default for every show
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
                    root.openSettings("player", qsTr("Danmaku"))
                }
                break
            case "migrate": {
                root.showPage(MainWindow.Details)
                const details = pageStack.loadedPage(MainWindow.Details) as DetailsPage
                if (details) details.openMigrate()
                break
            }
            case "openMpvConf":      Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir + "/mpv/mpv.conf")); break
            case "openSettings":     Qt.openUrlExternally(Ui.fileUrl(App.settings.path)); break
            case "connectTracker":   root.openSettings("accounts", qsTr("Watch lists")); break
            case "reloadEpisode":    App.playlist.reload(); break
            }
        }
    }

    Toast {
        id: toast
    }
    function offerUndo(message, undo, commit) { toast.offerUndo(message, undo, commit) }
    function showInfo(message, key) { toast.show(message, "", "info", key) }

    // card names the card to scroll to and flash, or part of its title
    function openSettings(category, card) {
        root.showPage(MainWindow.Settings)
        const page = pageStack.settingsPage()
        if (page) page.open(category, card ?? "")
    }
    function showWarning(message, header, action) {
        switch (action) {
        case "openAccounts":       toast.offerAction(message, header, qsTr("Sign in"), () => root.openSettings("accounts", header)); break
        case "openPlayerSettings": toast.offerAction(message, header, qsTr("Settings"), () => root.openSettings("system", qsTr("Tools"))); break
        case "openProviders":      toast.offerAction(message, header, qsTr("Settings"), () => root.openSettings("providers")); break
        case "gotoLogs":           toast.offerAction(message, header, qsTr("View logs"), () => root.showPage(MainWindow.Logs)); break
        default:                   toast.show(message, header, "warning")
        }
    }

    Connections {
        id: queuedToast
        target: App.downloads
        // queued downloads in a row add up in one toast
        property int total: 0
        property int already: 0
        function onQueued(added, skipped) {
            if (!toast.showing("queued")) queuedToast.total = queuedToast.already = 0
            queuedToast.total += added
            queuedToast.already += skipped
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
    Timer {
        running: true
        interval: 2000
        onTriggered: {
            const paused = App.downloads.paused
            if (paused > 0 && App.downloads.active === 0)
                toast.offerAction(paused === 1 ? qsTr("1 download is paused.") : qsTr("%1 downloads are paused.").arg(paused),
                                  "", qsTr("Resume"), () => App.downloads.resumeAll())
        }
    }

    AppPopup {
        id: quitDialog
        modal: true
        focus: true
        onOpened: quitButton.forceActiveFocus()
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(460, parent ? parent.width - 60 : 460)
        padding: 18

        contentItem: ColumnLayout {
            spacing: 14
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.bodySize)
                text: App.downloads.active === 1 ? qsTr("1 download is running. Quit and pause it?")
                                                 : qsTr("%1 downloads are running. Quit and pause them?").arg(App.downloads.active)
            }
            RowLayout {
                spacing: 8
                Item { Layout.fillWidth: true }
                AppButton {
                    secondary: true
                    text: qsTr("Cancel")
                    onClicked: quitDialog.close()
                }
                AppButton {
                    id: quitButton
                    text: qsTr("Quit")
                    onClicked: {
                        quitDialog.close()
                        root.quitAsked = true
                        root.close()
                    }
                }
            }
        }
    }
    // a text field takes Ctrl+Z before a shortcut sees it; the Player keeps it for Skip back, so its
    // toast shows Undo as a button, except in picture-in-picture, where no toast shows
    Shortcut {
        sequences: [StandardKey.Undo]
        enabled: toast.undoAction !== null && (!root.onPlayer || Ui.pipMode) && !Ui.recordingKey
        onActivated: toast.undo()
    }

    Notifier {
        id: notifier
        onLogsRequested: root.showPage(MainWindow.Logs)
        // the cover keeps the keys while it shows
        onClosed: if (!Ui.covered) root.focusCurrentPage()
    }

    // built the first time it shows, then kept so it reopens on the same tab
    Loader {
        id: bossScreen
        anchors.fill: parent
        z: 1000
        visible: false
        active: false
        Binding { target: Ui; property: "covered"; value: bossScreen.visible }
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
            passes: event => ["bossKey", "bossScreen"].includes(
                App.shortcuts.actionFor(App.shortcuts.keyText(event.key, event.modifiers)))
            onHideRequested: bossScreen.visible = false
            onMoveRequested: if (!Ui.maximised) root.startSystemMove()
        }
    }

    Connections {
        target: MainWindow
        function onErrorReported(message, header) { notifier.show(message, header) }
        function onInfoReported(message, header)  { toast.show(message, header, "info") }
        function onDoneReported(message)          { toast.show(message, "", "done") }
        function onWarningReported(message, header, action) { root.showWarning(message, header, action) }
        function onShowReady(title) {
            toast.offerAction(qsTr("Ready: %1").arg(title), "", qsTr("Open"), () => root.showPage(MainWindow.Details))
        }
        function onNavigateRequested(page) {
            if (page === MainWindow.Player && Ui.miniHold) return
            root.gotoPage(page)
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

    Shortcut { sequences: root.keys.close; onActivated: root.close() }
    Shortcut {
        sequences: root.keys.reload
        enabled: Ui.page === MainWindow.Details && App.show.exists
        onActivated: App.reloadShow()
    }
    Shortcut { sequences: root.keys.quickSearch; enabled: !Ui.pipMode; onActivated: quickSearch.open = !quickSearch.open }
    Shortcut { sequences: root.keys.pageSearch;    onActivated: root.gotoPage(MainWindow.Explore) }
    Shortcut { sequences: root.keys.pageInfo;      onActivated: root.gotoPage(MainWindow.Details) }
    Shortcut { sequences: root.keys.pageLibrary;   onActivated: root.gotoPage(MainWindow.Library) }
    Shortcut { sequences: root.keys.pagePlayer;    onActivated: root.gotoPage(MainWindow.Player) }
    Shortcut { sequences: root.keys.pageDownloads; onActivated: root.gotoPage(MainWindow.Downloads) }
    Shortcut { sequences: root.keys.pageLogs;      onActivated: root.gotoPage(MainWindow.Logs) }
    Shortcut { sequences: root.keys.pageHistory;   onActivated: root.gotoPage(MainWindow.History) }
    Shortcut { sequences: root.keys.pageSettings;  onActivated: root.gotoPage(MainWindow.Settings) }

    Shortcut {
        sequences: root.keys.bossKey
        onActivated: {
            root.pipWasFullscreen = false
            root.pipWasMaximised = false
            if (Ui.pipMode) root.togglePip()
            if (Ui.fullscreen) root.toggleFullscreen()
            if (Ui.maximised) root.toggleMaximised()
            bossScreen.visible = true
            root.lower()
            root.showMinimized()
            if (Ui.mpv) Ui.mpv.pause()
        }
    }
    Shortcut {
        sequences: root.keys.bossScreen
        onActivated: bossScreen.visible = !bossScreen.visible
    }
}
