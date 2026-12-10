pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import App

Item {
    id: controlBar

    Place.over: true
    // the shade above the controls
    readonly property real clear: Ui.sp(34)
    readonly property color veil: Theme.look.veil
    readonly property real side: Math.min(Ui.sp(22), width * 0.02)
    implicitHeight: clear + timeSlider.height + btnSize + Ui.sp(12)

    readonly property bool hovered: hoverHandler.hovered || sliderHovered || volumeArea.open || trackPopup.up
    readonly property bool sliderHovered: seekHoverArea.containsMouse || timeSlider.pressed
    // where the bubble points: the handle while it is held, which takes the pointer from the area
    readonly property real pointedAt: timeSlider.pressed ? timeSlider.leftPadding + timeSlider.visualPosition * timeSlider.availableWidth : seekHoverArea.mouseX
    readonly property real hoveredTime: Math.max(0, Math.min(duration,
        (pointedAt - timeSlider.leftPadding) / Math.max(1, timeSlider.availableWidth) * duration))

    required property MpvPlayer player

    readonly property bool isPlaying: player.state === MpvPlayer.Playing
    readonly property bool idle: player.state === MpvPlayer.Stopped && !player.isLoading && !App.playlist.isLoading
    readonly property int time: player.time
    readonly property int duration: player.duration
    readonly property int volume: player.volume

    readonly property bool canPrevious: App.playlist.canPrevious
    readonly property bool canNext: App.playlist.canNext
    readonly property bool canResume: App.playlist.canResumeStopped

    // null until first opened
    readonly property var trackList: trackPopup.kept
    signal playlistRequested()
    signal stepRequested(int offset)
    signal playPauseRequested()
    signal panelRequested(string tab)
    signal openFileRequested()
    signal volumeWheeled(real delta)

    onTimeChanged: if (!timeSlider.pressed) timeSlider.value = time

    readonly property var markRanges: {
        const p = controlBar.player
        const d = controlBar.duration
        if (!p || d <= 0) return []
        const ranges = []
        const add = (from, to, kind) => {
            from = Math.max(0, from)
            to = Math.min(d, to)
            if (to > from) ranges.push({ from: from / d, to: to / d, kind: kind })
        }
        if (p.hasOP) add(p.aniOPStart, p.aniOPStart + p.aniOPLength, "opening")
        else if (p.skipOP) add(p.skipOPStart, p.skipOPStart + p.skipOPLength, "opening")
        if (p.hasED) add(d - p.aniEDLength, d, "ending")
        else if (p.skipED) add(d - p.skipEDLength, d, "ending")
        if (p.loopA >= 0) add(p.loopA, p.loopB >= 0 ? p.loopB : p.loopA + d / 300, "loop")
        return ranges
    }

    function chapterTitleAt(seconds) {
        let title = ""
        for (const chapter of player.chapters) {
            if (chapter.time > seconds) break
            title = chapter.title
        }
        return title
    }

    readonly property int btnSize: Math.min(Ui.sp(42), Math.max(28, width / 24))
    readonly property bool tight: width < 28 * 24
    readonly property int subCount: player.subtitles.count
    // what a narrow bar leaves out, which the right-click menu then has
    readonly property bool lacksStop: !stopButton.visible
    readonly property bool lacksServers: !serversButton.visible
    readonly property bool lacksTracks: !tracksButton.visible

    component TrackRow: ListRow {
        id: trackRow
        property string label
        property string detail: ""
        default property alias tools: rowTools.data
        // the list it lies in
        property var list
        readonly property real wanted: 10 + tick.width + 8 + trackName.implicitWidth + 9 + rowTools.width + rowTools.anchors.rightMargin + 2 * (list?.padding ?? 0)
        signal picked()
        width: parent ? parent.width : 0
        height: Ui.sp(34)
        hovered: rowHover.hovered
        function pick() { picked(); list.pickedAt = Date.now(); list.close() }
        Accessible.role: Accessible.RadioButton
        Accessible.name: label
        Accessible.checkable: true
        Accessible.checked: current
        Accessible.onPressAction: pick()
        HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onSingleTapped: trackRow.pick() }
        AppIcon {
            id: tick
            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
            name: "check"
            size: Ui.sp(14)
            color: trackRow.ink
            opacity: trackRow.current ? 1 : 0
        }
        Text {
            id: trackName
            anchors { left: tick.right; leftMargin: 8; right: rowTools.left; rightMargin: 8
                      verticalCenter: parent.verticalCenter }
            text: trackRow.label
            elide: Text.ElideRight
            color: trackRow.ink
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
        Item {
            id: rowTools
            anchors { right: parent.right; rightMargin: width > 0 ? 6 : 0; verticalCenter: parent.verticalCenter }
            width: childrenRect.width
            height: childrenRect.height
        }
        Tip {
            visible: rowHover.hovered && (trackName.truncated || trackRow.detail !== "")
            text: trackRow.detail !== "" ? trackRow.label + "\n" + trackRow.detail : trackRow.label
        }
    }
    component SectionLabel: Text {
        leftPadding: 8
        topPadding: 6
        bottomPadding: 2
        color: Theme.onOverlayDim
        font.pixelSize: Ui.tp(Theme.captionSize)
    }
    component BarButton: IconButton {
        property bool offers: true
        property string does: ""
        property string otherwise: ""
        // which of the right ones stay longest where the bar gets narrow; 0 always stays
        property int rank: 0
        signal activated()
        size: "bar"
        variant: "overlay"
        iconSize: Math.min(Ui.sp(21), controlBar.btnSize * 0.7)
        width: controlBar.btnSize
        height: controlBar.btnSize
        visible: rank <= buttonRow.places
        opacity: offers ? 1 : 0.4
        inert: !offers
        tip: offers ? does : otherwise || does
        onClicked: if (offers) activated()
        Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
    }

    component BarText: Item {
        id: words
        property string text
        property string more: ""
        property string tip
        property string longest: ""
        readonly property int size: controlBar.tight ? Theme.bodySize : Theme.nameSize
        signal tapped()
        implicitWidth: line.implicitWidth
        implicitHeight: controlBar.btnSize
        TextMetrics { id: longestMetrics; font { family: Ui.fontFamily; pixelSize: Ui.tp(words.size) } text: words.longest }
        Accessible.role: Accessible.Button
        Accessible.name: tip
        Accessible.onPressAction: tapped()
        Row {
            id: line
            anchors.verticalCenter: parent.verticalCenter
            TimeCode {
                id: first
                width: Math.max(implicitWidth, words.longest !== "" ? Math.ceil(longestMetrics.advanceWidth) : 0)
                text: words.text
                color: wordsHover.hovered ? Theme.onOverlayAccent : Theme.onOverlay
                pixelSize: Ui.tp(words.size)
            }
            TimeCode {
                anchors.baseline: undefined
                y: first.height - height - Ui.sp(1)
                text: words.more
                color: Theme.onOverlayMuted
                pixelSize: Ui.tp(Theme.bodySize)
            }
        }
        HoverHandler { id: wordsHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: words.tapped() }
        Tip { visible: wordsHover.hovered; text: words.tip }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.46; color: Qt.alpha(controlBar.veil, 0.82) }
            GradientStop { position: 1.0; color: Qt.alpha(controlBar.veil, 0.9) }
        }
    }

    Item {
        anchors { fill: parent; topMargin: controlBar.clear }

        HoverHandler {
            id: hoverHandler
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        Slider {
            id: timeSlider
            visible: !controlBar.idle
            from: 0
            to: controlBar.duration
            focusPolicy: Qt.NoFocus
            hoverEnabled: true
            live: true
            Accessible.name: qsTr("Seek")
            enabled: controlBar.duration > 0
            z: 1
            anchors {
                left: parent.left; right: parent.right
                bottom: buttonRow.top
                leftMargin: controlBar.side; rightMargin: controlBar.side
            }
            height: Ui.sp(24)
            padding: 0
            onPressedChanged: if (!pressed && enabled) controlBar.player.seek(value)

            MouseArea {
                id: seekHoverArea
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
            }

            background: Item {
                id: seekLine
                readonly property bool overlay: true
                readonly property real share: timeSlider.visualPosition
                readonly property real buffered: controlBar.duration > 0 ? Math.min(1, controlBar.player.bufferedTime / controlBar.duration) : 0
                width: timeSlider.availableWidth
                anchors.verticalCenter: parent.verticalCenter
                height: Ui.sp(controlBar.sliderHovered ? 11 : 8)
                Behavior on height { NumberAnimation { duration: Theme.dur(150); easing.type: Easing.OutCubic } }

                // danmaku density over time
                Shape {
                    id: heat
                    readonly property var buckets: controlBar.player.danmakuHeat
                    readonly property string swell: {
                        const step = width / Math.max(1, buckets.length)
                        const at = i => Ui.sp(24) * (1 - buckets[i])
                        let path = "M 0 " + Ui.sp(24)
                        for (let i = 0; i + 1 < buckets.length; ++i)
                            path += ` Q ${(i + 0.5) * step} ${at(i)} ${(i + 1) * step} ${(at(i) + at(i + 1)) / 2}`
                        return path + " L " + width + " " + Ui.sp(24) + " Z"
                    }
                    visible: buckets.length > 1 && controlBar.player.danmakuShown
                    width: parent.width
                    height: Ui.sp(24)
                    y: -height
                    opacity: controlBar.sliderHovered ? 0.55 : 0.26
                    layer.enabled: true
                    layer.samples: 4
                    Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
                    transform: Scale {
                        origin.y: heat.height
                        yScale: controlBar.sliderHovered ? 1 : 0.6
                        Behavior on yScale { NumberAnimation { duration: Theme.dur(200); easing.type: Easing.OutCubic } }
                    }
                    ShapePath { strokeWidth: -1; fillColor: Theme.onOverlay; PathSvg { path: heat.swell } }
                }

                Skinned { anchors.fill: parent; part: "Seek"; control: seekLine }

                Repeater {
                    model: controlBar.markRanges
                    delegate: Item {
                        id: mark
                        required property var modelData
                        readonly property bool overlay: true
                        readonly property bool ending: modelData.kind === "ending"
                        x: parent.width * modelData.from
                        width: Math.max(3, parent.width * (modelData.to - modelData.from))
                        height: parent.height
                        Loader {
                            anchors.fill: parent
                            sourceComponent: mark.modelData.kind === "loop" ? loopMark : segmentMark
                        }
                        Component { id: loopMark; Rectangle { color: Qt.alpha(Theme.onOverlayAccent, 0.6) } }
                        Component { id: segmentMark; Skinned { part: "SeekMark"; control: mark } }
                    }
                }

                Repeater {
                    model: controlBar.duration > 0 ? controlBar.player.chapters : []
                    delegate: Rectangle {
                        required property var modelData
                        visible: modelData.time > 0.5 && modelData.time < controlBar.duration - 0.5
                        x: parent.width * modelData.time / controlBar.duration - width / 2
                        width: 2
                        height: parent.height
                        color: Qt.alpha(Theme.over.deep, 0.8)
                    }
                }
            }

            // no width of its own, so a press, the fill and the hover time all map the same span
            handle: Item {
                x: timeSlider.leftPadding + timeSlider.visualPosition * timeSlider.availableWidth
                anchors.verticalCenter: parent.verticalCenter

                Skinned {
                    anchors.centerIn: parent
                    width: Ui.sp(controlBar.sliderHovered ? 23 : 20)
                    height: width
                    part: "SliderKnob"
                    control: timeSlider
                    scale: timeSlider.pressed ? 1.15 : 1
                    Behavior on width { NumberAnimation { duration: Theme.dur(130); easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
                }
            }

            PopupBack {
                id: seekPreview
                kind: "box"
                visible: controlBar.sliderHovered && controlBar.duration > 0
                z: 5
                readonly property bool showImage: App.settings.seekPreviewsEnabled && thumb.available
                readonly property real frameWidth: Math.min(Ui.sp(232), timeSlider.width - 16)
                readonly property real edge: Ui.sp(8)
                width: showImage ? frameWidth + edge * 2
                                 : Math.max(seekTipText.implicitWidth, chapterTip.visible ? chapterTip.width : 0) + Ui.sp(28)
                height: (showImage ? frameWidth / thumb.frameAspect + edge : 0) + Ui.sp(34)
                        + (chapterTip.visible ? chapterTip.height + 2 : 0)
                y: -height - Ui.sp(10)
                x: Math.max(0, Math.min(timeSlider.width - width, controlBar.pointedAt - width / 2))
                Behavior on width  { enabled: seekPreview.visible; NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
                Behavior on height { enabled: seekPreview.visible; NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: seekPreview.edge }
                    height: seekPreview.frameWidth / thumb.frameAspect
                    visible: seekPreview.showImage
                    color: Theme.overlayFillSoft
                    clip: true

                    SeekPreview {
                        id: thumb
                        anchors.fill: parent
                        player: controlBar.player
                        time: controlBar.hoveredTime
                        active: controlBar.visible && controlBar.sliderHovered && App.settings.seekPreviewsEnabled
                        opacity: hasFrame ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.dur(140) } }
                    }
                    ShimmerSweep {
                        visible: !thumb.hasFrame && thumb.loading
                        tint: Theme.onOverlay
                        strength: 0.12
                    }
                }
                Text {
                    id: chapterTip
                    readonly property string title: controlBar.chapterTitleAt(controlBar.hoveredTime)
                    visible: title !== ""
                    anchors { bottom: seekTipText.top; horizontalCenter: parent.horizontalCenter; bottomMargin: 2 }
                    width: Math.min(implicitWidth, seekPreview.showImage ? seekPreview.frameWidth : Ui.sp(260))
                    text: title
                    color: Theme.onOverlayDim
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                    elide: Text.ElideRight
                }
                TimeCode {
                    id: seekTipText
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: Ui.sp(8) }
                    text: Ui.timeText(controlBar.hoveredTime)
                    color: Theme.onOverlay
                    pixelSize: Ui.tp(Theme.bodySize)
                }
            }

        }

        // Play stands in the middle of the bar, and nothing that comes or goes moves a button
        Item {
            id: buttonRow
            anchors {
                left: parent.left; right: parent.right; bottom: parent.bottom
                leftMargin: controlBar.side; rightMargin: controlBar.side; bottomMargin: Ui.sp(12)
            }
            height: controlBar.btnSize
            readonly property real gap: Ui.sp(controlBar.tight ? 2 : 6)
            readonly property real place: controlBar.btnSize + gap
            readonly property real spare: width / 2 - playButton.width / 2 - 2 * place - Ui.sp(14)
            readonly property int all: 9
            readonly property int places: Math.max(3, Math.min(all, Math.floor((spare + gap) / place)))

            Row {
                id: told
                spacing: Ui.sp(controlBar.tight ? 8 : 14)
                // Stop gives them its place where time and speed would reach it
                readonly property real room: buttonRow.spare + (stopButton.visible ? 0 : buttonRow.place)
                BarText {
                    id: clock
                    property bool remaining: String(App.settings.value("player/timeRemaining", false)) === "true"
                    visible: !controlBar.idle
                    text: remaining ? "-" + Ui.timeText(Math.max(0, controlBar.duration - controlBar.time)) : Ui.timeText(controlBar.time)
                    longest: (remaining ? "-" : "") + Ui.timeText(controlBar.duration)
                    more: controlBar.tight ? "" : " / " + Ui.timeText(controlBar.duration)
                    tip: remaining ? qsTr("Show time played") : qsTr("Show time left")
                    onTapped: {
                        remaining = !remaining
                        App.settings.setValue("player/timeRemaining", remaining)
                    }
                }
                BarText {
                    id: pace
                    visible: !controlBar.idle && Math.abs(controlBar.player.speed - 1) > 0.001
                    text: Math.round(controlBar.player.speed * 100) / 100 + "×"
                    longest: "0.75×"
                    tip: qsTr("Reset speed")
                    onTapped: controlBar.player.setSpeed(1.0)
                }
                Text {
                    readonly property bool busy: App.playlist.isLoading || controlBar.player.isLoading || controlBar.player.buffering
                    property string said: ""
                    readonly property string says: App.playlist.isLoading ? qsTr("Resolving…") : controlBar.player.buffering ? qsTr("Buffering…") : qsTr("Loading…")
                    onSaysChanged: if (busy) said = says
                    onBusyChanged: if (busy) said = says
                    anchors.verticalCenter: parent.verticalCenter
                    // hidden rather than cut, as the ring over the picture shows it too
                    visible: implicitWidth <= told.room - x
                    // a stall of a moment says nothing
                    opacity: busy ? 1 : 0
                    Behavior on opacity { SequentialAnimation { PauseAnimation { duration: Theme.dur(120) } NumberAnimation { duration: Theme.dur(150) } } }
                    text: said
                    color: Theme.onOverlayAccent
                    font.pixelSize: Ui.tp(Theme.bodySize)
                }
            }

            BarButton {
                id: stopButton
                visible: buttonRow.spare >= clock.implicitWidth + told.spacing + pace.implicitWidth
                anchors { right: previousButton.left; rightMargin: buttonRow.gap }
                iconName: "square"
                does: qsTr("Stop")
                otherwise: qsTr("Nothing is playing")
                offers: !controlBar.idle
                onActivated: App.playlist.stop()
            }
            BarButton {
                id: previousButton
                anchors { right: playButton.left; rightMargin: buttonRow.gap }
                iconName: "skip-back"
                does: Ui.tipWithKey(qsTr("Previous episode"), "previousEpisode")
                otherwise: qsTr("No previous episode")
                offers: controlBar.canPrevious
                onActivated: controlBar.stepRequested(-1)
            }
            BarButton {
                id: playButton
                anchors.horizontalCenter: parent.horizontalCenter
                variant: "accent"
                width: controlBar.btnSize * Theme.look.player.play
                filled: true
                iconName: controlBar.isPlaying ? "pause" : "play"
                does: Ui.tipWithKey(controlBar.isPlaying ? qsTr("Pause") : qsTr("Play"), "playPause")
                otherwise: qsTr("Nothing is playing")
                offers: !controlBar.idle || controlBar.canResume
                onActivated: controlBar.playPauseRequested()
            }
            BarButton {
                id: nextButton
                anchors { left: playButton.right; leftMargin: buttonRow.gap }
                iconName: "skip-forward"
                does: Ui.tipWithKey(qsTr("Next episode"), "nextEpisode")
                otherwise: qsTr("No next episode")
                offers: controlBar.canNext
                onActivated: controlBar.stepRequested(1)
            }

            Item {
                id: volumeArea
                objectName: "volumeArea"
                anchors { left: nextButton.right; leftMargin: buttonRow.gap }
                z: 1
                readonly property string muteTip: Ui.tipWithKey(controlBar.player.muted ? qsTr("Unmute") : qsTr("Mute"), "mute")
                readonly property real slide: volSlider.width + Ui.sp(14)
                readonly property bool steady: buttonRow.spare - slide >= buttonRow.all * buttonRow.place - buttonRow.gap
                // over the buttons it ends between two of them
                readonly property real extra: {
                    if (steady) return slide
                    const from = x + controlBar.btnSize - tools.x
                    return Math.max(slide, Math.ceil((from + slide) / buttonRow.place) * buttonRow.place - buttonRow.gap / 2 - from)
                }
                readonly property bool open: volHover.hovered || volSlider.pressed || volLinger.running
                property real reveal: steady || open ? 1 : 0
                Behavior on reveal { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                width: controlBar.btnSize + extra * reveal
                height: controlBar.btnSize
                clip: reveal < 1

                Rectangle {
                    visible: !volumeArea.steady && volumeArea.reveal > 0
                    anchors.fill: parent
                    color: Theme.over.deep
                    border { width: 1; color: Theme.overlayLine }
                    // keeps presses off the buttons underneath
                    MouseArea { anchors.fill: parent; hoverEnabled: true }
                }

                HoverHandler {
                    id: volHover
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onHoveredChanged: if (!hovered) volLinger.restart()
                }
                Timer { id: volLinger; interval: 400 }

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (event) => controlBar.volumeWheeled(event.angleDelta.y)
                }

                BarButton {
                    iconName: controlBar.player.muted || controlBar.volume === 0 ? "volume-x"
                              : controlBar.volume < 50 ? "volume-1" : "volume-2"
                    filled: true
                    does: volumeArea.muteTip
                    onActivated: controlBar.player.muted = !controlBar.player.muted
                }

                AppSlider {
                    id: volSlider
                    x: controlBar.btnSize + Ui.sp(2)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: volumeArea.reveal > 0
                    opacity: volumeArea.reveal
                    width: Ui.sp(104)
                    plain: true
                    told: pressed || volHover.hovered
                    from: 0; to: 200; stepSize: 1
                    unitSuffix: "%"
                    value: controlBar.volume
                    focusPolicy: Qt.NoFocus
                    Accessible.name: qsTr("Volume")
                    onMoved: controlBar.player.volume = value
                    onPressedChanged: if (!pressed) volLinger.restart()

                    // 100% is the middle, and past it a line warns
                    Rectangle {
                        z: -1
                        anchors.centerIn: parent
                        width: 1.5
                        height: Ui.sp(13)
                        color: Theme.onOverlayDim
                    }
                    Rectangle {
                        visible: controlBar.volume > 100
                        x: parent.width / 2
                        y: parent.height - height
                        width: parent.width * (volSlider.visualPosition - 0.5)
                        height: Ui.sp(2)
                        color: Theme.onOverlayWarning
                    }
                }
            }

            Row {
                id: tools
                anchors.right: parent.right
                spacing: buttonRow.gap
                BarButton {
                    rank: 9
                    iconName: "folder-open"
                    does: Ui.tipWithKey(qsTr("Open file"), "openFile")
                    onActivated: controlBar.openFileRequested()
                }
                BarButton {
                    id: serversButton
                    rank: 8
                    iconName: "layers"
                    does: qsTr("Servers and quality")
                    otherwise: qsTr("Nothing is playing")
                    offers: !controlBar.idle
                    onActivated: controlBar.panelRequested("servers")
                }
                BarButton {
                    id: tracksButton
                    rank: 4
                    iconName: "audio-lines"
                    does: qsTr("Audio and subtitles")
                    otherwise: controlBar.idle ? qsTr("Nothing is playing") : qsTr("One audio track, no subtitles")
                    offers: !controlBar.idle && (controlBar.player.audioList.count > 1 || controlBar.subCount > 0)
                    onActivated: trackPopup.made().toggle()

                    Later {
                        id: trackPopup
                        anchors.fill: parent
                        AppPopup {
                            id: tracks
                            toggledByParent: true
                            // position in the picture's coordinates, 0 while closed
                            readonly property real top: visible ? tracksButton.mapToItem(controlBar.parent, 0, 0).y + y : 0
                            readonly property real left: visible ? tracksButton.mapToItem(controlBar.parent, 0, 0).x + x : 0
                            property real closedAt: 0
                            property real pickedAt: 0
                            onAboutToHide: closedAt = Date.now()
                            x: tracksButton.width - width
                            y: -height - Ui.sp(10) - (timeSlider.visible ? timeSlider.height : 0)
                            // for its longest name, up to a point
                            width: Math.min(Ui.sp(460), trackColumn.children.reduce((most, row) => row.visible ? Math.max(most, row.wanted ?? 0) : most, Ui.sp(300)))
                            padding: 8

                            contentItem: Flickable {
                                Place.over: tracks.overlay
                                implicitHeight: Math.min(trackColumn.implicitHeight, Ui.sp(420))
                                contentHeight: trackColumn.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                ScrollBar.vertical: AppScrollBar {}

                                Column {
                                    id: trackColumn
                                    width: parent.width

                                    SectionLabel {
                                        visible: controlBar.player.audioList.count > 1
                                        text: qsTr("Audio")
                                    }
                                    Repeater {
                                        model: controlBar.player.audioList.count > 1 ? controlBar.player.audioList : null
                                        delegate: TrackRow {
                                            list: tracks
                                            required property string name
                                            required property int index
                                            label: name
                                            current: index === controlBar.player.audioList.currentIndex
                                            onPicked: controlBar.player.setAudioIndex(index)
                                        }
                                    }
                                    SectionLabel {
                                        visible: controlBar.subCount > 0
                                        text: qsTr("Subtitles")
                                    }
                                    TrackRow {
                                        list: tracks
                                        visible: controlBar.subCount > 0
                                        label: qsTr("Off")
                                        current: controlBar.player.subtitles.first.trackId === 0
                                        onPicked: controlBar.player.subtitles.clear()
                                    }
                                    Repeater {
                                        model: controlBar.player.subtitles
                                        delegate: TrackRow {
                                            list: tracks
                                            id: subRow
                                            required detail
                                            required property string name
                                            required property var trackId
                                            required property int slot
                                            label: name
                                            current: slot > 0
                                            onPicked: controlBar.player.subtitles.pick(trackId)
                                            LineButtons {
                                                slot: subRow.slot
                                                shown: controlBar.player.subtitles.visible
                                                name: subRow.name
                                                onPicked: slot => controlBar.player.subtitles.pick(subRow.trackId, slot)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                BarButton {
                    rank: 6
                    readonly property bool on: controlBar.player.subtitles.visible && controlBar.player.subtitles.first.trackId !== 0
                    offers: !controlBar.idle && controlBar.subCount > 0
                    iconName: on ? "captions" : "captions-off"
                    filled: on
                    does: Ui.tipWithKey(on ? qsTr("Hide subtitles") : qsTr("Show subtitles"), "subtitles")
                    otherwise: controlBar.idle ? qsTr("Nothing is playing") : qsTr("No subtitles for this episode")
                    onActivated: controlBar.player.subtitles.toggle()
                }
                BarButton {
                    rank: 5
                    readonly property bool on: controlBar.player.hasDanmaku && controlBar.player.danmakuShown
                    offers: !controlBar.idle && controlBar.player.hasDanmaku
                    iconName: on ? "danmaku" : "danmaku-off"
                    filled: on
                    does: Ui.tipWithKey(on ? qsTr("Hide danmaku") : qsTr("Show danmaku"), "danmaku")
                    otherwise: controlBar.idle ? qsTr("Nothing is playing") : qsTr("No danmaku for this episode")
                    onActivated: controlBar.player.danmakuShown = !controlBar.player.danmakuShown
                }
                BarButton {
                    rank: 3
                    iconName: "list-video"
                    does: Ui.tipWithKey(qsTr("Playlist"), "playlist")
                    onActivated: controlBar.playlistRequested()
                }
                BarButton {
                    rank: 2
                    iconName: "sliders-horizontal"
                    does: Ui.tipWithKey(qsTr("Player settings"), "panel")
                    onActivated: controlBar.panelRequested("")
                }
                BarButton {
                    rank: 7
                    iconName: Ui.pipMode ? "picture-in-picture" : "picture-in-picture-2"
                    does: Ui.tipWithKey(Ui.pipMode ? qsTr("Exit picture-in-picture") : qsTr("Picture-in-picture"), "pip")
                    otherwise: qsTr("Nothing is playing")
                    offers: !controlBar.idle || Ui.pipMode
                    onActivated: Ui.togglePip()
                }
                BarButton {
                    rank: 1
                    iconName: Ui.fullscreen ? "minimize" : "maximize"
                    does: Ui.tipWithKey(Ui.fullscreen ? qsTr("Exit fullscreen") : qsTr("Fullscreen"), "fullscreen")
                    onActivated: Ui.toggleFullscreen()
                }
            }
        }
    }
}
