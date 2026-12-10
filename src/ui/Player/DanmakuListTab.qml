pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    signal editorReleased()
    signal findRequested()
    readonly property bool byTime: !root.player.danmakuList.byLikes
    // the comment shown last; -1 before the first one and by likes
    property int firedRow: -1
    // the row whose buttons the pointer is on
    property Item usedRow: null
    readonly property Shades pal: Ui.shadesOf(root)

    function focusSearch() { list.focusSearch() }
    // from mpv's exact time and again as the next comment shows, since time changes each whole second
    function findFired() {
        nextTimer.stop()
        if (!root.visible) return
        const now = root.player.preciseTime()
        const next = root.player.danmakuList.rowAt(now)
        root.firedRow = next < 0 ? -1 : next - 1
        const due = root.player.danmakuList.timeAt(next)
        if (due < 0 || root.player.state !== MpvPlayer.Playing) return
        nextTimer.interval = Math.max(50, (due - now) * 1000 / Math.max(0.1, root.player.speed))
        nextTimer.start()
    }
    // a second early, so the comment is still on its way in
    function seekTo(seconds) { root.player.seek(Math.max(0, seconds - 1)) }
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
        Qt.callLater(findFired)
    }
    Component.onCompleted: root.player.danmakuList.setShown(root, visible)
    Component.onDestruction: root.player?.danmakuList.setShown(root, false)
    onByTimeChanged: findFired()
    Timer { id: nextTimer; onTriggered: root.findFired() }
    Connections {
        target: root.player
        function onTimeChanged() { root.findFired() }
        function onMpvStateChanged() { root.findFired() }
        function onSpeedChanged() { root.findFired() }
    }
    Connections {
        target: root.player.danmakuList
        function onCountChanged() { Qt.callLater(root.findFired) }
    }

    ColumnLayout {
        anchors { fill: parent; bottomMargin: Ui.sp(10) }
        spacing: Ui.sp(8)

        Item {
            id: heat
            Layout.fillWidth: true
            Layout.preferredHeight: Ui.sp(23)
            enabled: buckets.length > 0 && root.player.duration > 0
            opacity: enabled ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
            readonly property var buckets: root.player.danmakuHeat
            readonly property real passed: root.player.time / Math.max(1, root.player.duration)
            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Busy moments")

            Row {
                anchors.fill: parent
                Repeater {
                    model: heat.buckets
                    delegate: Item {
                        id: bucket
                        required property real modelData
                        required property int index
                        width: heat.width / Math.max(1, heat.buckets.length)
                        height: heat.height
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.max(1, parent.width - 1)
                            height: Math.max(2, parent.height * bucket.modelData)
                            color: bucket.index < heat.passed * heat.buckets.length ? root.pal.lit : Qt.alpha(root.pal.text, 0.28)
                        }
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => root.player.seek(mouse.x / width * root.player.duration)
            }
        }

        FollowList {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: root.player.danmakuList
            searchName: qsTr("Search danmaku")
            inTime: root.byTime
            nowRow: root.byTime && count > 0 ? Math.max(0, root.firedRow) : -1
            held: root.usedRow !== null || lineMenu.up
            noneIcon: "danmaku"
            none: qsTr("No danmaku")
            noneAction: root.player.danmakuList.total === 0 ? qsTr("Find danmaku") : ""
            summary: {
                const all = root.player.danmakuList
                return all.total === 0 ? "" : qsTr("%L1 danmaku").arg(all.total - all.hiddenCount)
            }
            onEditorReleased: root.editorReleased()
            onNoneActed: root.findRequested()
            onTimeOrderAsked: root.player.danmakuList.byLikes = false
            // the sidebar's and the panel's lists share one search
            query: root.player.danmakuList.query
            onQueryChanged: root.player.danmakuList.query = query
            tools: IconButton {
                enabled: root.player.danmakuLiked.length > 0
                iconName: root.byTime ? "clock" : "thumbs-up"
                active: !root.byTime
                tip: !enabled ? qsTr("No site here counts likes") : root.byTime ? qsTr("Most liked") : qsTr("By time")
                onClicked: root.player.danmakuList.byLikes = root.byTime
            }
            footTools: AppButton {
                readonly property bool shows: root.player.danmakuList.showHidden
                visible: root.player.danmakuList.hiddenCount > 0
                flat: true
                fontSize: Theme.captionSize
                iconName: shows ? "eye" : "eye-off"
                text: qsTr("%L1 hidden").arg(root.player.danmakuList.hiddenCount)
                tip: shows ? qsTr("Hide hidden") : qsTr("Show hidden")
                onClicked: root.player.danmakuList.showHidden = !shows
            }

            delegate: ListRow {
                id: line
                required property int index
                required property double time
                required property string text
                required property color colour
                required property int likes
                required property bool hidden

                implicitWidth: ListView.view.width
                implicitHeight: Math.max(Ui.sp(36), lineRow.implicitHeight + Ui.sp(12))
                lined: !Theme.look.plainRows
                current: line.index === root.firedRow
                hovered: lineHover.hovered
                opacity: line.hidden ? 0.45 : 1
                Accessible.role: Accessible.ListItem
                Accessible.name: Ui.timeText(line.time) + " " + line.text
                                 + (line.likes > 0 ? ", " + qsTr("Likes: %L1").arg(line.likes) : "")

                RowLayout {
                    id: lineRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                              leftMargin: Ui.sp(9); rightMargin: Ui.sp(9) }
                    spacing: Ui.sp(12)

                    TimeCode {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: Ui.sp(1)
                        text: Ui.timeText(line.time)
                        color: line.current ? line.ink : root.pal.sub
                        pixelSize: Ui.tp(Theme.captionSize)
                    }
                    Text {
                        Layout.fillWidth: true
                        text: line.text
                        textFormat: Text.PlainText
                        color: line.ink
                        font.pixelSize: Ui.tp(Theme.bodySize)
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                    // white is every comment's default, so only a chosen colour shows its dot
                    Rectangle {
                        visible: line.colour.r < 1 || line.colour.g < 1 || line.colour.b < 1
                        implicitWidth: Ui.sp(7)
                        implicitHeight: implicitWidth
                        radius: width / 2
                        color: line.colour
                    }
                    Row {
                        visible: line.likes > 0
                        spacing: Ui.sp(5)
                        AppIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "thumbs-up"
                            size: Ui.sp(Theme.captionSize)
                            color: line.current ? line.ink : root.pal.sub
                        }
                        Text {
                            text: App.results.viewsText(line.likes, App.settings.uiLanguage)
                            color: line.current ? line.ink : root.pal.sub
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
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
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    sourceComponent: Rectangle {
                        implicitWidth: toolRow.implicitWidth + Ui.sp(8)
                        implicitHeight: line.height - 1
                        color: root.pal.paper
                        HoverHandler { onHoveredChanged: root.usedRow = hovered ? line : null }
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
                                iconName: "ban"
                                tip: qsTr("Block")
                                onClicked: root.block(line.text)
                            }
                        }
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: {
                        const menu = lineMenu.made()
                        menu.text = line.text
                        menu.popup()
                    }
                }
            }
        }
    }

    Later {
        id: lineMenu
        anchors.fill: parent
        AppMenu {
            id: lineActions
            modal: true
            property string text: ""
            Action {
                text: qsTr("Copy")
                icon.name: "copy"
                onTriggered: App.copyToClipboard(lineActions.text)
            }
            Action {
                text: qsTr("Block")
                icon.name: "ban"
                onTriggered: root.block(lineActions.text)
            }
        }
    }
}
