pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    signal editorReleased()
    // keeps the next comment to appear in the middle until scrolled by hand
    property bool following: true
    readonly property bool byTime: !root.player.danmakuList.byRating
    // the sidebar is too narrow for the order beside the search field
    readonly property bool narrow: width < Ui.sp(520)
    readonly property var sortParts: [{ key: "time", label: qsTr("By time") }, { key: "rating", label: qsTr("By rating") }]
    // the next comment to appear, marked in the list; the count once all have shown, -1 by rating
    property int nextRow: -1
    // the one kept in the middle: the next comment, or the last once all have shown
    readonly property int nowRow: nextRow < 0 ? -1 : Math.min(nextRow, list.count - 1)
    // in the player panel, over the video
    readonly property bool overlay: Ui.inOverlay(root)
    readonly property color textColor: overlay ? Theme.onOverlay : Theme.textPrimary
    readonly property color mutedColor: overlay ? Theme.onOverlayMuted : Theme.textMuted

    // from mpv's exact time and again as that comment shows, since time changes each whole second
    function findNext() {
        nextTimer.stop()
        if (!root.visible) return
        const now = root.player.preciseTime()
        root.nextRow = root.player.danmakuList.rowAt(now)
        const due = root.player.danmakuList.timeAt(root.nextRow)
        if (due < 0 || root.player.state !== MpvPlayer.Playing) return
        nextTimer.interval = Math.max(50, (due - now) * 1000 / Math.max(0.1, root.player.speed))
        nextTimer.start()
    }
    function followNow() {
        root.findNext()
        if (root.nowRow >= 0) list.positionViewAtIndex(root.nowRow, ListView.Center)
    }
    // Back to now is offered only while that comment is off screen
    readonly property bool nowShown: {
        void list.contentY
        void list.height
        const line = root.nowRow >= 0 ? list.itemAtIndex(root.nowRow) : null
        return root.nowRow < 0 || line !== null && line.y + line.height > list.contentY && line.y < list.contentY + list.height
    }
    function follow() {
        root.following = true
        Qt.callLater(root.followNow)
    }
    // a second early, so the comment is still on its way in
    function seekTo(seconds) {
        root.player.seek(Math.max(0, seconds - 1))
        if (root.byTime) root.follow()
    }
    function block(text) {
        const before = App.settings.danmakuBlockWords
        const words = before.split("\n").map(word => word.trim()).filter(word => word !== "")
        const shown = text.trim()
        // a comment written as /text/ would read as a pattern, so it goes in as one matching it literally
        const word = shown.length > 2 && shown.startsWith("/") && shown.endsWith("/")
                     ? "/" + shown.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&") + "/" : shown
        if (word === "" || words.indexOf(word) >= 0) return
        App.settings.danmakuBlockWords = words.concat([word]).join("\n")
        Ui.offerUndo(qsTr("Blocked “%1”.").arg(shown), () => App.settings.danmakuBlockWords = before)
    }

    onVisibleChanged: {
        root.player.danmakuList.setShown(root, visible)
        Qt.callLater(visible && following ? followNow : findNext)
    }
    Component.onCompleted: root.player.danmakuList.setShown(root, visible)
    Component.onDestruction: root.player?.danmakuList.setShown(root, false)
    onByTimeChanged: findNext()
    Timer { id: nextTimer; onTriggered: root.findNext() }
    Connections {
        target: root.player
        // a row under the pointer stays put, so its Copy and Block keep their comment
        function onTimeChanged() {
            if (root.visible && root.following && root.byTime && !listHover.hovered) root.followNow()
            else root.findNext()
        }
        function onMpvStateChanged() { root.findNext() }
        function onSpeedChanged() { root.findNext() }
        // a scroll by hand lasts for its episode
        function onFileLoaded() { root.follow() }
    }

    ColumnLayout {
        // the sidebar's tab strip above sits as far in
        anchors { fill: parent; margins: Ui.sp(12) }
        spacing: 8

        // the busy moments, as the seek bar draws them
        Item {
            id: heat
            Layout.fillWidth: true
            Layout.preferredHeight: 26
            visible: buckets.length > 0 && root.player.duration > 0
            readonly property var buckets: root.player.danmakuHeat
            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Busy moments")

            Row {
                anchors.fill: parent
                Repeater {
                    model: heat.buckets
                    delegate: Item {
                        id: bar
                        required property real modelData
                        width: heat.width / Math.max(1, heat.buckets.length)
                        height: heat.height
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.max(1, parent.width - 1)
                            height: Math.max(2, parent.height * bar.modelData)
                            radius: 1
                            color: Qt.alpha(root.textColor, 0.12 + 0.45 * bar.modelData)
                        }
                    }
                }
            }
            Rectangle {
                x: Math.min(heat.width - width, heat.width * root.player.time / Math.max(1, root.player.duration))
                width: 2
                height: heat.height
                radius: 1
                color: Theme.accent
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    root.player.seek(mouse.x / width * root.player.duration)
                    if (root.byTime) root.follow()
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            AppTextField {
                id: queryField
                Layout.fillWidth: true
                placeholderText: qsTr("Search")
                Accessible.name: qsTr("Search danmaku")
                // the sidebar's and the panel's lists share one search
                text: root.player.danmakuList.query
                showClearButton: true
                fontSize: Theme.compactSize
                onTextChanged: root.player.danmakuList.query = text
                onUnfocused: root.editorReleased()
            }

            Segmented {
                visible: root.player.danmakuRated && !root.narrow
                parts: root.sortParts
                current: root.byTime ? "time" : "rating"
                onPicked: key => root.player.danmakuList.byRating = key === "rating"
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: qsTr("%L1 danmaku").arg(list.count)
                color: root.mutedColor
                font.pixelSize: Ui.sp(Theme.compactSize)
                elide: Text.ElideRight
            }
            Segmented {
                visible: root.player.danmakuRated && root.narrow
                parts: root.sortParts
                current: root.byTime ? "time" : "rating"
                onPicked: key => root.player.danmakuList.byRating = key === "rating"
            }
            Text {
                visible: root.player.danmakuList.hiddenCount > 0
                text: qsTr("Show %L1 hidden").arg(root.player.danmakuList.hiddenCount)
                color: root.mutedColor
                font.pixelSize: Ui.sp(Theme.compactSize)
            }
            AppSwitch {
                visible: root.player.danmakuList.hiddenCount > 0
                focusPolicy: Qt.NoFocus
                checked: root.player.danmakuList.showHidden
                onToggled: root.player.danmakuList.showHidden = checked
                Accessible.name: qsTr("Show %L1 hidden").arg(root.player.danmakuList.hiddenCount)
            }
        }

        Text {
            Layout.fillWidth: true
            visible: list.count === 0
            wrapMode: Text.Wrap
            color: root.mutedColor
            font.pixelSize: Ui.sp(Theme.compactSize)
            text: queryField.text.trim() !== "" ? qsTr("No matches") : qsTr("No danmaku")
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list
                anchors.fill: parent
                clip: true
                model: root.player.danmakuList
                // a drag on the bar moves the list without a flick
                ScrollBar.vertical: AppScrollBar { onPressedChanged: if (pressed) root.following = false }
                onMovementStarted: root.following = false
                onCountChanged: Qt.callLater(root.following && root.byTime && !listHover.hovered ? root.followNow : root.findNext)
                HoverHandler { id: listHover }

                delegate: Rectangle {
                    id: line
                    required property int index
                    required property double time
                    required property string text
                    required property color colour
                    required property int weight
                    required property bool hidden
                    readonly property bool upcoming: line.index === root.nextRow

                    width: ListView.view.width - Ui.sp(Theme.scrollbarGutter)
                    implicitHeight: lineRow.implicitHeight + 10
                    radius: 8
                    color: line.upcoming ? Qt.alpha(Theme.accent, 0.14)
                         : lineHover.hovered ? (root.overlay ? Theme.overlayFillHover : Theme.hoverFill) : "transparent"
                    opacity: line.hidden ? 0.45 : 1
                    Accessible.role: Accessible.ListItem
                    Accessible.name: Ui.timeText(line.time) + " " + line.text

                    RowLayout {
                        id: lineRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                  leftMargin: 8; rightMargin: 8 }
                        spacing: 8

                        TimeCode {
                            Layout.alignment: Qt.AlignTop
                            text: Ui.timeText(line.time)
                            color: line.upcoming ? (root.overlay ? Theme.onOverlayAccent : Theme.textAccent) : root.mutedColor
                            pixelSize: Ui.sp(Theme.captionSize)
                        }
                        Rectangle {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 3
                            // white is every comment's default, so only a chosen colour shows its dot
                            opacity: line.colour.r < 1 || line.colour.g < 1 || line.colour.b < 1 ? 1 : 0
                            implicitWidth: 8
                            implicitHeight: 8
                            radius: 4
                            color: line.colour
                        }
                        Text {
                            Layout.fillWidth: true
                            text: line.text
                            textFormat: Text.PlainText
                            color: root.textColor
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.alignment: Qt.AlignTop
                            visible: !root.byTime && line.weight >= 0
                            text: line.weight
                            color: root.mutedColor
                            font.pixelSize: Ui.sp(Theme.captionSize)
                        }
                    }

                    HoverHandler { id: lineHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: point => {
                            const tools = lineTools.item as Item
                            if (!tools || !tools.contains(tools.mapFromItem(line, point.position)))
                                root.seekTo(line.time)
                        }
                    }
                    // over the line's end while hovered, so its text never rewraps; built only then, as rows come and go
                    Loader {
                        id: lineTools
                        active: lineHover.hovered
                        anchors { right: parent.right; top: parent.top; margins: 3 }
                        sourceComponent: Rectangle {
                            implicitWidth: toolRow.implicitWidth + 4
                            implicitHeight: toolRow.implicitHeight + 4
                            radius: 8
                            color: root.overlay ? Theme.overlayScrim : Theme.surfaceRaised
                            border.color: root.overlay ? Theme.overlayFillHover : Theme.border
                            Row {
                                id: toolRow
                                anchors.centerIn: parent
                                IconButton {
                                    size: "small"
                                    iconName: "copy"
                                    tip: qsTr("Copy")
                                    onClicked: App.copyToClipboard(line.text)
                                }
                                IconButton {
                                    size: "small"
                                    iconName: "eye-off"
                                    tip: qsTr("Block")
                                    onClicked: root.block(line.text)
                                }
                            }
                        }
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: {
                            lineMenu.text = line.text
                            lineMenu.popup()
                        }
                    }
                }
            }

            // over the list, not in it: a ListView's children scroll with its rows
            AppButton {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 8 }
                visible: root.byTime && list.count > 0 && !root.nowShown
                text: qsTr("Back to now")
                compact: true
                focusPolicy: Qt.NoFocus
                onClicked: root.follow()
            }
        }
    }

    AppMenu {
        id: lineMenu
        modal: true
        property string text: ""
        Action {
            text: qsTr("Copy")
            icon.name: "copy"
            onTriggered: App.copyToClipboard(lineMenu.text)
        }
        Action {
            text: qsTr("Block")
            icon.name: "eye-off"
            onTriggered: root.block(lineMenu.text)
        }
    }
}
