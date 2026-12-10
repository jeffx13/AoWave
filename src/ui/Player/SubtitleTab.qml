pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    readonly property var subtitles: root.player.subtitles
    signal editorReleased()
    signal searchRequested()

    function showPicked() {
        for (let i = 0; i < list.count; ++i)
            if ((list.itemAtIndex(i) as PickRow)?.chosen) return cards.reveal(list.itemAtIndex(i))
    }
    onVisibleChanged: if (visible) Qt.callLater(root.showPicked)
    Component.onCompleted: Qt.callLater(root.showPicked)

    component Line: ColumnLayout {
        id: line
        required property var subtitle
        required property int number
        readonly property bool on: subtitle.trackId !== 0
        readonly property string moved: Math.abs(subtitle.moved) >= 0.05
                                        ? qsTr("Moved by %1 s to fit").arg((subtitle.moved > 0 ? "+" : "") + subtitle.moved.toFixed(1)) : ""
        Layout.fillWidth: true
        Layout.bottomMargin: Ui.sp(4)
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Ui.sp(36)
            spacing: Ui.sp(10)
            Rectangle {
                implicitWidth: Ui.sp(26)
                implicitHeight: Ui.sp(24)
                color: line.on ? Theme.over.text : "transparent"
                border { width: 1; color: line.on ? Theme.over.text : Theme.over.key }
                opacity: line.on && !root.subtitles.visible ? 0.5 : 1
                Text { anchors.centerIn: parent; text: line.number; color: line.on ? Theme.over.paper : Theme.onOverlayDim; font.pixelSize: Ui.tp(Theme.captionSize) }
            }
            Text {
                id: lineName
                Layout.fillWidth: true
                text: line.on ? line.subtitle.name : line.number === 1 ? qsTr("No subtitle") : qsTr("No second subtitle")
                color: line.on && root.subtitles.visible ? Theme.onOverlay : Theme.onOverlayDim
                font.pixelSize: Ui.tp(Theme.bodySize)
                elide: Text.ElideRight
                HoverHandler { id: nameHover }
                Loader {
                    active: nameHover.hovered && line.on && (lineName.truncated || line.subtitle.detail !== "" || line.moved !== "")
                    sourceComponent: AppToolTip {
                        parent: lineName
                        text: [line.subtitle.name, line.subtitle.detail, line.moved].filter(part => part !== "").join("\n")
                        visible: true
                    }
                }
            }
            IconButton {
                enabled: line.on
                variant: "overlay"
                iconName: "x"
                tip: qsTr("Turn off")
                accessibleName: line.on ? qsTr("Turn off %1").arg(line.subtitle.name) : tip
                onClicked: root.subtitles.pick(line.subtitle.trackId)
            }
        }
        SettingRow {
            enabled: line.on
            label: qsTr("Delay")
            sublabel: line.moved
            DelayBox {
                seconds: line.subtitle.delay
                tip: qsTr("Delay: plus shows it later")
                Accessible.name: qsTr("Subtitle delay")
                Accessible.description: line.subtitle.name
                onMoved: seconds => line.subtitle.delay = seconds
                onUnfocused: root.editorReleased()
            }
        }
    }

    PanelCards {
        id: cards
        PanelCard {
            column: 1
            title: qsTr("On the video")
            icon: "captions"
            Line { subtitle: root.subtitles.first; number: 1 }
            Line { subtitle: root.subtitles.second; number: 2 }
            GridLayout {
                enabled: root.subtitles.second.trackId !== 0
                Layout.fillWidth: true
                Layout.bottomMargin: Ui.sp(4)
                columnSpacing: Ui.sp(8)
                rowSpacing: Ui.sp(8)
                columns: swaps.implicitWidth + blurs.implicitWidth + columnSpacing <= width ? 2 : 1
                AppButton {
                    id: swaps
                    Layout.fillWidth: true
                    leftPadding: Ui.sp(11)
                    secondary: true
                    iconName: "swap"
                    text: qsTr("Swap")
                    tip: qsTr("Swap the two subtitles")
                    onClicked: root.subtitles.swap()
                }
                AppButton {
                    id: blurs
                    Layout.fillWidth: true
                    leftPadding: Ui.sp(11)
                    secondary: true
                    iconName: root.subtitles.blurred ? "eye-off" : "eye"
                    on: root.subtitles.blurred
                    text: qsTr("Blur the second")
                    tip: Ui.tipWithKey(root.subtitles.blurred ? qsTr("Stop blurring it") : qsTr("Blur it until a pause"), "subtitlesBlur")
                    onClicked: root.subtitles.blurred = !root.subtitles.blurred
                }
            }
        }
        PanelCard {
            title: qsTr("Tracks")
            icon: "list"
            note: root.subtitles.count > 0 ? root.subtitles.count : ""
            tools: Row {
                spacing: Ui.sp(8)
                AppSpinner { visible: root.subtitles.looking; running: visible; radius: Ui.sp(7); anchors.verticalCenter: parent.verticalCenter }
                AppButton {
                    compact: true
                    secondary: true
                    iconName: "search"
                    text: qsTr("Search")
                    onClicked: root.searchRequested()
                }
            }
            PickRow {
                Layout.fillWidth: true
                text: qsTr("Off")
                chosen: root.subtitles.first.trackId === 0
                onClicked: root.subtitles.clear()
            }
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                interactive: false
                currentIndex: -1
                model: root.subtitles
                delegate: PickRow {
                    id: track
                    required property string name
                    required property var model
                    required property var trackId
                    required property int slot
                    required property bool failed
                    readonly property bool mayElide: true
                    width: list.width
                    text: name
                    detail: failed ? qsTr("Could not load, click to try again") : model.detail
                    chosen: slot > 0
                    pale: failed
                    onClicked: root.subtitles.pick(track.trackId)
                    LineButtons {
                        slot: track.slot
                        shown: root.subtitles.visible
                        name: track.name
                        onPicked: slot => root.subtitles.pick(track.trackId, slot)
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(4)
                visible: text !== ""
                text: root.subtitles.search
                wrapMode: Text.Wrap
                color: Theme.onOverlayDim
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
        }
    }
}
