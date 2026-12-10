pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

IconButton {
    id: bell
    iconName: "bell"
    active: centerPopup.visible
    hoverColor: Qt.alpha(Theme.accent, 0.14)
    iconColor: Theme.textSecondary
    iconHoverColor: Theme.textSecondary
    tip: qsTr("Notifications")
    onClicked: centerPopup.toggle()

    // level with the button's top and pulsing downwards: the bell nearly fills the title bar's height
    CountBadge {
        anchors { top: parent.top; right: parent.right; rightMargin: -5 }
        transformOrigin: Item.Top
        count: App.library.unseenNotifications
    }

    function follow(entry) {
        const kept = Ui.bellActions[entry.id]
        if (entry.kind === "message" && !kept) return
        centerPopup.close()
        if (kept) {
            kept.run()
        } else if (entry.kind === "episode" || entry.kind === "tracker") {
            App.openShowInfo(entry.link, entry.provider, entry.title)
        } else if (entry.kind === "provider") {
            Ui.root.openSettings("providers")
        } else {
            App.playlist.openUrl(Ui.fileUrl(entry.link), true)
            Ui.gotoPage(MainWindow.Player)
        }
    }

    AppPopup {
        id: centerPopup
        toggledByParent: true
        property var entries: []
        property real clearedUpTo: 0
        // ids removed while their Undo is pending
        property var hidden: ({})
        x: bell.width - width
        y: bell.height + 8
        width: 380
        padding: 10
        // so Escape closes it and Tab reaches the rows
        focus: true
        onAboutToShow: {
            entries = []
            reload()
        }
        onOpened: App.library.markNotificationsSeen()

        // an entry keeps the seen flag it was shown with, so what was new stays marked while open
        function reload() {
            const seen = {}
            for (const e of entries) seen[e.id] = e.seen
            entries = App.library.notifications().filter(n => n.id > clearedUpTo && !hidden[n.id])
                                                 .map(n => n.id in seen ? Object.assign(n, { seen: seen[n.id] }) : n)
        }
        function dismiss(entry, index, refocus) {
            const id = entry.id
            hidden[id] = true
            reload()
            Ui.offerUndo(qsTr("Removed a notification."),
                         () => {
                             delete centerPopup.hidden[id]
                             if (centerPopup.visible) centerPopup.reload()
                         },
                         () => {
                             App.library.removeNotification(id)
                             delete centerPopup.hidden[id]
                         })
            Qt.callLater(() => {
                const at = Math.min(index, entryList.count - 1)
                if (at < 0) return
                entryList.positionViewAtIndex(at, ListView.Contain)
                const row = entryList.itemAtIndex(at)
                if (refocus && row) row.forceActiveFocus()
            })
        }

        Connections {
            target: App.library
            enabled: centerPopup.visible
            function onNotificationsChanged() {
                centerPopup.reload()
                App.library.markNotificationsSeen()
            }
        }

        contentItem: ColumnLayout {
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Notifications")
                    color: Theme.textPrimary
                    font.pixelSize: Ui.sp(Theme.bodySize)
                    font.weight: Font.DemiBold
                }
                LinkText {
                    visible: centerPopup.entries.length > 0
                    text: qsTr("Clear")
                    onClicked: {
                        const count = centerPopup.entries.length
                        const newest = centerPopup.entries[0].id
                        Ui.offerUndo(count === 1 ? qsTr("Cleared 1 notification.") : qsTr("Cleared %1 notifications.").arg(count),
                                     () => {
                                         centerPopup.clearedUpTo = 0
                                         if (centerPopup.visible) centerPopup.reload()
                                     },
                                     () => { centerPopup.clearedUpTo = 0; App.library.clearNotifications(newest) })
                        centerPopup.clearedUpTo = newest
                        centerPopup.entries = []
                        centerPopup.close()
                    }
                }
            }

            ColumnLayout {
                visible: centerPopup.entries.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 14
                Layout.bottomMargin: 14
                spacing: 6
                AppIcon {
                    Layout.alignment: Qt.AlignHCenter
                    name: "bell"
                    size: Ui.sp(26)
                    color: Theme.textMuted
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("No notifications")
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.compactSize)
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: qsTr("New episodes, finished downloads and tracker problems show up here.")
                    color: Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.captionSize)
                }
            }

            ListView {
                id: entryList
                visible: count > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, 420)
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: centerPopup.entries
                ScrollBar.vertical: AppScrollBar {}

                delegate: Rectangle {
                    id: entryRow
                    required property var modelData
                    required property int index
                    width: entryList.width
                    height: entryCol.implicitHeight + 16
                    radius: 8
                    color: entryHover.hovered || activeFocus ? Theme.hoverFill : "transparent"
                    activeFocusOnTab: true
                    readonly property var kept: Ui.bellActions[entryRow.modelData.id]
                    readonly property bool followable: entryRow.modelData.kind !== "message" || kept !== undefined
                    Accessible.role: followable ? Accessible.Button : Accessible.StaticText
                    Accessible.name: entryRow.modelData.title ? entryRow.modelData.title + ". " + entryRow.modelData.message
                                                              : entryRow.modelData.message
                    Keys.onPressed: event => {
                        const next = entryRow.index + (event.key === Qt.Key_Down ? 1 : event.key === Qt.Key_Up ? -1 : 0)
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            bell.follow(entryRow.modelData)
                        } else if (event.key === Qt.Key_Delete) {
                            centerPopup.dismiss(entryRow.modelData, entryRow.index, true)
                        } else if (next !== entryRow.index && next >= 0 && next < entryList.count) {
                            entryList.positionViewAtIndex(next, ListView.Contain)
                            entryList.itemAtIndex(next).forceActiveFocus()
                        } else {
                            return
                        }
                        event.accepted = true
                    }

                    HoverHandler { id: entryHover; cursorShape: entryRow.followable ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler { onTapped: bell.follow(entryRow.modelData) }
                    FocusRing { shown: entryRow.activeFocus; outset: -1; radius: entryRow.radius }
                    IconButton {
                        anchors { right: parent.right; rightMargin: 4; top: parent.top; topMargin: 4 }
                        size: "small"
                        visible: entryHover.hovered || entryRow.activeFocus
                        focusPolicy: Qt.NoFocus
                        iconName: "x"
                        tip: qsTr("Remove")
                        onClicked: centerPopup.dismiss(entryRow.modelData, entryRow.index, false)
                    }

                    AppIcon {
                        id: entryIcon
                        anchors { left: parent.left; leftMargin: 8; top: parent.top; topMargin: 10 }
                        name: entryRow.modelData.kind === "episode" ? "tv" : entryRow.modelData.kind === "provider" ? "server"
                              : entryRow.modelData.kind === "tracker" ? "refresh-cw" : entryRow.modelData.kind === "message" ? "info"
                              : "download"
                        size: 17
                        color: entryRow.modelData.seen ? Theme.textMuted : Theme.accent
                    }
                    Column {
                        id: entryCol
                        anchors { left: entryIcon.right; leftMargin: 10; right: parent.right; rightMargin: Ui.sp(32)
                                  verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Text {
                            width: parent.width
                            text: entryRow.modelData.title || entryRow.modelData.message
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Theme.textPrimary
                            font.pixelSize: Ui.sp(Theme.compactSize)
                            font.weight: entryRow.modelData.seen ? Font.Normal : Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            text: (entryRow.modelData.title ? String(entryRow.modelData.message).replace(/\.$/, "") + " · " : "")
                                  + Ui.ago(entryRow.modelData.at)
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            color: Theme.textMuted
                            font.pixelSize: Ui.sp(Theme.captionSize)
                        }
                        AppButton {
                            visible: entryRow.kept !== undefined
                            text: entryRow.kept ? entryRow.kept.text : ""
                            compact: true
                            focusPolicy: Qt.NoFocus
                            onClicked: bell.follow(entryRow.modelData)
                        }
                    }
                }
            }
        }
    }
}
