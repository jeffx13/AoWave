pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQml.Models
import App

Rectangle {
    id: quickSearch

    property bool open: false
    signal searched(string query)
    signal actionRequested(string id)
    signal showRequested(string link, string provider, string title)
    signal settingRequested(string at)
    property var findSettings: null
    // filled as a word is typed, since a binding would follow every row of Settings
    property var settingsFound: []
    function lookInSettings() {
        const q = qsField.text.trim().toLowerCase()
        settingsFound = q !== "" && findSettings ? findSettings(q) : []
    }

    color: Theme.pal.scrim
    // visible as soon as it opens, as keys on something unseen go back to the page
    visible: open || opacity > 0.01
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
    onOpenChanged: if (open) { qsField.text = ""; selected = 0; mouseAt = Qt.point(-1, -1); ++openCount; qsField.forceActiveFocus() }

    property int selected: 0
    property int openCount: 0
    readonly property int visibleRows: Math.min(8, Math.floor((height * 5 / 6 - Ui.sp(130)) / rowHeight))
    readonly property int rowHeight: Ui.sp(35)
    readonly property int effectiveSelected: selected >= 0 ? selected : matches.length - 1
    property point mouseAt
    function reveal() { resultList.positionViewAtIndex(effectiveSelected, ListView.Contain) }

    // built before Ui.mpv exists; a throwing binding stays undefined
    readonly property bool hasPlayback: Ui.mpv !== null && Ui.mpv !== undefined
                                        && Ui.mpv.duration > 0
    readonly property string currentShowLink: (App.show && App.show.link) ? App.show.link : ""
    readonly property bool canMigrate: {
        void quickSearch.openCount
        return currentShowLink !== "" && App.library.entryForLink(currentShowLink).valid
    }

    readonly property bool danmakuOn: Ui.mpv && Ui.mpv.hasDanmaku ? Ui.mpv.danmakuShown : App.settings.danmakuEnabled

    readonly property var actions: [
        { id: "markWatched",  icon: "check",         label: qsTr("Mark current episode watched or unwatched"),
          keys: "seen complete unwatched", when: quickSearch.hasPlayback },
        { id: "toggleDanmaku", icon: quickSearch.danmakuOn ? "danmaku-off" : "danmaku",
          label: quickSearch.danmakuOn ? qsTr("Hide danmaku") : qsTr("Show danmaku"),
          keys: "comments bullet toggle on off", when: true },
        { id: "danmakuSettings", icon: "sliders-horizontal", label: qsTr("Danmaku settings"),
          keys: "comments opacity speed", when: true },
        { id: "privateViewing", icon: App.playlist.privateViewing ? "eye" : "eye-off",
          label: App.playlist.privateViewing ? qsTr("End private viewing") : qsTr("Private viewing"),
          keys: "incognito history hide", when: true },
        { id: "migrate",      icon: "arrow-right-left", label: qsTr("Migrate to another provider…"),
          keys: "switch source", when: quickSearch.canMigrate },
        { id: "openMpvConf",  icon: "file",          label: qsTr("Open mpv.conf"),
          keys: "config player", when: true },
        { id: "openSettings", icon: "file",          label: qsTr("Open settings.ini"),
          keys: "config ini", when: true },
        { id: "gotoBrowse",  icon: "compass",       label: qsTr("Go to Browse"), shortcut: "pageSearch",
          keys: "search latest popular sites", when: true, page: MainWindow.Browse },
        { id: "gotoDetails",  icon: "details",       label: qsTr("Go to Details"), shortcut: "pageInfo",
          keys: "episodes info", when: App.show.exists, page: MainWindow.Details },
        { id: "gotoLibrary",  icon: "library",       label: qsTr("Go to Library"), shortcut: "pageLibrary",
          keys: "watching planned completed", when: true, page: MainWindow.Library },
        { id: "gotoPlayer",   icon: "video",         label: qsTr("Go to Player"), shortcut: "pagePlayer",
          keys: "video watch", when: Ui.mpv !== null && Ui.mpv !== undefined, page: MainWindow.Player },
        { id: "gotoDownloads", icon: "download",     label: qsTr("Go to Downloads"), shortcut: "pageDownloads",
          keys: "queue", when: true, page: MainWindow.Downloads },
        { id: "gotoHistory",  icon: "history",       label: qsTr("Go to History"), shortcut: "pageHistory",
          keys: "recent watched", when: true, page: MainWindow.History },
        { id: "gotoLogs",     icon: "scroll-text",   label: qsTr("Go to Logs"), shortcut: "pageLogs",
          keys: "errors warnings debug", when: true, page: MainWindow.Logs },
        { id: "gotoSettings", icon: "settings",      label: qsTr("Go to Settings"), shortcut: "pageSettings",
          keys: "options preferences", when: true, page: MainWindow.Settings },
        { id: "pickTonight", icon: "dices",          label: qsTr("What shall I watch?"),
          keys: "pick random tonight choose planned", when: true },
        { id: "connectTracker", icon: "synced",      label: qsTr("Connect a watch list"),
          keys: "anilist mal trakt kitsu simkl bangumi sign in", when: true },
        { id: "reloadEpisode", icon: "refresh-cw",   label: qsTr("Reload current episode"), shortcut: "reload",
          keys: "refresh restart", when: quickSearch.hasPlayback }
    ]

    readonly property var commonActions: ["gotoLibrary", "gotoDownloads", "gotoHistory", "gotoSettings",
                                          "toggleDanmaku", "markWatched", "reloadEpisode"]
    DelegateModel {
        id: recentShows
        model: App.library.historyModel
        delegate: Item {}
    }
    function toMatch(a) {
        return { kind: "action", id: a.id, icon: a.icon, label: a.label, tag: a.shortcut ? Ui.keyFor(a.shortcut) : "",
                 page: a.page }
    }

    readonly property var matches: {
        const text = qsField.text.trim()
        const q = text.toLowerCase()
        if (q.length === 0) {
            void quickSearch.openCount
            const recent = []
            for (let i = 0; i < Math.min(5, recentShows.count); ++i) {
                const show = recentShows.items.get(i).model
                const play = Ui.playLabel(show)
                recent.push({ kind: "show", icon: play !== "" ? "play" : "details", label: show.title,
                              tag: show.playedAt > 0 ? Ui.ago(show.playedAt) : "", link: show.link, provider: show.provider,
                              play: play, watchState: show.watchState })
            }
            return recent.concat((quickSearch.actions || [])
                .filter(a => a.when && quickSearch.commonActions.indexOf(a.id) >= 0).map(quickSearch.toMatch))
        }
        const rank = label => {
            const name = label.toLowerCase()
            if (name.startsWith(q)) return 0
            if (name.split(/[\s\-:\u00b7]+/).some(word => word.startsWith(q))) return 1
            return name.indexOf(q) >= 0 ? 2 : 3
        }
        const found = (quickSearch.actions || [])
            .filter(a => a.when && (a.label.toLowerCase().indexOf(q) >= 0 || (a.keys || "").indexOf(q) >= 0))
            .map(quickSearch.toMatch)
        for (const show of App.library.findShows(text, 5)) {
            const play = show.watchState !== "notStarted" ? Ui.playLabel(show) : ""
            found.push({ kind: "show", icon: play !== "" ? "play" : show.libraryType >= 0 ? "library" : "history", label: show.title,
                         tag: show.libraryType >= 0 ? Ui.libraryTypeNames[show.libraryType] : qsTr("History"),
                         link: show.link, provider: show.provider, play: play, watchState: show.watchState })
        }
        const noted = App.keepsakes.findNotes(text, 3).filter(show => !found.some(one => one.link === show.link))
            .map(show => ({ kind: "show", icon: "pencil", label: show.text, tag: show.title, link: show.link, provider: show.provider, title: show.title }))
        // Qt's sort shuffles entries that rank alike, so their order breaks the tie
        const closest = list => list.map((entry, at) => ({ entry: entry, at: at, rank: rank(entry.label) }))
                                    .sort((a, b) => a.rank - b.rank || a.at - b.at).map(ranked => ranked.entry)
        for (const setting of closest(quickSearch.settingsFound).slice(0, 4)) {
            const key = setting.page === "shortcuts"
            found.push({ kind: "setting", icon: setting.icon, label: key ? qsTr("Change key: %1").arg(setting.label) : setting.label,
                         tag: key ? "" : setting.card, at: setting.at })
        }
        return closest(found).concat(noted, [{ kind: "search", icon: "search", tag: "",
                                        label: qsTr("Search in AoWave for \u201c%1\u201d").arg(text) }])
    }

    function run(index, page = false) {
        const match = matches[index]
        if (!match) return
        quickSearch.open = false
        // a folder or a pasted video has no Details, so it plays, as History plays it
        if (match.kind === "show" && (match.play && !page || match.provider === "")) App.resumeFromHistory(match.link, match.watchState === "finished")
        else if (match.page !== undefined) Ui.showPage(match.page)
        else if (match.kind === "action") quickSearch.actionRequested(match.id)
        else if (match.kind === "show") quickSearch.showRequested(match.link, match.provider, match.title ?? match.label)
        else if (match.kind === "setting") quickSearch.settingRequested(match.at)
        else quickSearch.searched(qsField.text)
    }

    MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: quickSearch.open = false; onWheel: {} }
    // or the pointer would be the one of the page under it
    Place.pointer: Qt.ArrowCursor

    Item {
        id: sheet
        readonly property real pad: Ui.sp(14)
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: parent.height / 6 }
        width: Math.min(Ui.sp(500), quickSearch.width - 80)
        height: hint.y + hint.height + pad

        PopupBack { anchors.fill: parent; dialog: true }
        MouseArea { anchors.fill: parent; onWheel: {} }

        AppTextField {
            id: qsField
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: sheet.pad; leftMargin: Ui.sp(Theme.look.dialog.quickSide) }
            height: Ui.sp(46)
            iconName: "search"
            placeholderText: qsTr("Search or type a command")
            onTextChanged: {
                quickSearch.selected = 0
                quickSearch.lookInSettings()
            }
            Keys.onReturnPressed: event => quickSearch.run(quickSearch.effectiveSelected, event.modifiers & Qt.ShiftModifier)
            Keys.onEnterPressed: event => quickSearch.run(quickSearch.effectiveSelected, event.modifiers & Qt.ShiftModifier)
            Keys.onDownPressed: if (quickSearch.matches.length > 0) {
                quickSearch.selected = Math.min(quickSearch.effectiveSelected + 1, quickSearch.matches.length - 1)
                quickSearch.reveal()
            }
            Keys.onUpPressed: {
                quickSearch.selected = Math.max(quickSearch.effectiveSelected - 1, qsField.text.trim() === "" ? 0 : -1)
                quickSearch.reveal()
            }
            function step(by) {
                const count = quickSearch.matches.length
                if (count === 0) return
                quickSearch.selected = (quickSearch.effectiveSelected + by + count) % count
                quickSearch.reveal()
            }
            Keys.onTabPressed: step(1)
            Keys.onBacktabPressed: step(-1)
            onUnfocused: quickSearch.open = false
        }

        ListView {
            id: resultList
            anchors { left: qsField.left; right: qsField.right; top: qsField.bottom; topMargin: Ui.sp(10) }
            // where the rule goes after recent shows, -1 while typing, which mixes shows and actions
            readonly property int ruled: qsField.text.trim() !== "" ? -1
                : quickSearch.matches.findIndex((match, at) => at > 0 && match.kind === "action" && quickSearch.matches[at - 1].kind === "show")
            readonly property real ruleHeight: Ui.sp(15)
            // one height whatever matches, so the box stands still while it is typed in
            height: quickSearch.visibleRows * quickSearch.rowHeight + ruleHeight
            clip: contentHeight > height + 1
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
            model: quickSearch.matches
            ScrollBar.vertical: AppScrollBar {}

            delegate: Item {
                id: actionItem
                required property var modelData
                required property int index
                readonly property bool selected: quickSearch.effectiveSelected === index
                readonly property bool ruled: resultList.ruled === index
                width: resultList.width - (resultList.interactive ? Ui.sp(Theme.scrollbarGutter) : 0)
                height: quickSearch.rowHeight + (ruled ? resultList.ruleHeight : 0)
                Accessible.role: Accessible.ListItem
                Accessible.name: actionItem.modelData.tag ? actionItem.modelData.label + ", " + actionItem.modelData.tag
                                                          : actionItem.modelData.label
                Accessible.selected: selected

                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onPointChanged: {
                        const at = point.scenePosition
                        if (!hovered) return
                        // the first is where the pointer already rested, which picks nothing
                        if (quickSearch.mouseAt.x >= 0 && (at.x !== quickSearch.mouseAt.x || at.y !== quickSearch.mouseAt.y))
                            quickSearch.selected = actionItem.index
                        quickSearch.mouseAt = at
                    }
                }
                TapHandler { acceptedModifiers: Qt.NoModifier; onTapped: quickSearch.run(actionItem.index) }
                TapHandler { acceptedModifiers: Qt.ShiftModifier; onTapped: quickSearch.run(actionItem.index, true) }

                Loader {
                    id: rule
                    active: actionItem.ruled
                    width: parent.width
                    height: resultList.ruleHeight
                    sourceComponent: Skinned { part: "MenuRule"; control: rule }
                }

                MenuRow {
                    id: ground
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: quickSearch.rowHeight
                    hot: actionItem.selected
                }
                Row {
                    id: line
                    anchors { fill: ground; leftMargin: Ui.sp(12); rightMargin: Ui.sp(12) }
                    spacing: Ui.sp(11)
                    readonly property real room: width - rowIcon.width - 2 * spacing
                    AppIcon {
                        id: rowIcon
                        anchors.verticalCenter: parent.verticalCenter
                        name: actionItem.modelData.icon
                        size: Ui.sp(16)
                        color: ground.ink
                        opacity: 0.85
                    }
                    Text {
                        id: nameText
                        anchors.verticalCenter: parent.verticalCenter
                        width: line.room - (keyCap.visible ? keyCap.width : tagText.width)
                        elide: Text.ElideRight
                        text: actionItem.modelData.label
                        color: ground.ink
                        font.pixelSize: Ui.tp(Theme.bodySize)
                    }
                    Item {
                        id: keyCap
                        visible: actionItem.modelData.kind === "action" && actionItem.modelData.tag !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(Ui.sp(24), keyText.implicitWidth + Ui.sp(12))
                        height: Ui.sp(23)
                        ChipBack { anchors.fill: parent; cap: true; interactive: false; visible: !actionItem.selected }
                        Rectangle { visible: actionItem.selected; anchors.fill: parent; color: "transparent"; border { width: 1; color: Qt.alpha(ground.ink, 0.6) } }
                        Text {
                            id: keyText
                            anchors.centerIn: parent
                            text: actionItem.modelData.tag
                            color: ground.ink
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                    }
                    Text {
                        id: tagText
                        visible: !keyCap.visible
                        anchors.verticalCenter: parent.verticalCenter
                        // gives way to a longer name, down to a quarter
                        width: Math.min(implicitWidth, Math.max(line.room - nameText.implicitWidth, line.room / 4))
                        elide: Text.ElideRight
                        text: actionItem.modelData.tag
                        color: actionItem.selected ? ground.ink : Theme.textMuted
                        opacity: actionItem.selected ? 0.8 : 1
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
            }
        }

        Text {
            id: hint
            anchors { top: resultList.bottom; topMargin: Ui.sp(4); horizontalCenter: parent.horizontalCenter }
            readonly property string play: quickSearch.matches[quickSearch.effectiveSelected]?.play ?? ""
            text: play !== "" ? qsTr("Enter: %1 · Shift+Enter: its page").arg(play) : qsTr("Enter to open · ↑↓ to choose")
            color: Theme.textMuted
            font.pixelSize: Ui.tp(Theme.captionSize)
        }
    }
}
