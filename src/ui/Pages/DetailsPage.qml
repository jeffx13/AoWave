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
    property bool downloadsOpen: false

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
        const marked = App.show.markRange(first, last, watched, season)
        if (marked.length === 0) return
        App.library.markEpisodes(link, marked, watched ? 1 : 0)
        Ui.offerUndo(season > 0 ? (watched ? qsTr("Marked season %1 watched.") : qsTr("Marked season %1 unwatched.")).arg(season)
                     : watched ? (marked.length === 1 ? qsTr("Marked 1 episode watched.")
                                                      : qsTr("Marked %1 episodes watched.").arg(marked.length))
                     : first === last ? qsTr("Marked 1 episode unwatched.") : qsTr("Marked all episodes unwatched."),
                     () => {
                         const open = App.show.link === link
                         const groups = open ? App.show.restoreWatchState(before) : infoPage.progressGroups(before, marked)
                         for (const group of groups)
                             App.library.markEpisodes(link, group.rows, group.progress)
                         // restoreWatchState moves an open show's pointer back
                         if (!open)
                             App.library.updateProgress(link, before.current, Number(before.progress[before.current] ?? 0))
                     },
                     () => App.pushMarked(link))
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

    function airedSince(dates) {
        const d = (dates ?? "").trim()
        const open = d.match(/^(.*\S)\s+to\s+\?$/)
        return open ? qsTr("Since %1").arg(open[1]) : d
    }

    onVisibleChanged: if (visible) App.show.episodes.refreshProgress()

    property int downloadRevision: 0
    Connections {
        target: App.downloads
        function onRowsInserted() { infoPage.downloadRevision++ }
        function onRowsRemoved() { infoPage.downloadRevision++ }
        function onFinishedChanged() { infoPage.downloadRevision++ }
    }
    Connections {
        target: App.settings
        function onDownloadDirChanged() { infoPage.downloadRevision++ }
    }

    function openMigrate() { infoMigrateDialog.openForLink(App.show.link) }

    property string shownLink: ""
    Connections {
        target: App.show
        function onShowChanged() {
            libraryComboBox.rebuildModel()
            if (App.show.link === infoPage.shownLink) return
            infoPage.shownLink = App.show.link
            epFilterField.text = ""
            synopsis.expanded = false
            infoFlickable.contentY = 0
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
                placeholderText: qsTr("Filter episodes…")
                color: Theme.textPrimary
                placeholderTextColor: Theme.textMuted
                fontSize: Theme.bodySize
                onTextChanged: App.show.episodes.filterText = text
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
                    readonly property bool early: availableAt > Ui.now / 1000
                    readonly property int downloadState: infoPage.downloadRevision >= 0
                                                         ? App.episodeDownloadState(infoPage.correctIndex(index)) : 0
                    // at large text a thumbnail would leave the title a character or two
                    readonly property bool pictured: thumbnail !== "" && episodeListView.width >= Ui.sp(300)
                    readonly property bool numbered: episodeNumber >= 0
                    readonly property string numberText: Math.floor(episodeNumber) === episodeNumber
                                                         ? Math.floor(episodeNumber).toString() : episodeNumber.toFixed(1)
                    // a variety episode named only by its date shows its day
                    readonly property string boxText: numbered ? numberText
                                                      : titled && !extra && airedAt > 0 ? Qt.formatDate(new Date(airedAt * 1000), "d") : ""
                    property bool isCurrent: episodeListView.lastWatchedIndex === index
                    readonly property bool hovered: rowHover.hovered
                    // an extra counts as watched only by its own progress
                    readonly property bool watched: !extra && infoPage.correctIndex(index) < App.show.continueIndex
                                                    || progress >= App.settings.watchedPercent / 100
                    readonly property bool started: progress > 0 && !watched

                    width: episodeListView.width - Ui.sp(Theme.scrollbarGutter)
                    height: ep.pictured ? Ui.sp(66) : Ui.sp(60)
                    radius: 10
                    color: isCurrent ? Qt.alpha(Theme.accent, 0.14) : (hovered ? Qt.alpha(Theme.accent, 0.08) : "transparent")
                    border.color: isCurrent ? Qt.alpha(Theme.accent, 0.35) : "transparent"
                    border.width: isCurrent ? 1 : 0
                    Behavior on color { ColorAnimation { duration: Theme.dur(80) } }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [ep.numbered ? ep.numberText : "", epTitle.text,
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
                            else App.playFromEpisodeList(ci, false)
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
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            MarqueeText {
                                id: epTitle
                                Layout.fillWidth: true
                                Layout.preferredHeight: implicitHeight
                                horizontalAlignment: Text.AlignLeft
                                text: ep.title.trim().length > 0 ? ep.title.trim()
                                      : ep.numbered ? qsTr("Episode %1").arg(ep.numberText)
                                      : ep.preview ? qsTr("Trailer") : qsTr("Extra")
                                fontSize: Theme.bodySize
                                fontWeight: Font.DemiBold
                                color: ep.isCurrent ? Theme.textAccent : ep.watched ? Theme.textMuted : Theme.textPrimary
                                spacing: 30
                                marqueeSpeed: 50
                                alwaysScroll: false
                                active: ep.isCurrent || ep.hovered
                            }

                            RowLayout {
                                id: epMeta
                                readonly property string aired: [ep.extra ? qsTr("Extra") : "",
                                                                 ep.airedAt > 0 ? Qt.formatDate(new Date(ep.airedAt * 1000), "d MMM yyyy") : ""]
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
                                                       Qt.formatDateTime(new Date(ep.availableAt * 1000), "ddd d MMM, hh:mm"))
                                        : ep.watched ? qsTr("Watched")
                                        : ep.started && epMeta.aired === "" ? qsTr("%1% watched").arg(epMeta.percent)
                                        : ep.started && !ep.pictured ? epMeta.aired + "  \u00b7  " + epMeta.percent + "%"
                                        : epMeta.aired
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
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
                               : ep.downloadState === 1 ? qsTr("Queued") : qsTr("Download")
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
                            visible: label.length > 0
                            iconName: "star"
                            label: infoPage.knownScore(infoPage.currentShow.rating)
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
                            label: infoPage.currentShow.updateTime ?? ""
                        }
                    }

                    // wraps rather than running off the page at large text
                    Flow {
                        id: actionRow
                        // the buttons fill what the icons leave, Continue first, a pixel short so rounding wraps no icon
                        readonly property real buttonRoom: width - spacing - 1
                            - [migrateButton, openButton, downloadButton].filter(b => b.visible).length * (Ui.controlHeight + spacing)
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
                                RowLayout {
                                    anchors.fill: parent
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
                                    const rows = App.library.remove(infoPage.currentShow.link)
                                    if (rows.length > 0)
                                        Ui.offerUndo(qsTr("Removed “%1” from the library.").arg(rows[0].title),
                                                     () => App.library.restoreRows("shows", rows))
                                } else {
                                    let t = index - 1
                                    if (t !== lt) Ui.addToLibrary(-1, t)
                                }
                                rebuildModel()
                            }

                            model: ListModel { id: libraryTypeModel }
                        }

                        IconButton {
                            id: migrateButton
                            size: "large"
                            visible: libraryComboBox.libraryType !== -1
                            iconName: "server"
                            tip: qsTr("Migrate provider")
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

                        IconButton {
                            id: downloadButton
                            size: "large"
                            visible: episodeListView.count > 0
                            iconName: "download"
                            active: infoPage.downloadsOpen
                            tip: infoPage.downloadsOpen ? qsTr("Hide download options") : qsTr("Download episodes")
                            onClicked: infoPage.downloadsOpen = !infoPage.downloadsOpen
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 6
                        visible: App.show.watchedCount > 0 || nextEpisode.visible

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
                            property real now: Date.now()
                            readonly property real due: App.show.nextEpisodeAt ? App.show.nextEpisodeAt.getTime() : NaN
                            visible: due > now
                            text: {
                                const minutes = Math.floor((due - now) / 60000)
                                const d = Math.floor(minutes / 1440)
                                const h = Math.floor(minutes % 1440 / 60)
                                const m = minutes % 60
                                const left = d > 0 ? qsTr("%1d %2h").arg(d).arg(h)
                                           : h > 0 ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1m").arg(m)
                                return qsTr("Next episode in %1 · %2").arg(left)
                                    .arg(Qt.formatDateTime(App.show.nextEpisodeAt, "ddd d MMM, HH:mm"))
                            }
                            color: Theme.textAccent
                            font.pixelSize: Ui.sp(Theme.bodySize)
                            Timer {
                                interval: 60000
                                repeat: true
                                running: nextEpisode.visible
                                triggeredOnStart: true
                                onTriggered: nextEpisode.now = Date.now()
                            }
                        }
                    }

                    Row {
                        id: linksRow
                        spacing: 8

                        property int linkRev: 0
                        function exact(service, page) {
                            void linksRow.linkRev
                            const show = infoPage.currentShow
                            if (service === "AniList" && show.provider && show.provider.name === "Miruro")
                                return page + show.link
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

            RowLayout {
                visible: infoPage.downloadsOpen && episodeListView.count > 0
                Layout.fillWidth: true
                spacing: 8

                AppIcon {
                    name: "download"
                    size: 18
                    color: Theme.textMuted
                }

                AppComboBox {
                    id: downloadQuality
                    // starts at Maximum quality and sets only the downloads started on this page
                    readonly property int maxHeight: Ui.qualityHeights[currentIndex] ?? -1
                    model: Ui.qualityHeights.map(Ui.qualityName)
                    currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                    Layout.preferredHeight: Ui.sp(32)
                }

                RowLayout {
                    id: downloadNext
                    // 0: all that remain
                    property int count: Number(App.settings.value("download/nextCount", 3))
                    readonly property var rows: App.show.episodes.episodeRows(
                        Math.max(App.show.continueIndex, App.show.episodes.seasonFirst), App.show.episodes.seasonLast, count)
                    visible: App.show.continueIndex >= 0 && rows.length > 0 && App.show.watchedCount < App.show.episodeCount
                    spacing: 2

                    function pick(n) {
                        count = n
                        App.settings.setValue("download/nextCount", n)
                    }

                    AppButton {
                        secondary: true
                        text: downloadNext.rows.length > 1 ? qsTr("Next %1 unwatched").arg(downloadNext.rows.length)
                                                           : qsTr("Next unwatched")
                        compact: true
                        onClicked: App.downloadEpisodes(downloadNext.rows, downloadQuality.maxHeight)
                    }
                    IconButton {
                        iconName: "chevron-down"
                        tip: qsTr("Choose how many")
                        onClicked: nextCountMenu.popup(this, 0, height + 4)
                    }

                    AppMenu {
                        id: nextCountMenu
                        modal: true
                        Action {
                            text: qsTr("Next unwatched")
                            checkable: true
                            checked: downloadNext.count === 1
                            onTriggered: downloadNext.pick(1)
                        }
                        Action {
                            text: qsTr("Next %1 unwatched").arg(3)
                            checkable: true
                            checked: downloadNext.count === 3
                            onTriggered: downloadNext.pick(3)
                        }
                        Action {
                            text: qsTr("Next %1 unwatched").arg(5)
                            checkable: true
                            checked: downloadNext.count === 5
                            onTriggered: downloadNext.pick(5)
                        }
                        Action {
                            text: qsTr("Next %1 unwatched").arg(10)
                            checkable: true
                            checked: downloadNext.count === 10
                            onTriggered: downloadNext.pick(10)
                        }
                        Action {
                            text: qsTr("All remaining")
                            checkable: true
                            checked: downloadNext.count <= 0
                            onTriggered: downloadNext.pick(0)
                        }
                    }
                }

                Item { Layout.fillWidth: true }
            }

            RowLayout {
                id: downloadRange
                visible: infoPage.downloadsOpen && episodeListView.count > 0
                Layout.fillWidth: true
                Layout.leftMargin: 26
                spacing: 8

                property string rangeFor: ""
                function resetRange() {
                    const episodes = App.show.episodes
                    const key = [App.show.link, App.show.continueIndex, episodes.season, episodes.seasonLast].join("/")
                    if (key === rangeFor) return
                    rangeFor = key
                    const first = Math.max(episodes.seasonFirst, 0)
                    const last = Math.min(episodes.seasonLast + 1, endSpinBox.to) - 1
                    endSpinBox.value = last + 1
                    startSpinBox.value = Math.min(Math.max(App.show.continueIndex, first), last) + 1
                }
                Connections {
                    target: App.show
                    function onShowChanged() { Qt.callLater(downloadRange.resetRange) }
                    function onLastWatchedIndexChanged() { Qt.callLater(downloadRange.resetRange) }
                }
                Connections {
                    target: App.show.episodes
                    function onRangeChanged() { Qt.callLater(downloadRange.resetRange) }
                }
                Component.onCompleted: resetRange()

                // values are list positions + 1; the boxes show the rows' own episode numbers, except in a variety
                // list, whose issue numbers repeat: there they count rows, and a hint names each end's episode
                readonly property bool byNumber: !App.show.episodes.titled
                                                 && (App.show.episodes.season !== 0 || App.show.episodes.seasons.length === 0)
                function label(value) {
                    const n = byNumber ? App.show.episodes.episodeNumber(value - 1) : -1
                    return n < 0 ? String(value) : Math.floor(n) === n ? String(n) : n.toFixed(1)
                }
                function valueOf(text, fallback) {
                    const n = Number(text)
                    if (!byNumber) return Number.isInteger(n) && n > 0 ? n : fallback
                    for (let i = Math.max(App.show.episodes.seasonFirst, 0); i <= App.show.episodes.seasonLast; ++i)
                        if (App.show.episodes.episodeNumber(i) === n) return i + 1
                    return fallback
                }

                AppSpinBox {
                    id: startSpinBox
                    Layout.preferredWidth: 110
                    from: Math.max(1, App.show.episodes.seasonFirst + 1)
                    to: Math.max(from, App.show.episodes.seasonLast + 1)
                    textFromValue: (value, locale) => downloadRange.label(value)
                    valueFromText: (text, locale) => downloadRange.valueOf(text, startSpinBox.value)
                    validator: RegularExpressionValidator { regularExpression: /\d{0,4}(\.\d?)?/ }
                    Accessible.description: startHint.text
                    onValueModified: {
                        if (value > endSpinBox.value)
                            endSpinBox.value = value
                    }
                }
                Text {
                    id: startHint
                    visible: App.show.episodes.titled
                    Layout.maximumWidth: Ui.sp(140)
                    text: visible ? App.show.episodes.episodeLabel(startSpinBox.value - 1) : ""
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
                    Layout.preferredWidth: 110
                    from: startSpinBox.from
                    to: startSpinBox.to
                    textFromValue: (value, locale) => downloadRange.label(value)
                    valueFromText: (text, locale) => downloadRange.valueOf(text, endSpinBox.value)
                    validator: startSpinBox.validator
                    Accessible.description: endHint.text
                    onValueModified: {
                        if (value < startSpinBox.value)
                            startSpinBox.value = value
                    }
                }
                Text {
                    id: endHint
                    visible: App.show.episodes.titled
                    Layout.maximumWidth: Ui.sp(140)
                    text: visible ? App.show.episodes.episodeLabel(endSpinBox.value - 1) : ""
                    color: Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.captionSize)
                    elide: Text.ElideRight
                }

                AppButton {
                    text: qsTr("Download")
                    compact: true
                    onClicked: App.downloadCurrentShow(startSpinBox.value - 1, endSpinBox.value - 1, downloadQuality.maxHeight)
                }

                Item { Layout.fillWidth: true }
            }

            Flow {
                visible: (infoPage.currentShow.genresString ?? "").length > 0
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
                                   ? Ui.genreOption(App.providers.filterOptions.genre, modelData) : null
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
                        }
                    }

                    LinkText {
                        visible: synopsis.clipped
                        Layout.alignment: Qt.AlignRight
                        Layout.rightMargin: descCol.width - synopsis.width
                        text: synopsis.expanded ? qsTr("Less") : qsTr("More")
                        color: hovered ? Theme.textPrimary : Theme.textAccent
                        font.weight: Font.DemiBold
                        onClicked: synopsis.expanded = !synopsis.expanded
                    }
                }
            }

            TrackerPanel {
                Layout.maximumWidth: infoPage.contentMax
                showLink: infoPage.currentShow.link
                showTitle: infoPage.currentShow.title
                provider: infoPage.currentShow.provider ? infoPage.currentShow.provider.name : ""
                watched: App.show.watchedCount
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

    Keys.enabled: true
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Space)
            App.continueWatching()
        else if (event.key === Qt.Key_Escape)
            infoPage.forceActiveFocus()
    }

    MigrateDialog { id: infoMigrateDialog }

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
        TextMenu.Separator { shown: episodeMenu.pageUrl !== "" }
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

        function searchWeb() { Qt.openUrlExternally("https://www.google.com/search?q=" + encodeURIComponent(showTitle)) }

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
        Action { text: qsTr("Search for this title"); icon.name: "search"; onTriggered: Ui.searchProviders(titleMenu.showTitle) }
        Action { text: qsTr("Search the web"); icon.name: "globe"; onTriggered: titleMenu.searchWeb() }
        TextMenu.Separator {}
        Action { text: qsTr("Check for new episodes"); icon.name: "refresh-cw"; onTriggered: App.reloadShow() }
    }

    Component.onCompleted: {
        shownLink = App.show.link
        infoPage.forceActiveFocus()
    }
}
