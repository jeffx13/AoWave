pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: pip

    Place.over: true
    readonly property MpvPlayer player: Ui.mpv
    readonly property bool playing: !!player && player.state === MpvPlayer.Playing
    readonly property bool busy: !!player && (player.isLoading || player.buffering || App.playlist.isLoading)
    readonly property bool loading: !!player && (player.isLoading || App.playlist.isLoading)
    readonly property bool hovered: hover.hovered
    property bool awake: false
    property bool moving: false
    readonly property bool shown: (hovered && awake) || grip.pressed || seekArea.pressed || moving || !playing
    readonly property int fade: Theme.dur(150)
    // what the time and the volume take of the bottom
    readonly property int controls: shown ? Ui.sp(50) : 0
    // Up next stands where the title, the big buttons, the time and the volume would
    property bool asks: false
    // the episode on its way
    property string coming: ""

    readonly property bool canPrevious: App.playlist.canPrevious
    readonly property bool canNext: App.playlist.canNext

    HoverHandler {
        id: hover
        onPointChanged: { pip.awake = true; sleep.restart() }
        onHoveredChanged: if (!hovered) pip.awake = false
    }
    Timer { id: sleep; interval: 2200; onTriggered: pip.awake = false }

    WheelHandler {
        acceptedModifiers: Qt.ControlModifier
        onWheel: (event) => Ui.root.resizePip(Ui.root.width * (event.angleDelta.y > 0 ? 1.1 : 1 / 1.1))
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0
        NumberAnimation on opacity { id: reveal; running: false; from: 1; to: 0; duration: Theme.dur(260); easing.type: Easing.OutCubic }
        Connections {
            target: Ui
            function onPipModeChanged() { if (Ui.pipMode && !Theme.reduceMotion) reveal.restart() }
        }
    }

    Item {
        anchors.fill: parent
        opacity: pip.shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: pip.fade; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Math.min(parent.height * 0.45, Ui.sp(64))
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.overlayScrimMid }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.min(parent.height * 0.5, Ui.sp(72))
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.overlayScrimMid }
            }
        }

        Column {
            visible: !pip.asks
            anchors { left: parent.left; right: windowButtons.left; top: parent.top
                      leftMargin: gripBox.onRight && gripBox.onBottom ? Ui.sp(30) : Ui.sp(12)
                      rightMargin: 6; topMargin: Ui.sp(9) }
            spacing: 1
            Text {
                width: parent.width
                text: Ui.root ? Ui.root.nowPlayingTitle : ""
                color: Theme.onOverlay
                font.pixelSize: Ui.tp(Theme.bodySize)
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text !== "" && pip.height > Ui.sp(180)
                text: Ui.root ? Ui.root.nowPlayingEpisode : ""
                color: Theme.onOverlayMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
                elide: Text.ElideRight
            }
        }

        Row {
            id: windowButtons
            anchors { right: parent.right; top: parent.top; margins: 4
                      rightMargin: !gripBox.onRight && gripBox.onBottom ? Ui.sp(28) : 4 }
            IconButton {
                iconName: "picture-in-picture"
                tip: Ui.tipWithKey(qsTr("Back to the player"), "pip")
                variant: "overlay"
                onClicked: Ui.togglePip()
            }
            IconButton {
                iconName: "x"
                tip: qsTr("Close and pause")
                variant: "overlay"
                onClicked: {
                    App.playlist.hush()
                    Ui.togglePip()
                }
            }
        }

        Row {
            anchors.centerIn: parent
            spacing: Ui.sp(10)
            visible: !pip.loading && !pip.asks
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: pip.width > Ui.sp(260)
                iconName: "skip-back"
                size: "overlay"
                tip: Ui.tipWithKey(qsTr("Previous episode"), "previousEpisode")
                variant: "overlay"
                enabled: pip.canPrevious
                onClicked: Ui.root.miniStep(-1)
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: pip.playing ? "pause" : "play"
                tip: Ui.tipWithKey(pip.playing ? qsTr("Pause") : qsTr("Play"), "playPause")
                size: "play"
                variant: "accent"
                scale: pressed ? 0.92 : 1
                Behavior on scale { NumberAnimation { duration: Theme.dur(90) } }
                onClicked: Ui.root.playPause()
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: pip.width > Ui.sp(260)
                iconName: "skip-forward"
                size: "overlay"
                tip: Ui.tipWithKey(qsTr("Next episode"), "nextEpisode")
                variant: "overlay"
                enabled: pip.canNext
                onClicked: Ui.root.miniStep(1)
            }
        }

        TimeCode {
            anchors { left: parent.left; bottom: parent.bottom; bottomMargin: Ui.sp(24)
                      leftMargin: gripBox.onRight && !gripBox.onBottom ? Ui.sp(30) : Ui.sp(12) }
            visible: !!pip.player && pip.player.duration > 0 && !pip.asks
            text: pip.player ? Ui.timeText(seekArea.pressed ? seekArea.time : pip.player.time)
                               + " / " + Ui.timeText(pip.player.duration) : ""
            color: Theme.onOverlay
            pixelSize: Ui.tp(Theme.captionSize)
        }
        IconButton {
            visible: !pip.asks
            size: "small"
            anchors { right: parent.right; bottom: parent.bottom; bottomMargin: Ui.sp(24)
                      rightMargin: !gripBox.onRight && !gripBox.onBottom ? Ui.sp(28) : 4 }
            iconName: !pip.player || pip.player.muted || pip.player.volume === 0 ? "volume-x"
                    : pip.player.volume < 50 ? "volume-1" : "volume-2"
            tip: Ui.tipWithKey(pip.player && pip.player.muted ? qsTr("Unmute") : qsTr("Mute"), "mute")
            variant: "overlay"
            onClicked: pip.player.muted = !pip.player.muted
        }
    }

    AppSpinner {
        id: spinner
        anchors.centerIn: parent
        visible: pip.busy && !(pip.shown && !pip.loading)
    }
    ComingName {
        anchors { horizontalCenter: parent.horizontalCenter; top: spinner.bottom; topMargin: Ui.sp(6) }
        visible: spinner.visible && text !== ""
        room: pip.width - Ui.sp(20)
        text: pip.coming
    }

    MouseArea {
        id: seekArea
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                  leftMargin: gripBox.onRight && !gripBox.onBottom ? Ui.sp(28) : Ui.sp(10)
                  rightMargin: !gripBox.onRight && !gripBox.onBottom ? Ui.sp(28) : Ui.sp(10) }
        height: Ui.sp(28)
        enabled: pip.shown && !!pip.player && pip.player.duration > 0
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        Accessible.role: Accessible.Slider
        Accessible.name: qsTr("Seek")
        readonly property real fraction: !pip.player || pip.player.duration <= 0 ? 0
            : pressed ? Math.max(0, Math.min(1, mouseX / width))
            : Math.min(1, pip.player.time / pip.player.duration)
        readonly property real time: fraction * (pip.player ? pip.player.duration : 0)
        preventStealing: true
        property point pressedAt
        property bool scrubbing: false
        onPressed: (mouse) => { pressedAt = Qt.point(mouse.x, mouse.y); scrubbing = false; preventStealing = true }
        onPositionChanged: (mouse) => {
            if (!pressed || scrubbing || !preventStealing) return
            const slop = Application.styleHints.startDragDistance
            if (Math.abs(mouse.x - pressedAt.x) > slop) scrubbing = true
            else if (Math.abs(mouse.y - pressedAt.y) > slop) preventStealing = false
        }
        onCanceled: preventStealing = true
        onReleased: { pip.player.seek(time); preventStealing = true }

        Rectangle {
            // at rest on the very edge, clear of a subtitle at the bottom
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: pip.shown ? 4 : 0 }
            height: Ui.sp(seekArea?.containsMouse || seekArea?.pressed ? 6 : pip.shown ? 4 : 3)
            color: Theme.overlayFillActive
            Behavior on height { NumberAnimation { duration: Theme.dur(120) } }
            Rectangle {
                width: parent.width * seekArea.fraction
                height: parent.height
                color: Theme.onOverlayAccent
            }
            Rectangle {
                visible: seekArea?.containsMouse || seekArea?.pressed
                x: parent.width * seekArea.fraction - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: Ui.sp(12); height: width; radius: width / 2
                color: Theme.onOverlay
            }
        }
    }

    Item {
        id: gripBox
        readonly property bool onRight: {
            if (!Ui.root) return false
            const area = Ui.root.area()
            return Ui.root.x + Ui.root.width / 2 > area.x + area.width / 2
        }
        readonly property bool onBottom: {
            if (!Ui.root) return false
            const area = Ui.root.area()
            return Ui.root.y + Ui.root.height / 2 > area.y + area.height / 2
        }
        width: Ui.sp(26)
        height: width
        x: onRight ? 0 : parent.width - width
        y: onBottom ? 0 : parent.height - height
        opacity: pip.shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: pip.fade } }
        AppIcon {
            anchors.centerIn: parent
            name: "move-diagonal-2"
            size: Ui.sp(14)
            color: Theme.onOverlay
            rotation: gripBox.onRight === gripBox.onBottom ? 0 : 90
        }
        MouseArea {
            id: grip
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Resize")
            Loader {
                active: grip?.containsMouse ?? false
                sourceComponent: AppToolTip { parent: grip; text: qsTr("Resize"); visible: true }
            }
            cursorShape: gripBox.onRight === gripBox.onBottom ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
            property real startX
            property real startWidth
            onPressed: (mouse) => {
                startX = mapToGlobal(mouse.x, mouse.y).x
                startWidth = Ui.root.width
            }
            onPositionChanged: (mouse) => {
                if (!pressed) return
                const dx = mapToGlobal(mouse.x, mouse.y).x - startX
                Ui.root.resizePip(startWidth + (gripBox.onRight ? -dx : dx))
            }
            onReleased: Ui.root.savePipRect()
        }
    }
}
