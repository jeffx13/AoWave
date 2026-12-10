pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: bar

    property string title: ""
    // a click on it opens something, with this for a tip
    property string titleOpens: ""
    property bool   canGoBack: false
    property bool   canGoForward: false
    property string nowPlayingTitle: ""
    property string nowPlayingEpisode: ""
    property bool   canPrevious: false
    property bool   canNext: false
    // an error waits beside the bell, in a button whose middle is here
    property bool   trouble: false
    readonly property real troubleX: bell.x - Ui.sp(6) - troubleButton.width / 2
    // where the bell and what stands beside it begin
    readonly property real signsAt: (privateChip.visible ? privateChip : troubleButton.visible ? troubleButton : bell).x

    signal moveRequested()
    signal pulled(point press, point pointer)
    signal maximiseToggled()
    signal minimiseRequested()
    signal closeRequested()
    signal historyStep(int delta)
    signal playerRequested()
    signal episodeStep(int delta)
    signal troubleRequested()

    visible: height > 0
    focus: false

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        property point press
        onPressed: mouse => {
            press = Qt.point(mouse.x, mouse.y)
            bar.moveRequested()
        }
        onPositionChanged: mouse => {
            if (Ui.maximised && Math.hypot(mouse.x - press.x, mouse.y - press.y) > Application.styleHints.startDragDistance)
                bar.pulled(press, Qt.point(mouse.x, mouse.y))
        }
        onDoubleClicked: bar.maximiseToggled()
    }

    Row {
        id: steps
        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: Ui.sp(10) }
        spacing: Ui.sp(7)

        Repeater {
            model: [{ icon: "chevron-left", forward: false }, { icon: "chevron-right", forward: true }]
            delegate: IconButton {
                required property var modelData
                enabled: modelData.forward ? bar.canGoForward : bar.canGoBack
                size: "top"
                iconName: modelData.icon
                onClicked: bar.historyStep(modelData.forward ? 1 : -1)
                tip: modelData.forward ? Ui.tipWithKey(qsTr("Forward"), "forward")
                                       : Ui.tipWithKey(qsTr("Back"), "back")
            }
        }
    }

    Skinned {
        id: name
        readonly property string title: bar.title
        property string shown: ""
        onTitleChanged: if (title !== "") shown = title
        anchors { left: steps.right; leftMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
        readonly property real free: npPill.visible ? npPill.x - x - Ui.sp(12) - (bar.titleOpens !== "" ? opener.width + Ui.sp(4) : 0) : bar.width * 0.32
        // too short a scrap of the title says nothing
        readonly property bool fits: free >= Math.min(implicitWidth * 0.7, Ui.sp(110))
        width: fits ? Math.min(implicitWidth, free) : 0
        part: "BarTitle"
        control: name
        opacity: title === "" || !fits ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
    }

    IconButton {
        id: opener
        visible: opacity > 0.01 && bar.titleOpens !== ""
        anchors { left: name.right; leftMargin: name.fits ? Ui.sp(4) : 0; verticalCenter: parent.verticalCenter }
        opacity: bar.title === "" ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
        size: "top"
        iconName: "chevron-down"
        tip: bar.titleOpens
        onClicked: Ui.barTitleOpened(opener)
        MouseArea { x: name.x - opener.x; width: -x; height: parent.height; cursorShape: Qt.PointingHandCursor; onClicked: Ui.barTitleOpened(opener) }
    }

    // one width and place per window, so the now-playing buttons stay put
    Item {
        id: npPill
        anchors.verticalCenter: parent.verticalCenter
        visible: bar.nowPlayingTitle !== ""
        height: Math.min(Ui.sp(40), Math.max(0, bar.height - 2))
        // leaves the page name's room even without a name, up to the signs at the right
        readonly property real from: steps.x + steps.width + Ui.sp(212)
        readonly property real until: bar.signsAt - Ui.sp(12)
        width: Math.min(Ui.sp(560), Math.round(bar.width * 0.46), Math.max(Ui.sp(180), until - from))
        x: Math.round(Math.min(until - width, Math.max(from, (bar.width - width) / 2)))
        readonly property bool compact: width < Ui.sp(320)
        readonly property bool playing: !!Ui.mpv && Ui.mpv.state === MpvPlayer.Playing
        Binding { target: Ui; property: "playsFrom"; value: npPill.visible ? npPill.x : 0 }
        Binding { target: Ui; property: "playsUntil"; value: npPill.visible ? npPill.x + npPill.width : 0 }

        component PillButton: IconButton {
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            iconSize: Ui.sp(20)
        }

        Skinned {
            id: slip
            readonly property real played: Ui.mpv && Ui.mpv.duration > 0 ? Ui.mpv.time / Ui.mpv.duration : 0
            anchors.fill: parent
            part: "Playing"
            control: slip
        }
        Item {
            anchors { left: parent.left; right: buttons.left; top: parent.top; bottom: parent.bottom }
            MarqueeText {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Ui.sp(14); rightMargin: Ui.sp(8) }
                textFormat: Text.StyledText
                fontSize: Theme.bodySize
                color: Theme.textPrimary
                horizontalAlignment: Text.AlignLeft
                active: labelArea.containsMouse
                marqueeSpeed: 40
                text: Ui.escapeHtml(bar.nowPlayingTitle)
                      + (bar.nowPlayingEpisode !== ""
                         ? "  <font color=\"" + Theme.textSecondary + "\">·  " + Ui.escapeHtml(bar.nowPlayingEpisode) + "</font>"
                         : "")
            }
            MouseArea { id: labelArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bar.playerRequested() }
        }
        Row {
            id: buttons
            anchors { right: parent.right; rightMargin: Ui.sp(6) }
            height: parent.height
            spacing: Ui.sp(3)
            PillButton {
                visible: !npPill.compact
                iconName: "skip-back"
                filled: true
                tip: qsTr("Previous episode")
                enabled: bar.canPrevious
                onClicked: bar.episodeStep(-1)
            }
            PillButton {
                iconName: npPill.playing ? "pause" : "play"
                filled: true
                tip: npPill.playing ? qsTr("Pause") : qsTr("Play")
                onClicked: Ui.mpv.togglePlayPause()
            }
            PillButton {
                visible: !npPill.compact
                iconName: "skip-forward"
                filled: true
                tip: qsTr("Next episode")
                enabled: bar.canNext
                onClicked: bar.episodeStep(1)
            }
            PillButton {
                iconName: "x"
                tip: qsTr("Stop")
                onClicked: App.playlist.stop()
            }
        }
    }

    NotificationBell {
        id: bell
        anchors { verticalCenter: parent.verticalCenter; right: windowButtons.left; rightMargin: Ui.sp(12) }
    }

    IconButton {
        id: troubleButton
        visible: bar.trouble
        anchors { verticalCenter: parent.verticalCenter; right: bell.left; rightMargin: Ui.sp(6) }
        size: "top"
        iconName: "circle-alert"
        destructive: true
        tip: qsTr("Error")
        onClicked: bar.troubleRequested()
    }

    Chip {
        id: privateChip
        objectName: "privateViewing"
        visible: App.playlist.privateViewing
        anchors { verticalCenter: parent.verticalCenter; right: troubleButton.visible ? troubleButton.left : bell.left; rightMargin: Ui.sp(8) }
        iconName: "eye-off"
        label: qsTr("Private")
        checked: true
        interactive: true
        onClicked: App.playlist.privateViewing = false
        // takes the press, or the bar under it would start a move
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: privateChip.clicked()
        }
        Tip {
            visible: privateChip.hovered
            text: qsTr("What you play stays out of History, progress, trackers and Discord. Click to end private viewing.")
        }
    }

    Skinned {
        anchors { verticalCenter: parent.verticalCenter; left: windowButtons.left; leftMargin: -Ui.sp(5) }
        width: windowButtons.width - Ui.sp(4)
        height: Ui.sp(32)
        part: "Dots"
        control: bar
    }
    Row {
        id: windowButtons
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        layoutDirection: Qt.RightToLeft
        HoverHandler { id: groupHandler }
        Repeater {
            model: [
                { dotColor: "#ed6a5e", borderColor: "#a83f35" },
                { dotColor: "#61c554", borderColor: "#36832b" },
                { dotColor: "#f4bf4f", borderColor: "#a87a1c" }
            ]
            // takes the press, or the bar under it would start a move or count a double-click
            delegate: MouseArea {
                id: windowButton
                required property var modelData
                required property int index
                readonly property string action: index === 0 ? qsTr("Close")
                                               : index === 1 ? (Ui.maximised ? qsTr("Restore") : qsTr("Maximise"))
                                                             : qsTr("Minimise")
                readonly property string glyph: index === 0 ? "x" : index === 1 ? (Ui.maximised ? "copy" : "square") : "minus"
                function activate() {
                    if (index === 0)      bar.closeRequested()
                    else if (index === 1) bar.maximiseToggled()
                    else                  bar.minimiseRequested()
                }
                // Close reaches on into the corner
                readonly property real beyond: index === 0 ? Ui.sp(14) : 0
                width: dot.width + Ui.sp(9) + beyond
                height: bar.height
                hoverEnabled: true
                onClicked: activate()
                Accessible.role: Accessible.Button
                Accessible.name: action
                Accessible.onPressAction: activate()

                Rectangle {
                    id: dot
                    anchors { centerIn: parent; horizontalCenterOffset: -windowButton.beyond / 2 }
                    width: Ui.sp(15)
                    height: width
                    radius: width / 2
                    color: windowButton.modelData.dotColor
                    border { width: 1; color: windowButton.modelData.borderColor }
                    AppIcon {
                        anchors.centerIn: parent
                        name: windowButton.glyph
                        size: Ui.sp(9)
                        color: Qt.alpha(Theme.ink, 0.75)
                        opacity: groupHandler.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
                    }
                }
                Tip {
                    visible: windowButton.containsMouse
                    text: windowButton.action
                }
            }
        }
    }
}
