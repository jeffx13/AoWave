pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    property string kind: "video"
    property var    trackModel: null

    readonly property bool isSubs: kind === "subs"
    // danmaku holds the first slot while it shows, so one subtitle sits beside it
    readonly property bool danmakuPrimary: player.danmakuSubId !== 0 && player.primarySubId === player.danmakuSubId
    readonly property bool twoSubs: player.primarySubId !== 0 && player.secondarySubId !== 0 && !danmakuPrimary

    function centerCurrent() {
        if (listView.model) listView.positionViewAtIndex(listView.currentIndex, ListView.Center)
    }

    PanelListView {
        id: listView
        anchors { top: parent.top; left: parent.left; right: parent.right; bottom: trackFooter.visible ? trackFooter.top : parent.bottom; margins: 8 }
        // subtitles keep their Off row, which says it already
        emptyText: root.isSubs ? "" : root.kind === "audio" ? qsTr("No audio tracks") : qsTr("No tracks")

        model: root.trackModel
        currentIndex: model ? model.currentIndex : -1

        header: Item {
            width: listView.width - 8
            height: root.isSubs ? 40 + (twoNote.visible ? twoNote.implicitHeight + 4 : 0) : 0
            visible: root.isSubs

            Text {
                id: twoNote
                visible: root.danmakuPrimary
                anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 14 }
                text: qsTr("Turn danmaku off to show two subtitles")
                color: Theme.onOverlayDim
                font.pixelSize: Ui.sp(Theme.captionSize)
                wrapMode: Text.Wrap
            }

            Rectangle {
                id: offRow
                readonly property bool active: (root.player.primarySubId === 0 || root.danmakuPrimary)
                                               && root.player.secondarySubId === 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                height: 36
                radius: 10
                color: active            ? Theme.accentSoft
                     : offHover.hovered  ? Theme.overlayLine : "transparent"

                Text {
                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 14 }
                    text: qsTr("Off")
                    color: offRow.active ? Theme.onOverlayAccent : Theme.onOverlayMuted
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.bold: offRow.active
                }
                AppIcon {
                    anchors { verticalCenter: parent.verticalCenter; right: parent.right; rightMargin: 12 }
                    visible: offRow.active
                    name: "check"
                    size: 16
                    color: Theme.onOverlayAccent
                }
                HoverHandler { id: offHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.player.clearSubs() }
            }
        }

        onModelChanged: if (model) Qt.callLater(root.centerCurrent)

        delegate: AbstractButton {
            id: trackBtn
            required property string name
            required property int index
            required property bool locked
            required property var trackId
            readonly property bool isDanmaku: root.isSubs && root.player.danmakuSubId !== 0
                                              && trackId === root.player.danmakuSubId
            readonly property int  primary:   root.isSubs && listView.model ? listView.model.currentIndex : -1
            readonly property int  secondary: root.isSubs && listView.model ? listView.model.secondaryIndex : -1
            readonly property int  slotNumber: index === primary   ? 1
                                             : index === secondary ? 2 : 0
            readonly property bool isCurrent: root.isSubs ? slotNumber > 0 : index === listView.currentIndex
            // a picked subtitle stays picked while subtitles are hidden
            readonly property bool shown: !root.isSubs || root.player.subVisible

            width: listView.width - 8
            // danmaku has its own switch
            visible: !isDanmaku
            height: isDanmaku ? 0 : 44
            focusPolicy: Qt.NoFocus

            onClicked: {
                if (trackBtn.locked) {
                    const site = App.playlist.nowPlaying().provider
                    const account = site ? App.providers.accounts.find(entry => entry.label.startsWith(site)) : null
                    Ui.root.showWarning(qsTr("%1 is for members only.").arg(trackBtn.name), site,
                                        account && account.signedIn ? "" : "openAccounts")
                    return
                }
                switch (root.kind) {
                case "video": root.player.setVideoIndex(index); break
                case "audio": root.player.setAudioIndex(index); break
                case "subs":
                    if (trackBtn.slotNumber === 1) root.player.setPrimarySub(0)
                    else if (trackBtn.slotNumber === 2 && !root.twoSubs) root.player.setSecondarySub(0)
                    else root.player.setSubIndex(index)
                    break
                }
            }

            background: PanelRow {
                current: trackBtn.isCurrent
                hovered: trackBtn.hovered
            }

            contentItem: RowLayout {
                spacing: 10

                Chip {
                    id: secondChip
                    visible: root.isSubs && trackBtn.hovered && trackBtn.slotNumber !== 2 && !root.danmakuPrimary
                    Layout.leftMargin: 4
                    label: "2"
                    filled: secondHover.hovered
                    HoverHandler { id: secondHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.player.setSubIndex(trackBtn.index, true) }
                    Loader {
                        active: secondHover.hovered
                        sourceComponent: AppToolTip { parent: secondChip; text: qsTr("Use as secondary subtitle"); visible: true }
                    }
                }

                Rectangle {
                    visible: root.twoSubs && trackBtn.isCurrent
                    Layout.leftMargin: 4
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    radius: 5
                    color: Qt.alpha(Theme.accent, 0.22)
                    border.color: Theme.accent
                    border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: trackBtn.slotNumber === 2 ? "2" : "1"
                        color: Theme.onOverlayAccent
                        font.pixelSize: Ui.sp(Theme.captionSize)
                        font.bold: true
                    }
                }

                Item {
                    Layout.leftMargin: 10
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16

                    Rectangle {
                        anchors.centerIn: parent
                        width: 8
                        height: 8
                        radius: 4
                        color: trackBtn.isCurrent && trackBtn.shown ? Theme.onOverlaySuccess : Theme.onOverlayFaint
                    }

                    Rectangle {
                        visible: trackBtn.isCurrent && trackBtn.shown
                        anchors.centerIn: parent
                        width: 16
                        height: 16
                        radius: 8
                        color: Theme.successSoft
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: trackBtn.name
                    font.pixelSize: Ui.sp(Theme.bodySize)
                    elide: Text.ElideRight
                    color: trackBtn.locked ? Theme.onOverlayFaint
                         : trackBtn.isCurrent || trackBtn.hovered ? Theme.onOverlay : Theme.onOverlayDim
                }

                Chip {
                    visible: trackBtn.locked
                    label: qsTr("Members")
                    Layout.rightMargin: 10
                }

                AppIcon {
                    visible: trackBtn.isCurrent
                    name: "check"
                    size: 18
                    color: trackBtn.shown ? Theme.onOverlaySuccess : Theme.onOverlayFaint
                    Layout.rightMargin: 10
                }
            }

            scale: trackBtn.down ? 0.97 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.dur(80) } }
        }
    }

    ColumnLayout {
        id: trackFooter
        visible: root.isSubs || root.kind === "audio"
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 8 }
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.preferredHeight: 1
            color: Theme.overlayLine
        }

        SettingRow {
            visible: root.isSubs
            label: qsTr("Show subtitles")
            AppSwitch {
                anchors.verticalCenter: parent.verticalCenter
                focusPolicy: Qt.NoFocus
                checked: root.player.subVisible
                onToggled: root.player.subVisible = checked
            }
        }

        PanelSlider {
            visible: root.isSubs
            label: qsTr("Sub delay")
            from: -60; to: 60; stepSize: 0.1
            snapMode: Slider.SnapAlways
            unitSuffix: "s"; decimals: 1
            value: root.player.subDelay
            resetValue: 0
            onMoved: (v) => root.player.subDelay = v
        }

        PanelSlider {
            visible: root.kind === "audio"
            label: qsTr("Audio delay")
            from: -10; to: 10; stepSize: 0.05
            snapMode: Slider.SnapAlways
            unitSuffix: "s"; decimals: 2
            value: root.player.audioDelay
            resetValue: 0
            onMoved: (v) => root.player.audioDelay = v
        }
    }
}
