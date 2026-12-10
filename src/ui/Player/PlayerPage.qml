pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import App

Item {
    id: mpvPage
    focus: true
    property bool  isDoubleSpeed: false

    property real sbAnim: playlistBar.shown ? 1 : 0
    Behavior on sbAnim { NumberAnimation { duration: Theme.dur(320); easing.type: Easing.OutCubic } }

    // the sidebar's width as dragged by its edge, kept; 0 is the default share of the page
    property real sidebarSaved: Number(App.settings.value("player/sidebarWidth", 0)) || 0
    readonly property real sidebarLeast: Ui.sp(340)
    readonly property real sidebarFull: compact ? 0 : Math.round(Math.min(width / 2, Math.max(sidebarLeast, sidebarSaved > 0 ? sidebarSaved : width * 0.27)))
    // the sidebar keeps its width and slides in, so its rows are not laid out again on every frame
    readonly property real sidebarW: Math.round(sidebarFull * sbAnim)

    property bool compact: false
    readonly property bool canPrevious: controlBar.canPrevious
    readonly property bool controlsShown: controlBar.visible || controlBar.idle || waits
    // counts hidden controls, or a button would leave the pointer as they come and go
    readonly property real aboveControls: compact ? Ui.sp(24) : controlBar.height - Ui.sp(26)
    function peek() { mpv.peek() }
    readonly property bool canNext: controlBar.canNext
    // Up next stands, over what picture-in-picture would draw there
    readonly property bool asksNext: nextCountdown.visible
    // the episode on its way, or repeated steps would jump blindly
    readonly property string coming: episodeLine(App.playlist.asked)
    onCompactChanged: if (compact) endBoost()
    property bool onPlayer: false
    // nobody sees the picture
    property bool away: false
    // the page that came lies over this one
    property bool covered: true
    Component.onCompleted: covered = away
    // the bar goes too, or the tip of a button under the pointer would stay over the next page
    onAwayChanged: if (!away) mpv.resting = covered = false; else controlBar.shown = false
    Timer { interval: 500; running: mpvPage.away; onTriggered: mpvPage.covered = true }
    // an episode asked for waits here from the click to its first picture, or says why it did not come
    property var asked: ({})
    property string failure: ""
    property bool begun: App.launchedToPlay
    Connections {
        target: App
        function onLaunchOpened() { if (!mpvPage.requested && !mpvPage.opening) mpvPage.begun = false }
    }
    readonly property bool requested: App.playlist.isPlayRequested
    onRequestedChanged: {
        if (requested) failure = ""
        begun = requested || opening
    }
    readonly property bool opening: App.playlist.isLoading || mpv.isLoading
    onOpeningChanged: {
        // a step to another episode is no request, and leaves the refusal behind too
        if (opening) failure = ""
        else if (!requested) begun = false
    }
    // one that comes while no picture stands waits here too, as after a file that did not open
    readonly property bool waits: begun || failure !== "" || opening && mpv.state === MpvPlayer.Stopped
    readonly property bool waitsHere: waits && !compact && !Ui.pipMode && !away
    // info is nowPlaying or asked
    function episodeLine(info) {
        return [info.season > 1 ? qsTr("Season %1").arg(info.season) : "", (info.number ?? -1) > -1 ? Ui.episodeOf(info.number, 0) : "",
                info.extra ? qsTr("Extra") : "", info.name ?? ""].filter(part => part !== "").join(", ")
    }
    // the playlist learns what it opens while it opens it
    function learn() { if (App.playlist.asked.title) asked = App.playlist.asked }
    Connections {
        target: App.playlist
        function onAskedChanged() { mpvPage.learn() }
        function onIsLoadingChanged() { mpvPage.learn() }
    }
    // the page it was asked for on, which Esc goes back to
    property bool called: false
    function dropWaiting() {
        failure = ""
        App.playlist.cancel()
    }
    function leaveWaiting() {
        const back = called
        dropWaiting()
        called = false
        if (back) Ui.goBack()
    }
    readonly property bool cardFits: !away && !compact && !Ui.pipMode
    onCardFitsChanged: if (!cardFits) mpv.subtitles.lookup.close()
    // a glance at another page leaves the shaders loaded
    Timer { interval: 2000; running: mpvPage.away && mpv.state === MpvPlayer.Playing; onTriggered: mpv.resting = true }
    // what picture-in-picture's own controls take of the bottom
    property real pipControls: 0

    MpvPlayer {
        id: mpv
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: mpvPage.width - mpvPage.sidebarW
        onPlayNext: {
            if (nextCountdown.cancelled || App.playlist.isOpening()) return
            if (App.settings.afterEpisode === 0) {
                mpvPage.step(1)
                return
            }
            const next = App.playlist.nextItemName()
            if (next === "") return
            mpv.pause()
            nextCountdown.ended = true
            if (App.settings.afterEpisode !== 1) return
            if (mpvPage.compact) mpv.showText(qsTr("Up next: %1").arg(next), "skip-forward")
            else if (mpvPage.away) Ui.offerAction(qsTr("Up next: %1").arg(next), qsTr("Play now"), nextCountdown.playNow, "upNext")
        }

        // the video a failed one was to replace went on
        onMpvStateChanged: if (mpv.state === MpvPlayer.Playing) mpvPage.failure = ""

        Component.onCompleted: {
            Ui.mpv = mpv
            mpv.applyPicture()
            // what is set on the Skip page before the first play is kept too
            App.skipTimes.ensureConnections()
        }

        function copyVideoLink() {
            let url = mpv.currentVideoUrl().toString()
            if (url.startsWith("file:")) url = Ui.nativePath(Ui.localPath(url))
            if (url === "") return
            App.copyToClipboard(url, false)
            mpv.showText(qsTr("Copied %1").arg(url), "link")
        }

        function peek(time) {
            controlBar.shown = true
            inactivityTimer.interval = time || 2000
            inactivityTimer.restart()
        }

        DropArea {
            anchors.fill: parent
            onEntered: (drag) => drag.accept(Qt.LinkAction)
            onDropped: (drop) => {
                App.playlist.openDropped(drop.urls, controlBar.idle)
            }
        }

        MouseArea {
            id: mouseArea
            property bool  doubleClicking: false
            property real  clickToggledAt: 0
            property bool  closedPopup: false

            anchors {
                top: mpv.top
                // the shade over the controls leaves the picture its clicks
                bottom: controlBar.visible ? controlBar.top : mpv.bottom
                bottomMargin: controlBar.visible ? -controlBar.clear : 0
                left: mpv.left; right: mpv.right
            }
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Ui.pipMode || controlBar.visible || mpvPage.waits || mpv.state === MpvPlayer.Stopped
                         || playerPanel.up || controlBar.trackList?.visible === true || contextMenu.up ? Qt.ArrowCursor : Qt.BlankCursor

            onPressed: {
                // the press that closed the track list only does that, and a double click on a track is one choice
                closedPopup = mpv.subtitles.lookup.open || Date.now() - (controlBar.trackList?.closedAt ?? 0) < 100
                              || Date.now() - (controlBar.trackList?.pickedAt ?? 0) < Application.styleHints.mouseDoubleClickInterval
                mpv.subtitles.lookup.close()
                mpvPage.forceActiveFocus()
                mpv.peek()
            }
            onDoubleClicked: (mouse) => {
                if (mouse.button !== Qt.LeftButton || closedPopup) return
                // a slow double-click comes after its first click played or paused, which it puts back
                if (!clickToggle.running && Date.now() - clickToggledAt < Application.styleHints.mouseDoubleClickInterval)
                    mpvPage.playPause()
                clickToggle.stop()
                doubleClicking = true
                if (Ui.pipMode) Ui.togglePip()
                else Ui.toggleFullscreen()
            }
            onClicked: (mouse) => { if (mouse.button === Qt.RightButton) contextMenu.made().popup() }
            onPositionChanged: mpv.peek()
            onWheel: (wheel) => mpvPage.wheelVolume(wheel.angleDelta.y)
            onReleased: (mouse) => {
                const afterDoubleClick = doubleClicking
                doubleClicking = false
                if (playerPanel.kept?.opened && mouse.button === Qt.LeftButton) {
                    playerPanel.kept.close()
                    return
                }
                if (mouse.button === Qt.LeftButton && !afterDoubleClick && !closedPopup && !Ui.pipMode) clickToggle.restart()
            }

            // a double-click toggles fullscreen only, so the single click waits to see if one follows
            Timer {
                id: clickToggle
                interval: Math.min(Application.styleHints.mouseDoubleClickInterval, 250)
                onTriggered: {
                    mouseArea.clickToggledAt = Date.now()
                    mpvPage.playPause()
                }
            }

            readonly property bool busy: pressed || controlBar.hovered || wordCard.visible || contextMenu.up
            onBusyChanged: if (!busy) mpv.peek()
            Timer {
                id: inactivityTimer
                interval: 2000
                onTriggered: if (mpv.visible && !mouseArea.busy) controlBar.shown = false
            }
        }

        SubtitleLayer {
            id: subtitleLayer
            anchors.fill: parent
            // hidden while an episode loads, as these lines belong to the one before
            opacity: 1 - waitingRoom.opacity
            subtitles: mpv.subtitles
            firstOnly: mpvPage.compact || Ui.pipMode
            // a hidden control bar counts beside an open panel, or the lines change sides with it
            readonly property real covered: Ui.pipMode ? mpvPage.pipControls : controlBar.visible || playerPanel.up ? controlBar.height : 0
            lift: covered
            Behavior on lift { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
            panelTop: playerPanel.up ? playerPanel.kept.y : controlBar.trackList?.top ?? 0
            panelBottom: playerPanel.up ? playerPanel.kept.y + playerPanel.kept.height : height
            panelLeft: playerPanel.up ? playerPanel.kept.x : controlBar.trackList?.left ?? 0
            panelRight: playerPanel.up ? playerPanel.kept.x + playerPanel.kept.width : width
            pictureAspect: mpv.frame.fit === "whole" ? mpv.videoAspect : 0
            pictureZoom: mpv.frame.zoom / 100
            // lifts what mpv draws itself too, which cannot step aside
            readonly property bool midCovered: !playerPanel.up || (panelLeft < width / 2 && panelRight > width / 2)
            readonly property int mpvLift: mpv.height <= 0 ? 0
                : Math.ceil((midCovered && panelTop > mpv.height * 0.12 ? mpv.height - panelTop : covered) * 100 / mpv.height)
            onMpvLiftChanged: mpv.setSubLift(mpvLift)
            awake: controlBar.visible && !playerPanel.up && controlBar.trackList?.visible !== true
            litColor: Theme.onOverlayAccent
            onMoved: mpv.peek()
            onPicked: (text, at, slot) => { if (Date.now() - (controlBar.trackList?.closedAt ?? 0) > 300) mpv.subtitles.lookUp(text, at, slot) }
        }

        WordCard {
            id: wordCard
            Place.over: true
            readonly property rect word: subtitleLayer.asked
            readonly property real gap: Ui.sp(10)
            readonly property bool under: word.height > 0 && word.y + word.height / 2 < parent.height / 2
            readonly property real foot: word.height > 0 ? word.y : parent.height - controlBar.height
            player: mpv
            z: controlBar.z + 2
            visible: mpv.subtitles.lookup.open && !mpv.subtitles.lookup.inList
            width: Math.min(implicitWidth, parent.width - gap * 2)
            height: implicitHeight
            maximumHeight: under ? parent.height - controlBar.height - word.y - word.height - gap * 2 : foot - gap * 2
            x: Math.round(Math.max(gap, Math.min(parent.width - width - gap, (word.height > 0 ? word.x + word.width / 2 : parent.width / 2) - width / 2)))
            y: Math.round(under ? word.y + word.height + gap : foot - gap - height)
            // the control bar goes again
            onVisibleChanged: if (!visible) mpv.peek()
        }
        Connections {
            target: controlBar.trackList
            function onAboutToShow() { mpv.subtitles.lookup.close() }
        }

        EmptyState {
            Place.over: true
            anchors.fill: parent
            visible: mpv.state === MpvPlayer.Stopped && !mpv.isLoading && !App.playlist.isLoading && !mpvPage.covered && !mpvPage.waits
            scene: "player"
            title: qsTr("Nothing playing")
            readonly property var playKeys: App.shortcuts.bindings.playPause ?? []
            readonly property bool canResume: App.playlist.canResumeStopped
            hint: canResume ? (playKeys.length > 0 ? qsTr("Press %1 to resume where you stopped.").arg(playKeys[0])
                                                   : qsTr("Resume where you stopped."))
                            : qsTr("Pick an episode from a show, or open a file or folder.")
            actionText: canResume ? qsTr("Resume") : qsTr("Open file")
            actionIcon: canResume ? "play" : "folder-open"
            actionTip: canResume ? "" : Ui.tipWithKey(qsTr("Open file"), "openFile")
            otherText: canResume ? "" : qsTr("Open folder")
            otherTip: Ui.tipWithKey(qsTr("Open folder"), "openFolder")
            onActionTriggered: canResume ? App.playlist.resumeStopped() : fileDialog.open()
            onOtherTriggered: folderDialog.open()
        }

        Item {
            id: waitingRoom
            anchors.fill: parent
            visible: opacity > 0.001
            opacity: 0
            states: State { when: mpvPage.waitsHere; PropertyChanges { waitingRoom.opacity: 1 } }
            // one that opens at once shows none of it
            transitions: [
                Transition { to: "*"; SequentialAnimation { PauseAnimation { duration: Theme.dur(mpvPage.failure !== "" ? 0 : 160) } NumberAnimation { property: "opacity"; duration: Theme.dur(180) } } },
                Transition { to: ""; NumberAnimation { property: "opacity"; duration: Theme.dur(160) } }
            ]
            Rectangle { anchors.fill: parent; color: "black"; opacity: mpv.state === MpvPlayer.Stopped ? 1 : 0.82 }
            Waiting {
                id: arrival
                readonly property var asked: mpvPage.asked
                visible: !playerPanel.kept?.opened
                anchors { left: parent.left; right: parent.right; leftMargin: Ui.sp(40); rightMargin: Ui.sp(40); verticalCenter: parent.verticalCenter; verticalCenterOffset: -Ui.sp(20) }
                film: true
                tall: Math.max(0, Math.min(Ui.sp(260), waitingRoom.height - Ui.sp(330)))
                loading: mpvPage.waits && mpvPage.failure === ""
                failure: mpvPage.failure
                title: asked.title ?? ""
                sub: mpvPage.episodeLine(asked)
                cover: asked.cover || (asked.link ? App.library.savedEntry(asked.link).cover : "")
                doing: mpv.isLoading ? qsTr("Opening the video")
                       : (asked.servers ?? 0) > 0 ? (asked.servers === 1 ? qsTr("Trying its server") : qsTr("Trying %1 servers").arg(asked.servers))
                       : asked.provider ? qsTr("Asking %1").arg(asked.provider) : qsTr("Loading")
                onRetried: {
                    mpvPage.failure = ""
                    App.playlist.retry()
                }
                AppButton {
                    visible: arrival.failed && App.playlist.failedHasServers
                    secondary: true
                    iconName: "layers"
                    text: qsTr("Other servers")
                    onClicked: if (!playerPanel.kept?.opened || playerPanel.kept.activeTabId !== "servers") mpvPage.panel().toggle("servers")
                }
                AppButton {
                    secondary: true
                    iconName: "x"
                    text: arrival.failed ? qsTr("Close") : qsTr("Cancel")
                    onClicked: mpvPage.leaveWaiting()
                }
            }
        }
        // for loads in place, such as the next episode, another server or a stall
        AppSpinner {
            id: inPlace
            anchors.centerIn: parent
            visible: (App.playlist.isLoading || mpv.isLoading || mpv.buffering) && !mpvPage.compact && !Ui.pipMode
                     && Ui.page === MainWindow.Player && !mpvPage.waits
            running: visible
            width: Ui.sp(76)
            height: width
            color: Theme.onOverlayAccent
        }
        ComingName {
            anchors { horizontalCenter: inPlace.horizontalCenter; top: inPlace.bottom; topMargin: Ui.sp(10) }
            visible: inPlace.visible && text !== ""
            room: mpv.width - Ui.sp(40)
            text: mpvPage.coming
        }

        PopupBack {
            id: nextCountdown
            kind: "box"
            readonly property int remaining: mpv.nextIn
            readonly property bool autoplay: App.settings.afterEpisode === 0
            property bool ended: false
            readonly property bool due: autoplay ? remaining > 0 && remaining <= 10 : ended && App.settings.afterEpisode === 1
            // a playlist change can hand the countdown another episode
            property int rev: 0
            readonly property string nextName: due && rev >= 0 ? App.playlist.nextItemName() : ""
            property bool cancelled: false
            property int seenTime: 0
            property string upNextLink: ""
            onDueChanged: upNextLink = due ? App.playlist.nextItemLink() : ""
            Place.over: true
            readonly property bool slim: Ui.pipMode

            function playNow() {
                mpvPage.step(1)
            }

            visible: due && nextName !== "" && !cancelled && !mpvPage.compact
            anchors { right: parent.right; bottom: parent.bottom
                      rightMargin: slim ? Ui.sp(10) : Ui.sp(22)
                      // in a small window it comes down, clear of the window buttons
                      bottomMargin: slim ? Math.max(Ui.sp(14), Math.min(Ui.sp(48), mpv.height - height - Ui.sp(36)))
                                         : mpvPage.aboveControls + Ui.sp(Theme.look.signs) }
            width: countdownColumn.implicitWidth + Ui.sp(slim ? 24 : 36)
            height: countdownColumn.implicitHeight + Ui.sp(slim ? 18 : 28)

            function recheck() {
                ++rev
                if (due && App.playlist.nextItemLink() !== upNextLink) cancelled = true
            }

            property string armedFor: ""
            Connections {
                target: App.playlist
                function onCurrentItemChanged() {
                    const link = App.playlist.currentItemLink()
                    if (link === nextCountdown.armedFor) return
                    nextCountdown.armedFor = link
                    nextCountdown.cancelled = false
                    nextCountdown.seenTime = 0
                }
                function onRowsRemoved() { nextCountdown.recheck() }
                function onRowsInserted() { nextCountdown.recheck() }
                function onRowsMoved() { nextCountdown.recheck() }
            }

            Connections {
                target: mpv
                function onIsLoadingChanged() { if (mpv.isLoading) nextCountdown.ended = false }
                function onMpvStateChanged() { if (mpv.state === MpvPlayer.Playing) nextCountdown.ended = false }
                // a seek back re-arms a cancelled Up next
                function onTimeChanged() {
                    // a reload starts over at 0 and is no seek
                    if (mpv.isLoading) return
                    if (mpv.time < nextCountdown.seenTime - 1) nextCountdown.cancelled = nextCountdown.ended = false
                    nextCountdown.seenTime = mpv.time
                }
            }

            ColumnLayout {
                id: countdownColumn
                anchors.centerIn: parent
                spacing: Ui.sp(nextCountdown.slim ? 4 : 8)
                Text {
                    text: nextCountdown.autoplay ? qsTr("Up next in %1 s").arg(nextCountdown.remaining) : qsTr("Up next")
                    color: Theme.onOverlayDim
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                Text {
                    Layout.maximumWidth: nextCountdown.slim ? Math.max(0, mpv.width - Ui.sp(40)) : Ui.sp(360)
                    text: nextCountdown.nextName
                    color: Theme.onOverlay
                    font.pixelSize: Ui.tp(nextCountdown.slim ? Theme.captionSize : Theme.bodySize)
                    elide: Text.ElideRight
                }
                RowLayout {
                    spacing: Ui.sp(nextCountdown.slim ? 6 : 8)
                    AppButton { text: qsTr("Play now"); compact: nextCountdown.slim; onClicked: nextCountdown.playNow() }
                    AppButton {
                        text: qsTr("Cancel"); secondary: true; compact: nextCountdown.slim
                        onClicked: nextCountdown.cancelled = true
                    }
                }
            }
        }

        Later {
            id: playerPanel
            anchors.fill: parent
            PlayerPanel {
                id: settingsPanel
                player: mpv
                footRoom: controlBar.height
                onAboutToShow: mpv.subtitles.lookup.close()
                // the sidebar it took the place of, which comes back as it closes
                property bool listWaits: false
                onClosed: {
                    if (listWaits && !Ui.pipMode) playlistBar.shown = true
                    listWaits = false
                    // a page shown before the exit transition ends keeps its keys
                    if (mpvPage.enabled) mpvPage.forceActiveFocus()
                }
                onEditorReleased: mpvPage.forceActiveFocus()
                onKeyUnused: event => mpvPage.keyDown(event)
                onKeyLetGo: event => mpvPage.keyUp(event)

                function toggle(tabId) {
                    mpvPage.leavePip()
                    const target = tabId ? tabId : settingsPanel.activeTabId
                    if (settingsPanel.opened && settingsPanel.activeTabId === target) {
                        settingsPanel.close()
                    } else {
                        settingsPanel.activeTabId = target
                        if (!settingsPanel.opened) {
                            // pressed again while it still fades, the list is hidden already
                            settingsPanel.listWaits = settingsPanel.listWaits || playlistBar.shown
                            playlistBar.shown = false
                            settingsPanel.open()
                        }
                    }
                    mpvPage.forceActiveFocus()
                }
            }
        }

        ControlBar {
            id: controlBar
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
            z: mpv.z + 1
            player: mpv
            property bool shown: false
            // the panel is built as the controls come up, over several frames, so its button opens it at once
            onShownChanged: if (shown && !playerPanel.active) {
                playerPanel.asynchronous = true
                playerPanel.active = true
            }
            visible: shown && !mpvPage.compact && !Ui.pipMode && !mpvPage.waits
            height: implicitHeight
            // toasts clear the controls, buttons above them and two subtitle rows, shown or not, or jump
            Binding {
                target: Ui
                property: "toastLift"
                value: !mpvPage.onPlayer || Ui.pipMode || mpvPage.failure !== "" ? 0
                       : Math.max(controlBar.height + subtitleLayer.rows - Ui.sp(14), nextCountdown.visible ? mpv.height - nextCountdown.y : 0,
                                  openingPill.visible ? mpv.height - openingPill.y : 0, endingPill.visible ? mpv.height - endingPill.y : 0)
            }
            Binding { target: Ui; property: "toastAside"; value: mpvPage.onPlayer ? mpvPage.sidebarW : 0 }

            onPlaylistRequested: mpvPage.showPlaylist()
            onStepRequested: (offset) => mpvPage.step(offset, true)
            onPlayPauseRequested: mpvPage.playPause()
            onPanelRequested: (tab) => mpvPage.panel().toggle(tab)
            onOpenFileRequested: fileDialog.open()
            onVolumeWheeled: (delta) => mpvPage.wheelVolume(delta)
        }

        component SkipPill: AbstractButton {
            id: pill
            property string iconName: ""
            readonly property bool overlay: true
            readonly property bool slim: Ui.pipMode

            anchors {
                right: parent.right
                bottom: parent.bottom
                rightMargin: slim ? Ui.sp(10) : Ui.sp(22)
                bottomMargin: Ui.pipMode ? Ui.sp(48) : mpvPage.aboveControls + Ui.sp(Theme.look.signs)
            }
            focusPolicy: Qt.NoFocus
            hoverEnabled: true
            padding: 0
            leftPadding: Ui.sp(slim ? 11 : 17)
            rightPadding: leftPadding
            implicitWidth: Math.ceil(implicitContentWidth) + leftPadding + rightPadding
            implicitHeight: Ui.sp(slim ? 28 : 38)
            rotation: pillLook.skin?.tilt ?? 0
            Accessible.name: text

            background: Skinned { id: pillLook; part: "Skip"; control: pill }
            contentItem: Row {
                spacing: Ui.sp(7)
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: pill.iconName
                    size: Ui.sp(pill.slim ? 13 : 18)
                    color: pillLabel.color
                }
                Text {
                    id: pillLabel
                    anchors.verticalCenter: parent.verticalCenter
                    text: pill.text
                    color: pillLook.skin?.ink ?? Theme.onOverlay
                    font.pixelSize: Ui.tp(pill.slim ? Theme.captionSize : Theme.buttonSize)
                }
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }

        Item {
            anchors.fill: parent
            z: controlBar.z + 1

            SkipPill {
                id: openingPill
                text: qsTr("Skip opening")
                iconName: "fast-forward"
                readonly property real start: mpv.hasOP ? mpv.aniOPStart : mpv.skipOPStart
                readonly property real end: start + (mpv.hasOP ? mpv.aniOPLength : mpv.skipOPLength)
                // one skipped by itself plays when gone back into, so it needs the button again
                visible: (mpv.openingPassed || (mpv.hasOP && !App.settings.aniskipAuto)) && !mpvPage.compact
                         && mpv.time >= start && mpv.time < end
                onClicked: { mpv.seek(end); mpv.peek() }
            }

            SkipPill {
                id: endingPill
                text: qsTr("Next episode")
                iconName: "skip-forward"
                readonly property real length: mpv.hasED ? mpv.aniEDLength : mpv.skipED ? mpv.skipEDLength : 0
                readonly property bool inEnding: length > 0 && (nextCountdown.cancelled || (mpv.hasED && !App.settings.aniskipAuto))
                                                 && mpv.duration > 0 && mpv.time >= mpv.duration - length
                visible: (inEnding || nextCountdown.ended) && !mpvPage.compact && mpvPage.canNext && !nextCountdown.visible
                onClicked: mpvPage.step(1)
            }
        }

        Skinned {
            id: now
            Place.over: true
            readonly property string cover: playlistBar.showCover
            readonly property string title: card.info.title ?? ""
            readonly property string line: mpvPage.episodeLine(card.info)
            readonly property real most: Math.max(0, Math.min(Ui.sp(560), mpv.width - x * 2))
            readonly property bool shown: title !== "" && !card.small && mpv.state !== MpvPlayer.Stopped && !mpvPage.waits
                                          && (greeting.running || card.shown || controlBar.visible)
            x: Ui.sp(22)
            y: Ui.fullscreen ? Ui.sp(22) : Ui.barHeight + Ui.sp(10)
            z: controlBar.z + 1
            width: implicitWidth
            height: implicitHeight
            part: "Now"
            control: now
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
            Timer { id: greeting; interval: 4000 }
        }

        // the info card, shown on Tab and on Mark watched
        PopupBack {
            id: card
            Place.over: true
            readonly property bool small: mpvPage.compact || Ui.pipMode
            readonly property int pad: small ? Ui.sp(10) : Ui.sp(16)
            // a card left from the full player would cover the mini player's buttons
            onSmallChanged: if (small) hide()
            property bool shown: false
            property bool watched: false
            property var info: ({})
            property date clock: new Date()
            property bool introPending: false
            property string introKey: ""
            readonly property string episode: {
                const parts = card.watched ? [qsTr("Watched")] : []
                if (info.season > 1) parts.push(qsTr("Season %1").arg(info.season))
                if ((info.number ?? -1) > -1) parts.push(Ui.episodeOf(info.number, info.count))
                if (info.extra) parts.push(qsTr("Extra"))
                if (info.name && small) parts.push(info.name)
                if (info.aired > 0) parts.push(Ui.airDay(info.aired))
                return parts.join(" · ")
            }
            readonly property string source: {
                const parts = [info.provider, info.server].filter(part => !!part)
                if (mpv.videoHeight > 0) parts.push(mpv.videoHeight + "p")
                if (Math.abs(mpv.speed - 1) > 0.001) parts.push(Math.round(mpv.speed * 100) / 100 + "×")
                const id = App.settings.picture.upscaler || ""
                const upscaler = id !== "" ? mpv.upscalers.find(option => option.id === id) : undefined
                if (upscaler) parts.push(upscaler.name)
                return parts.join(" · ")
            }
            readonly property date endsAt: new Date(clock.getTime() + Math.max(0, mpv.duration - mpv.time) * 1000
                                                    / (mpv.speed * (mpvPage.isDoubleSpeed ? 2 : 1)))

            function show(watched) {
                info = App.playlist.nowPlaying()
                if (!info.title) return
                card.watched = watched
                clock = new Date()
                shown = true
                cardHold.restart()
            }
            function hide() {
                shown = false
                cardHold.stop()
            }
            // once per episode, so a reload or a server switch does not bring it back
            function intro() {
                if (!introPending || mpv.state !== MpvPlayer.Playing) return
                introPending = false
                info = App.playlist.nowPlaying()
                const key = [info.title, info.number, info.name].join("\n")
                if (key === introKey) return
                introKey = key
                if (!small) greeting.restart()
            }

            kind: "box"
            x: small ? Ui.sp(10) : now.x
            // clears PipOverlay's hover title, two lines in a taller window
            y: !small ? now.y + now.height + Ui.sp(8) : Ui.pipMode && mpvPage.height > Ui.sp(180) ? Ui.sp(54) : Ui.sp(40)
            z: controlBar.z + 1
            width: Math.min(small ? Ui.sp(300) : Math.max(now.width, Ui.sp(400)), Math.max(0, mpv.width - x * 2))
            height: cardColumn.implicitHeight + pad * 2
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }

            Timer { id: cardHold; interval: 4000; onTriggered: card.shown = false }
            Timer { interval: 1000; repeat: true; running: card.visible; onTriggered: card.clock = new Date() }
            Connections {
                target: App.playlist
                function onCurrentItemChanged() { card.info = App.playlist.nowPlaying() }
            }
            Connections {
                target: mpv
                function onFileLoaded() {
                    card.introPending = true
                    // the playlist moves to the new episode in its own fileLoaded handler
                    Qt.callLater(card.intro)
                }
                function onMpvStateChanged() {
                    if (mpv.state === MpvPlayer.Stopped) card.hide()
                    else card.intro()
                }
            }

            ColumnLayout {
                id: cardColumn
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.pad }
                spacing: Ui.sp(card.small ? 3 : 6)
                Text {
                    Layout.fillWidth: true
                    visible: card.small
                    text: card.info.title ?? ""
                    textFormat: Text.PlainText
                    color: Theme.onOverlay
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Ui.sp(6)
                    AppIcon {
                        visible: card.watched
                        name: "check"
                        size: Ui.sp(card.small ? 12 : 16)
                        color: Theme.onOverlayAccent
                    }
                    Text {
                        Layout.fillWidth: true
                        text: card.episode
                        textFormat: Text.PlainText
                        color: Theme.onOverlayMuted
                        font.pixelSize: Ui.tp(card.small ? Theme.captionSize : Theme.bodySize)
                        elide: Text.ElideRight
                    }
                    Text {
                        text: Ui.clockText(card.clock)
                        color: Theme.onOverlayMuted
                        font.pixelSize: Ui.tp(card.small ? Theme.captionSize : Theme.bodySize)
                    }
                }
                ProgressLine {
                    Layout.fillWidth: true
                    visible: mpv.duration > 0
                    progress: mpv.duration > 0 ? mpv.time / mpv.duration : 0
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: mpv.duration > 0
                    TimeCode {
                        text: Ui.timeText(mpv.time) + " / " + Ui.timeText(mpv.duration)
                        color: Theme.onOverlay
                        pixelSize: Ui.tp(card.small ? Theme.captionSize : Theme.bodySize)
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: qsTr("Ends at %1").arg(Ui.clockText(card.endsAt))
                        color: Theme.onOverlayMuted
                        font.pixelSize: Ui.tp(card.small ? Theme.captionSize : Theme.bodySize)
                    }
                }
                Repeater {
                    model: card.small ? [] : [card.source, card.info.path ?? ""].filter(line => line !== "")
                    Text {
                        required property string modelData
                        Layout.fillWidth: true
                        text: modelData
                        textFormat: Text.PlainText
                        color: Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                }
            }
        }

        PopupBack {
            id: osd
            Place.over: true
            readonly property bool small: card.small
            readonly property int pad: small ? Ui.sp(10) : Ui.sp(16)
            readonly property int vpad: small ? Ui.sp(6) : Ui.sp(11)
            property string icon: ""
            property real level: -1
            readonly property real iconSpace: icon !== "" ? osdIcon.width + Ui.sp(8) : 0
            readonly property real barSpace: level >= 0 ? Ui.sp(10) : 0
            // below the cards, which may push it down but never pull it up while it shows
            readonly property real under: card.visible ? card.y + card.height + Ui.sp(8) : now.visible ? now.y + now.height + Ui.sp(8) : small ? card.y : now.y
            function place() { if (!visible || under > y) y = under }
            onUnderChanged: place()
            onVisibleChanged: place()
            Component.onCompleted: place()
            kind: "box"
            x: card.x
            z: controlBar.z + 1
            width: Math.min(Math.max(osdText.implicitWidth + iconSpace, level >= 0 ? Ui.sp(small ? 120 : 180) : 0) + pad * 2,
                            Math.max(0, Math.min(Ui.sp(460), mpv.width - x * 2)))
            height: osdText.implicitHeight + barSpace + vpad * 2
            opacity: 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150); easing.type: Easing.OutCubic } }

            AppIcon {
                id: osdIcon
                anchors { left: parent.left; leftMargin: osd.pad; verticalCenter: osdText.verticalCenter }
                visible: osd.icon !== ""
                name: osd.icon
                size: Ui.sp(osd.small ? 14 : 19)
                color: Theme.onOverlay
            }
            Text {
                id: osdText
                anchors { left: parent.left; right: parent.right; top: parent.top
                          leftMargin: osd.pad + osd.iconSpace; rightMargin: osd.pad; topMargin: osd.vpad }
                color: Theme.onOverlay
                font.pixelSize: Ui.tp(osd.small ? Theme.captionSize : Theme.bodySize)
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
            }
            Rectangle {
                visible: osd.level >= 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                          leftMargin: osd.pad; rightMargin: osd.pad; bottomMargin: osd.vpad }
                height: Ui.sp(4)
                color: Theme.overlayFillActive
                Rectangle {
                    width: parent.width * Math.min(1, osd.level)
                    height: parent.height
                    color: osd.level > 0.5 && osd.icon.startsWith("volume") ? Theme.onOverlayWarning : Theme.onOverlayAccent
                }
                Rectangle {
                    x: Math.round(parent.width / 2) - 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2
                    height: parent.height + 4
                    color: Theme.onOverlayMuted
                }
            }
            Timer {
                id: osdHold
                onTriggered: osd.opacity = 0
            }
            Connections {
                target: mpv
                function onOsdMessage(text, icon, level) {
                    osdText.text = text
                    osd.icon = icon
                    osd.level = level
                    osdHold.interval = Math.min(4000, 1200 + Math.max(0, text.length - 24) * 40)
                    osdHold.restart()
                    osd.opacity = 1
                }
            }
        }

        PopupBack {
            id: boost
            Place.over: true
            readonly property bool small: card.small
            visible: mpvPage.isDoubleSpeed && mpv.state !== MpvPlayer.Stopped
            kind: "box"
            anchors.horizontalCenter: parent.horizontalCenter
            y: card.visible && card.x + card.width + Ui.sp(8) > x ? card.y + card.height + Ui.sp(8)
               : now.visible && now.x + now.width + Ui.sp(8) > x ? now.y + now.height + Ui.sp(8) : small ? card.y : now.y
            z: controlBar.z + 1
            width: boostRow.implicitWidth + Ui.sp(small ? 24 : 34)
            height: small ? Ui.sp(28) : Ui.sp(40)
            Row {
                id: boostRow
                anchors.centerIn: parent
                spacing: Ui.sp(6)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Math.round(mpv.speed * 200) / 100 + "×"
                    color: Theme.onOverlay
                    font.pixelSize: Ui.tp(boost.small ? Theme.captionSize : Theme.bodySize)
                }
                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "fast-forward"
                    size: Ui.sp(boost.small ? 13 : 18)
                    color: Theme.onOverlayAccent
                }
            }
        }

        Later {
            id: contextMenu
            anchors.fill: parent
            AppMenu {
                id: videoActions
                modal: true
                // a window of its own in picture-in-picture, so it can reach past the small window's edges
                popupType: Ui.pipMode ? Popup.Window : Popup.Item

                AppMenu {
                    title: qsTr("Open"); modal: false; iconName: "folder-open"
                    popupType: videoActions.popupType
                    Action { text: qsTr("Open file"); icon.name: "folder-open"; property string hint: Ui.keyFor("openFile"); onTriggered: fileDialog.open() }
                    Action { text: qsTr("Open folder"); icon.name: "folder"; property string hint: Ui.keyFor("openFolder"); onTriggered: folderDialog.open() }
                }
                Action { text: qsTr("Paste link"); icon.name: "clipboard"; property string hint: Ui.keyFor("openClipboard"); onTriggered: App.playlist.openUrl("", true) }
                Action { text: qsTr("Copy link"); icon.name: "link"; property string hint: Ui.keyFor("copyLink"); onTriggered: mpv.copyVideoLink() }
                TextMenu.Separator { shown: controlBar.canPrevious || controlBar.canNext }
                Action {
                    text: qsTr("Previous episode"); icon.name: "skip-back"
                    property bool shown: controlBar.canPrevious
                    property string hint: Ui.keyFor("previousEpisode")
                    onTriggered: mpvPage.runAction("previousEpisode", null)
                }
                Action {
                    text: qsTr("Next episode"); icon.name: "skip-forward"
                    property bool shown: controlBar.canNext
                    property string hint: Ui.keyFor("nextEpisode")
                    onTriggered: mpvPage.runAction("nextEpisode", null)
                }
                Action {
                    text: qsTr("Stop"); icon.name: "square"
                    property bool shown: !controlBar.idle && (controlBar.lacksStop || Ui.pipMode)
                    onTriggered: App.playlist.stop()
                }
                TextMenu.Separator { shown: !controlBar.idle }
                Action {
                    text: qsTr("Screenshot"); icon.name: "camera"
                    property bool shown: !controlBar.idle
                    property string hint: Ui.keyFor("screenshot")
                    onTriggered: mpv.screenshot()
                }
                Action {
                    text: qsTr("Copy frame"); icon.name: "image"
                    property bool shown: !controlBar.idle
                    property string hint: Ui.keyFor("copyFrame")
                    onTriggered: mpv.copyFrame()
                }
                Action {
                    text: qsTr("A-B loop"); icon.name: "repeat"
                    property bool shown: !controlBar.idle
                    property string hint: Ui.keyFor("abLoop")
                    onTriggered: mpv.cycleABLoop()
                }
                TextMenu.Separator {}
                Action {
                    text: qsTr("Servers and quality"); icon.name: "layers"
                    property bool shown: !controlBar.idle && controlBar.lacksServers && !mpvPage.compact && !Ui.pipMode
                    onTriggered: mpvPage.panel().toggle("servers")
                }
                Action {
                    text: qsTr("Audio and subtitles"); icon.name: "audio-lines"
                    property bool shown: !controlBar.idle && controlBar.lacksTracks && !mpvPage.compact && !Ui.pipMode
                    onTriggered: mpvPage.panel().toggle(mpv.audioList.count > 1 ? "audio" : "subs")
                }
                Action {
                    readonly property bool on: mpv.subtitles.visible && mpv.subtitles.first.trackId !== 0
                    text: on ? qsTr("Hide subtitles") : qsTr("Show subtitles")
                    icon.name: on ? "captions-off" : "captions"
                    property bool shown: mpv.subtitles.count > 0
                    property string hint: Ui.keyFor("subtitles")
                    onTriggered: mpvPage.runAction("subtitles", null)
                }
                Action {
                    text: mpv.danmakuShown ? qsTr("Hide danmaku") : qsTr("Show danmaku")
                    icon.name: mpv.danmakuShown ? "danmaku-off" : "danmaku"
                    property bool shown: mpv.hasDanmaku
                    property string hint: Ui.keyFor("danmaku")
                    onTriggered: mpvPage.runAction("danmaku", null)
                }
                Action {
                    text: Ui.fullscreen ? qsTr("Exit fullscreen") : qsTr("Fullscreen")
                    icon.name: Ui.fullscreen ? "minimize" : "maximize"
                    property string hint: Ui.keyFor("fullscreen")
                    onTriggered: mpvPage.runAction("fullscreen", null)
                }
                Action {
                    text: Ui.pipMode ? qsTr("Exit picture-in-picture") : qsTr("Picture-in-picture")
                    icon.name: Ui.pipMode ? "picture-in-picture" : "picture-in-picture-2"
                    property bool shown: !controlBar.idle || Ui.pipMode
                    property string hint: Ui.keyFor("pip")
                    onTriggered: mpvPage.runAction("pip", null)
                }
                Action {
                    text: qsTr("Playlist"); icon.name: "list-video"
                    property bool shown: !mpvPage.compact
                    property string hint: Ui.keyFor("playlist")
                    onTriggered: mpvPage.runAction("playlist", null)
                }
                Action {
                    text: qsTr("Player settings"); icon.name: "sliders-horizontal"
                    property bool shown: !mpvPage.compact
                    property string hint: Ui.keyFor("panel")
                    onTriggered: mpvPage.runAction("panel", null)
                }
                TextMenu.Separator {}
                Action { text: qsTr("Reload"); icon.name: "refresh-cw"; property string hint: Ui.keyFor("reload"); onTriggered: mpvPage.runAction("reload", null) }
            }
        }
    }

    PlayerSidebar {
        id: playlistBar
        property bool shown: false
        player: mpv
        anchors { top: parent.top; bottom: parent.bottom }
        x: mpvPage.width - mpvPage.sidebarW
        width: mpvPage.sidebarFull
        clip: true
        visible: mpvPage.sbAnim > 0.001 && !mpvPage.compact
        onHideRequested: playlistBar.toggle()
        onEditorReleased: mpvPage.forceActiveFocus()
        onPanelRequested: tab => mpvPage.panel().toggle(tab)
        onWidthDragged: wanted => mpvPage.sidebarSaved = Math.min(mpvPage.width / 2, Math.max(mpvPage.sidebarLeast, wanted))
        onWidthSettled: App.settings.setValue("player/sidebarWidth", Math.round(mpvPage.sidebarSaved))
        onWidthReset: {
            mpvPage.sidebarSaved = 0
            App.settings.setValue("player/sidebarWidth", 0)
        }
        function toggle() {
            mpvPage.leavePip()
            shown = !shown
            mpvPage.forceActiveFocus()
        }
    }

    // the panel and the playlist live on the full player, not on the page picture-in-picture returns to
    function leavePip() {
        if (!Ui.pipMode) return
        Ui.togglePip()
        Ui.gotoPage(MainWindow.Player)
    }

    function openDanmakuTab() {
        if (!playerPanel.kept?.opened) mpvPage.panel().toggle("danmaku")
        else playerPanel.kept.activeTabId = "danmaku"
    }

    function showPlaylist() {
        if (playerPanel.kept?.opened) playerPanel.kept.close()
        playlistBar.toggle()
    }
    function showEpisodes() {
        if (playerPanel.kept?.opened) playerPanel.kept.close()
        playlistBar.showTab("episodes")
        playlistBar.shown = true
    }
    function stepTabs(by) {
        if (playlistBar.shown) playlistBar.step(by)
        return playlistBar.shown
    }
    function searchList() {
        leavePip()
        if (playerPanel.kept?.opened) {
            if (playerPanel.kept.focusSearch()) return
            playerPanel.kept.close()
        }
        playlistBar.shown = true
        // a list never shown before is built now
        Qt.callLater(playlistBar.focusSearch)
    }

    Connections {
        target: Ui
        function onPipModeChanged() {
            if (Ui.pipMode) { playlistBar.shown = false; playerPanel.kept?.close() }
        }
        function onPageChanged() {
            const left = mpvPage.onPlayer
            mpvPage.onPlayer = Ui.page === MainWindow.Player
            if (mpvPage.onPlayer) {
                playlistBar.showCurrent()
                return
            }
            // a popup draws over every page
            playerPanel.kept?.close()
            if (left && nextCountdown.due) nextCountdown.cancelled = true
        }
    }

    FolderDialog {
        id: folderDialog
        currentFolder: Ui.fileUrl(App.settings.downloadDir)
        onAccepted: { App.playlist.openUrl(selectedFolder, true); mpvPage.forceActiveFocus() }
    }
    FileDialog {
        id: fileDialog
        currentFolder: Ui.fileUrl(App.settings.downloadDir)
        fileMode: FileDialog.OpenFile
        nameFilters: [
            qsTr("All files (*)"),
            qsTr("Video and audio files (%1)").arg(App.playlist.playablePatterns()),
            qsTr("Subtitle files (*.srt *.ass *.ssa *.vtt *.sub *.idx)")
        ]
        onAccepted: { App.playlist.openUrl(selectedFile, true); mpvPage.forceActiveFocus() }
    }

    onIsDoubleSpeedChanged: mpv.setSpeedBoost(isDoubleSpeed)
    onActiveFocusChanged: if (!activeFocus) letGo()
    readonly property bool windowActive: Window.active
    onWindowActiveChanged: if (!windowActive) letGo()
    function endBoost() { isDoubleSpeed = false }
    // the key that shows a blurred subtitle clearly, or the video as it comes, while it is down
    property int holdKey: 0
    function endHold() {
        holdKey = 0
        mpv.subtitles.hold(false)
        mpv.comparing = false
    }
    function letGo() {
        endBoost()
        endHold()
    }
    // leaving the show's list by Next or Previous takes a second press within 3 s; autoplay does not
    property double crossAskedAt: 0
    property int crossAskedOffset: 0
    function step(offset, pressed = false) {
        const say = text => away ? Ui.showInfo(text, "step") : mpv.showText(text, offset > 0 ? "skip-forward" : "skip-back")
        if (!App.playlist.canStep(offset)) {
            if (pressed) say(offset > 0 ? qsTr("Last episode") : qsTr("First episode"))
            return
        }
        const crossing = pressed ? App.playlist.crossingName(offset) : ""
        if (crossing !== "" && (crossAskedOffset !== offset || Date.now() - crossAskedAt > 3000)) {
            crossAskedAt = Date.now()
            crossAskedOffset = offset
            say((offset > 0 ? qsTr("Next: %1 · press again") : qsTr("Previous: %1 · press again")).arg(crossing))
            return
        }
        crossAskedAt = 0
        App.playlist.stepItem(offset)
    }
    property real wheelRest: 0
    function wheelVolume(delta) {
        wheelRest += delta
        const steps = Math.trunc(wheelRest / 120)
        if (steps === 0) return
        wheelRest -= steps * 120
        mpv.stepVolume(steps)
    }
    function playPause() {
        // the video that makes room for the next one would go on unseen
        if (waitsHere && failure === "") return
        if (!(controlBar.idle && App.playlist.resumeStopped())) mpv.togglePlayPause()
    }
    function increaseSpeed(increment) {
        mpv.setSpeed(Math.round((mpv.speed + increment) * 100) / 100)
    }

    Keys.onReleased: (event) => keyUp(event)
    Keys.onPressed: (event) => keyDown(event)
    function keyUp(event) {
        if (event.isAutoRepeat) return
        if (event.key === Qt.Key_Shift) endBoost()
        if (event.key === holdKey) endHold()
    }
    // an open card of a word has its keys before the player
    function wordKey(event) {
        const word = mpv.subtitles.lookup
        if (!word.open || (event.modifiers & ~Qt.KeypadModifier)) return false
        if (event.key === Qt.Key_Escape) word.close()
        else if (event.key === Qt.Key_Left) word.step(-1)
        else if (event.key === Qt.Key_Right) word.step(1)
        else if (event.key === Qt.Key_P) word.speak(mpv.volume)
        else return false
        return event.accepted = true
    }

    // asked for while it is still being built, it is finished at once
    function panel(): var {
        playerPanel.asynchronous = false
        return playerPanel.made()
    }

    function failedKey(event) {
        if (failure === "" || playerPanel.kept?.opened || (event.modifiers & ~(Qt.ShiftModifier | Qt.KeypadModifier))) return false
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) arrival.retried()
        else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            const inside = item => { while (item && item !== arrival) item = item.parent; return !!item }
            const held = mpvPage.Window.activeFocusItem
            const next = (inside(held) ? held : arrival).nextItemInFocusChain(event.key === Qt.Key_Tab)
            const button = inside(next) ? next : arrival.nextItemInFocusChain(true)
            button.forceActiveFocus(Qt.TabFocusReason)
        }
        else return false
        return event.accepted = true
    }

    function keyDown(event) {
        if (wordKey(event) || failedKey(event)) return
        if (playerPanel.kept?.opened && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && !(event.modifiers & Qt.ControlModifier)) {
            playerPanel.kept.takeKeys()
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Shift) {
            // the sidebar's search fields let the Shift of a capital letter through to the page
            if (!event.isAutoRepeat) isDoubleSpeed = activeFocus && (event.modifiers & ~(Qt.ShiftModifier | Qt.KeypadModifier)) === 0
            return
        }
        const shortcuts = App.shortcuts
        const action = shortcuts.actionFor(shortcuts.keyText(event.key, event.modifiers), "player")
                       || shortcuts.actionFor(shortcuts.keyText(event.key, event.modifiers & ~Qt.ShiftModifier), "player")
        // any other key with it ("+", "*", Ctrl+Shift+S) ends the boost; Shift held for a seek keeps it
        if (!/^(seek|skip)(Back|Forward)$/.test(action)) endBoost()
        if (event.key === Qt.Key_Control) return
        // a held key repeats only the actions that step
        if (event.isAutoRepeat && action
                && !/^(seek|skip)(Back|Forward)$|^volume|^faster$|^slower$|Earlier$|Later$|^frame|Chapter$|Line$/.test(action)) {
            event.accepted = true
            return
        }
        const ctrl = event.modifiers & Qt.ControlModifier
        if (!ctrl && (event.modifiers & Qt.AltModifier)) return
        if (!runAction(action, event))
            mpv.sendKeyPress(ctrl ? ctrlKeyName(event) : event.text)
        // an unaccepted Tab walks focus off the page
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) event.accepted = true
    }

    // mpv's name for a Ctrl chord, as a Ctrl+letter's text is a control character
    function ctrlKeyName(event) {
        const key = event.key
        if (key >= Qt.Key_0 && key <= Qt.Key_9) return "CTRL+" + String.fromCharCode(key)
        if (key >= Qt.Key_A && key <= Qt.Key_Z) {
            const letter = String.fromCharCode(key)
            return "CTRL+" + ((event.modifiers & Qt.ShiftModifier) ? letter : letter.toLowerCase())
        }
        return "CTRL+" + event.text
    }

    function runAction(action, event) {
        // the episode behind the waiting screen is not to be moved or marked unseen
        if (waitsHere && /^(seek|skip)(Back|Forward)$|Chapter$|^(previousLine|lineAgain|nextLine|skipSegment|abLoop|screenshot|copyFrame|frameStep|frameBackStep|toggleWatched)$/.test(action))
            return true
        switch (action) {
        case "panel":           mpvPage.panel().toggle(); break
        case "mute":            mpv.muted = !mpv.muted; break
        case "seekBack":        mpv.seek(-App.settings.seekShort, false, !!event && event.isAutoRepeat); break
        case "seekForward":     mpv.seek(App.settings.seekShort, false, !!event && event.isAutoRepeat); break
        case "skipBack":        mpv.seek(-App.settings.seekLong, false, !!event && event.isAutoRepeat); break
        case "skipForward":     mpv.seek(App.settings.seekLong, false, !!event && event.isAutoRepeat); break
        case "title":           if (card.shown) card.hide(); else card.show(false); break
        case "peek":            mpv.peek(); break
        case "screenshot":      mpv.screenshot(); break
        case "copyFrame":       mpv.copyFrame(); break
        case "abLoop":          mpv.cycleABLoop(); break
        case "openFile":        fileDialog.open(); break
        case "openFolder":      folderDialog.open(); break
        case "openDownloads":   App.downloads.openFolder(App.settings.downloadDir); break
        case "openClipboard":   App.playlist.openUrl("", true); break
        case "playlist":        mpvPage.showPlaylist(); break
        case "searchList":      mpvPage.searchList(); break
        case "volumeUp":        mpv.stepVolume(1); break
        case "volumeDown":      mpv.stepVolume(-1); break
        case "playPause":       playPause(); break
        case "nextEpisode":     step(1, true); break
        case "previousEpisode": step(-1, true); break
        case "nextPlaylist":    App.playlist.stepPlaylist(1); break
        case "previousPlaylist": App.playlist.stepPlaylist(-1); break
        case "nextChapter":     mpv.stepChapter(1); break
        case "previousChapter": mpv.stepChapter(-1); break
        case "subtitlesEarlier":
        case "subtitlesLater":
            if (mpv.subtitles.first.trackId === 0) mpv.showText(qsTr("No subtitles on"), "captions-off")
            else mpv.subtitles.first.delay += action === "subtitlesLater" ? 0.1 : -0.1
            break
        case "previousLine":    mpv.subtitles.stepLine(-1); break
        case "lineAgain":       mpv.subtitles.stepLine(0); break
        case "nextLine":        mpv.subtitles.stepLine(1); break
        case "subtitlesBlur":
            mpv.subtitles.blurred = !mpv.subtitles.blurred
            mpv.showText(mpv.subtitles.blurred ? qsTr("Second subtitle blurred until a pause") : qsTr("Second subtitle no longer blurred"),
                         mpv.subtitles.blurred ? "eye-off" : "eye")
            break
        case "subtitlesHold":
            if (!event) break
            holdKey = event.key
            mpv.subtitles.hold(true)
            break
        case "pictureCompare":
            if (!event) break
            holdKey = event.key
            mpv.comparing = true
            break
        case "audioEarlier":    mpv.audioDelay -= 0.05; break
        case "audioLater":      mpv.audioDelay += 0.05; break
        case "faster":          increaseSpeed(0.1); break
        case "slower":          increaseSpeed(-0.1); break
        case "doubleSpeed":     mpv.setSpeed(mpv.speed > 1.0 ? 1.0 : 2.0); break
        case "skipSegment":
            if (openingPill.visible) openingPill.clicked()
            else if (endingPill.visible) endingPill.clicked()
            else mpv.showText(qsTr("No opening or ending to skip here"), "skip-forward")
            break
        case "reload":          App.playlist.reload(); break
        case "toggleWatched":   App.toggleWatched(); break
        case "copyLink":        mpv.copyVideoLink(); break
        case "pip":
            if (controlBar.idle && !Ui.pipMode) break
            playlistBar.shown = false
            Ui.togglePip()
            break
        case "leave":
            if (mpvPage.waits && !controlBar.trackList?.opened && !playerPanel.kept?.opened) {
                mpvPage.leaveWaiting()
                break
            }
            // the page holds focus while the panel or the track list is open, so CloseOnEscape never fires
            if (controlBar.trackList?.opened) controlBar.trackList.close()
            else if (playerPanel.kept?.opened) playerPanel.kept.close()
            else if (nextCountdown.visible) nextCountdown.cancelled = true
            else if (Ui.pipMode) Ui.togglePip()
            else if (Ui.fullscreen) Ui.toggleFullscreen()
            else if (!Ui.root.closeNote()) playlistBar.shown = false
            break
        case "frameStep":       mpv.frameStep(false); break
        case "frameBackStep":   mpv.frameStep(true); break
        case "deband":          mpv.deband(false); break
        case "debandFull":      mpv.deband(true); break
        case "upscalerAnime4k": mpv.pickUpscaler("anime4k"); break
        case "upscalerVsr":     mpv.pickUpscaler("vsr"); break
        case "upscalerArtCnn":  mpv.pickUpscaler("artcnn"); break
        case "upscalerArtCnnFast": mpv.pickUpscaler("artcnn-fast"); break
        case "upscalerOff":     mpv.pickUpscaler(""); break
        case "danmaku":
            // after Stop the last video's comments are no video's
            if (mpv.hasDanmaku && (mpv.state !== MpvPlayer.Stopped || mpv.isLoading)) mpv.danmakuShown = !mpv.danmakuShown
            else mpv.showText(qsTr("No danmaku for this video"), "danmaku-off")
            break
        case "subtitles":
            if (controlBar.subCount === 0) {
                mpv.showText(qsTr("No subtitles for this video"), "captions-off")
                break
            }
            mpv.subtitles.toggle()
            mpv.showText(mpv.subtitles.visible ? qsTr("Subtitles on") : qsTr("Subtitles off"), mpv.subtitles.visible ? "captions" : "captions-off")
            break
        case "fullscreen":
            if (Ui.pipMode) Ui.togglePip()
            else Ui.toggleFullscreen()
            break
        default: return false
        }
        return true
    }
}
