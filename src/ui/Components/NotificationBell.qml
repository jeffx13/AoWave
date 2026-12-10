pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

IconButton {
    id: bell
    iconName: "bell"
    active: centerPopup.up
    size: "top"
    tip: qsTr("Notifications")
    onClicked: centerPopup.made().toggle()

    // level with the top and pulsing down, as the bell nearly fills the title bar
    CountBadge {
        id: unseen
        readonly property real reach: picture !== "" ? Math.round(height * Theme.look.badge.newsOut) : 0
        anchors { top: parent.top; right: parent.right; rightMargin: reach > 0 ? -Ui.sp(10) : -5 }
        transformOrigin: Item.Top
        news: true
        rim: Ui.film ? "transparent" : Theme.pal.badgeRim
        count: App.library.unseenNotifications
        // and has a light edge, or it is lost on a ground of its own colour
        Loader {
            z: -1
            anchors { fill: parent; margins: -unseen.reach - 2 }
            active: unseen.reach > 0 && unseen.visible
            sourceComponent: Tinted { source: Theme.art(unseen.picture); ink: Theme.pal.deepInk }
        }
    }

    function follow(entry) {
        const kept = Ui.bellActions[entry.id]
        if (entry.kind === "message" && !kept) return
        centerPopup.kept?.close()
        if (kept) {
            kept.run()
        } else if (entry.kind === "episode" || entry.kind === "tracker") {
            App.openShowInfo(entry.link, entry.provider, entry.title)
        } else if (entry.kind === "provider") {
            Ui.root.openSettings("providers")
        } else if (entry.kind === "missed") {
            App.library.refreshAllUnwatched(entry.link.split("\n"))
        } else if (entry.kind === "downloads") {
            App.downloads.list.setOpen(entry.link, true)
            Ui.gotoPage(MainWindow.Downloads)
        } else {
            App.playlist.openUrl(Ui.fileUrl(entry.link), true)
        }
    }

    Later {
        id: centerPopup
        anchors.fill: parent
        AppPopup {
            id: center
            toggledByParent: true
            readonly property Shades pal: overlay ? Theme.over : Theme.pal
            x: bell.width - width
            y: bell.height + Ui.sp(8) + Ui.hang
            width: Ui.sp(390)
            padding: Ui.sp(12)
            focus: true
            onAboutToShow: {
                entries.clear()
                reload()
            }
            onOpened: App.library.markNotificationsSeen()

            // an entry shown stays as it is, so what was new is still marked and the list keeps its place
            ListModel { id: entries }
            function reload() {
                const all = App.library.notifications()
                for (let i = entries.count - 1; i >= 0; --i)
                    if (!all.some(n => n.id === entries.get(i).entry.id)) entries.remove(i)
                all.forEach((n, i) => {
                    if (i >= entries.count || entries.get(i).entry.id !== n.id) entries.insert(i, { entry: n })
                })
            }
            function dismiss(entry, index, refocus) {
                App.library.removeNotification(entry.id)
                if (refocus) Qt.callLater(() => {
                    const at = Math.min(index, entryList.count - 1)
                    // with none left the keys stay in the bell, not with the page behind it
                    if (at < 0) return center.contentItem.forceActiveFocus()
                    entryList.positionViewAtIndex(at, ListView.Contain)
                    entryList.itemAtIndex(at)?.forceActiveFocus()
                })
            }

            Connections {
                target: App.library
                enabled: center.visible
                function onNotificationsChanged() {
                    center.reload()
                    App.library.markNotificationsSeen()
                }
            }

            contentItem: ColumnLayout {
                Place.over: center.overlay
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Ui.sp(5)
                    Layout.leftMargin: Ui.sp(8)
                    Layout.rightMargin: Ui.sp(8)
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Notifications")
                        color: center.pal.text
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                    LinkText {
                        visible: entries.count > 0
                        text: qsTr("Clear")
                        onClicked: {
                            const cleared = App.library.clearNotifications(entries.get(0).entry.id)
                            center.close()
                            Ui.offerUndo(qsTr("Notifications cleared."), () => App.library.restoreNotifications(cleared))
                        }
                    }
                }

                ColumnLayout {
                    visible: entries.count === 0
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    Layout.bottomMargin: 14
                    spacing: 6
                    AppIcon {
                        Layout.alignment: Qt.AlignHCenter
                        name: "bell"
                        size: Ui.sp(26)
                        color: center.pal.sub
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("No notifications")
                        color: center.pal.soft
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: qsTr("New episodes, finished downloads and tracker problems show up here.")
                        color: center.pal.sub
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }

                ListView {
                    id: entryList
                    visible: count > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(contentHeight, Ui.sp(365))
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: entries
                    ScrollBar.vertical: AppScrollBar { id: entryBar }

                    delegate: ListRow {
                        id: entryRow
                        required property var entry
                        required property int index
                        width: entryList.width - (entryBar.size < 1 ? Ui.sp(Theme.scrollbarGutter) : 0)
                        height: entryCol.implicitHeight + Ui.sp(18)
                        hovered: entryHover.hovered
                        keyed: activeFocus
                        activeFocusOnTab: true
                        readonly property var kept: Ui.bellActions[entryRow.entry.id]
                        // the shows a refresh missed, a line each
                        readonly property bool missed: entryRow.entry.kind === "missed"
                        readonly property bool followable: entryRow.entry.kind !== "message" || kept !== undefined
                        Accessible.role: followable ? Accessible.Button : Accessible.StaticText
                        Accessible.name: entryRow.entry.title ? entryRow.entry.title + ". " + entryRow.entry.message
                                                                  : entryRow.entry.message
                        Accessible.onPressAction: bell.follow(entry)
                        Keys.onPressed: event => {
                            const next = entryRow.index + (event.key === Qt.Key_Down ? 1 : event.key === Qt.Key_Up ? -1 : 0)
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                bell.follow(entryRow.entry)
                            } else if (event.key === Qt.Key_Delete) {
                                center.dismiss(entryRow.entry, entryRow.index, true)
                            } else if (next !== entryRow.index && next >= 0 && next < entryList.count) {
                                entryList.positionViewAtIndex(next, ListView.Contain)
                                entryList.itemAtIndex(next).forceActiveFocus()
                            } else {
                                return
                            }
                            event.accepted = true
                        }

                        HoverHandler { id: entryHover; cursorShape: entryRow.followable ? Qt.PointingHandCursor : Qt.ArrowCursor }
                        TapHandler { onTapped: bell.follow(entryRow.entry) }
                        IconButton {
                            anchors { right: parent.right; rightMargin: Ui.sp(4); top: parent.top; topMargin: Ui.sp(6) }
                            size: "small"
                            focusPolicy: Qt.NoFocus
                            iconName: "x"
                            tip: qsTr("Remove")
                            onClicked: center.dismiss(entryRow.entry, entryRow.index, false)
                        }

                        AppIcon {
                            id: entryIcon
                            anchors { left: parent.left; leftMargin: Ui.sp(8); top: parent.top; topMargin: Ui.sp(11) }
                            name: entryRow.entry.kind === "episode" ? "video" : entryRow.entry.kind === "provider" ? "plugin"
                                  : entryRow.entry.kind === "tracker" ? "synced" : entryRow.entry.kind === "message" ? "info"
                                  : entryRow.entry.kind === "missed" ? "circle-alert" : "download"
                            size: Ui.sp(17)
                            color: entryRow.entry.seen ? center.pal.sub
                                   : ["episode", "missed"].includes(entryRow.entry.kind) ? center.pal.news : center.pal.link
                        }
                        Column {
                            id: entryCol
                            anchors { left: entryIcon.right; leftMargin: Ui.sp(12); right: parent.right; rightMargin: Ui.sp(36)
                                      verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Text {
                                width: parent.width
                                text: entryRow.entry.title || entryRow.entry.message
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: center.pal.text
                                font.pixelSize: Ui.tp(Theme.bodySize)
                            }
                            Text {
                                width: parent.width
                                text: (entryRow.missed ? entryRow.entry.message + "\n"
                                       : entryRow.entry.title ? String(entryRow.entry.message).replace(/[.。]$/, "") + " · " : "")
                                      + Ui.ago(entryRow.entry.at)
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                maximumLineCount: entryRow.missed ? 14 : 3
                                elide: Text.ElideRight
                                color: center.pal.sub
                                font.pixelSize: Ui.tp(Theme.captionSize)
                            }
                            AppButton {
                                visible: entryRow.missed || entryRow.kept !== undefined
                                text: entryRow.missed ? qsTr("Try again") : entryRow.kept ? entryRow.kept.text : ""
                                compact: true
                                focusPolicy: Qt.NoFocus
                                onClicked: bell.follow(entryRow.entry)
                            }
                        }
                    }
                }
            }
        }
    }
}
