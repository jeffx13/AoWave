pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Effects
import App
import QtQuick.Dialogs

Item {
    id: settingsPage
    focus: true

    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier
        if (event.key === Qt.Key_Slash && !ctrl || event.key === Qt.Key_F && ctrl) {
            searchField.forceActiveFocus()
            event.accepted = true
        } else pageKeys.take(event)
    }

    property string query: ""
    onQueryChanged: {
        settingsScroll.contentY = 0
        firstWanted = false
    }
    property var scrolled: ({})
    function turnTo(page) {
        if (query === "") scrolled[category] = settingsScroll.contentY
        category = page
        // set once its cards are there, as a page still too short would lose the place
        settingsScroll.contentY = scrolled[page] ?? 0
    }
    Timer { id: queryLater; interval: 60; onTriggered: settingsPage.query = searchField.text.trim().toLowerCase() } // uilint: ok a pause, not motion
    function clearSearch() {
        searchField.text = ""
        queryLater.stop()
        query = ""
    }
    readonly property real controlWidth: Math.min(Ui.sp(280), rootCol.column * 0.46)
    function fit(needed) { return Math.min(Math.ceil(needed * 4 / controlWidth) * controlWidth / 4, rootCol.column / 2) }

    function matches(texts, q) {
        const all = texts.join("\n").toLowerCase()
        return q.split(/\s+/).every(word => all.includes(word))
    }
    function cardOf(item: Item): SettingsCard {
        for (let p = item ? item.parent : null; p; p = p.parent)
            if (p.settingsCard === true) return p as SettingsCard
        return null
    }
    function hitsIn(item) {
        let hits = 0
        for (const child of item.children)
            hits += child.searchHit === undefined ? hitsIn(child) : child.searchHit || child.foundInside === true ? 1 : 0
        return hits
    }
    readonly property var parts: Array.from(rootCol.children).filter(item => item.isPart === true)
    readonly property bool allBuilt: parts.length > 0 && parts.every(part => part.status === Loader.Ready)
    property bool finding: false
    readonly property bool wholeWanted: query !== "" || finding
    Timer {
        interval: settingsPage.wholeWanted ? 1 : 100 // uilint: ok a pause, not motion
        repeat: true
        running: (settingsPage.wholeWanted || settingsPage.visible) && !settingsPage.allBuilt
        onTriggered: {
            const waiting = settingsPage.parts.filter(part => part.status !== Loader.Ready)
            for (const part of settingsPage.wholeWanted ? waiting.slice(0, 1) : waiting) {
                part.hurried = settingsPage.wholeWanted
                part.searched = true
            }
        }
    }
    // unopened pages are let go before MainWindow gives freed memory back
    Timer {
        interval: 2500 // uilint: ok a pause, not motion
        running: !settingsPage.wholeWanted && !settingsPage.visible && settingsPage.parts.some(part => part.searched && !part.visited)
        onTriggered: { for (const part of settingsPage.parts) part.searched = part.hurried = false }
    }
    function build(category) {
        for (const part of parts) if (part.category === category) part.visited = true
    }
    property bool owing: false
    signal foundMore()
    function doneFinding() {
        finding = false
        owing = false
    }
    property bool firstWanted: false
    onAllBuiltChanged: {
        if (!allBuilt) return
        if (owing) {
            owing = false
            foundMore()
        }
        if (firstWanted) showFirst()
    }

    function eachRow(visit) {
        const walk = item => {
            for (const child of item.children) {
                if (child.isSettingRow === true) visit(child)
                walk(child)
            }
        }
        for (const card of rootCol.cards) walk(card)
    }

    function itemWhere(test) {
        const under = item => {
            for (const child of item.children) {
                const hit = test(child) ? child : under(child)
                if (hit) return hit
            }
            return null
        }
        for (const card of rootCol.cards) {
            const hit = test(card) ? card : under(card)
            if (hit) return hit
        }
        return null
    }

    function find(q) {
        finding = true
        owing = !allBuilt
        const found = []
        eachRow(row => {
            const card = cardOf(row), own = matches(row.searchTexts, q)
            if (!row.shown || !own && !(card?.byTitle && matches([card.title, card.also], q)) || found.some(entry => entry.label === row.label)) return
            found.push({ at: row.label, label: row.label, card: card ? card.title : "", icon: "settings", own: own })
        })
        found.sort((a, b) => b.own - a.own)
        const named = (page, icon, id, name) => found.push({ at: page + "/" + id, page: page, label: name, card: nameOf(page), icon: icon })
        for (const action of keysPart?.actions ?? []) {
            const name = keysPart.names[action.id] ?? action.id
            if (matches([name], q) || (keysPart.bound[action.id] ?? []).some(key => keyLabel(key).toLowerCase() === q))
                named("shortcuts", "keyboard", action.id, name)
        }
        for (const name of App.trackers.names()) if (matches([name], q)) named("trackers", "synced", name, name)
        for (const site of App.providers.ordered) if (matches([site.name], q)) named("providers", "plugin", site.name, site.name)
        return found
    }
    function reveal(at) {
        clearSearch()
        const [page, id] = at.split("/")
        if (page === "shortcuts") {
            category = page
            keysPart.clearFilter()
            showItem(itemWhere(item => item.action?.id === id))
        } else if (page === "trackers") {
            category = page
            showItem(itemWhere(item => item.pendingCode !== undefined && item.name === id))
        } else if (page === "providers") {
            category = page
            openSite(id)
        } else {
            const named = () => itemWhere(item => item.isSettingRow === true && item.label === at)
            let row = named()
            for (const part of parts) {
                if (row) break
                part.visited = true
                row = named()
            }
            const card = cardOf(row)
            if (!card) return
            category = card.category
            for (let item = row; item; item = item.parent) {
                if (item.dragOffset !== undefined) openedSite = item.provider.name
            }
            showItem(row)
        }
    }
    function toFirst() {
        queryLater.stop()
        query = searchField.text.trim().toLowerCase()
        if (query === "") return
        firstWanted = true
        if (allBuilt) showFirst()
    }
    function showFirst() {
        firstWanted = false
        const first = itemWhere(item => item.visible && item.searchHit === true) ?? itemWhere(item => item.visible && item.settingsCard === true)
        if (first) showItem(first)
    }
    // key is a card title or part of one
    function open(which, key) {
        clearSearch()
        category = which
        settingsScroll.contentY = 0
        if (!key || which === "providers" && openAccount(key)) return
        for (const card of rootCol.cards)
            if (card.category === which && card.title.includes(key)) return showItem(card)
    }

    property var testing: ({})
    property var tested: ({})
    property string openedSite: ""
    function openAccount(label) {
        const name = App.providers.ordered.find(provider => provider.account && (provider.name === label || provider.account.label.includes(label)))?.name
        if (name) openSite(name)
        return name !== undefined
    }
    function openSite(name) {
        openedSite = name
        showItem(itemWhere(item => item.dragOffset !== undefined && item.provider.name === name))
    }
    Connections {
        target: App.providers
        function onProviderTested(name, ok, results, elapsedMs, error) {
            const running = Object.assign({}, settingsPage.testing)
            delete running[name]
            settingsPage.testing = running
            const done = Object.assign({}, settingsPage.tested)
            done[name] = { ok: ok, results: results, elapsedMs: elapsedMs, error: error !== "" ? error : qsTr("No results") }
            settingsPage.tested = done
        }
    }
    // layouts arrange only on a shown page, at a frame's polish
    property Item scrollTarget: null
    function showItem(item) {
        const card = item?.settingsCard === true ? item : cardOf(item)
        if (card?.topic) pickTopic(card.category, card.topic)
        scrollTarget = item
        Window.window?.update()
    }
    function takeKeys(item) {
        const first = item.nextItemInFocusChain(true)
        for (let p = first; p; p = p.parent)
            if (p === item) return first.forceActiveFocus(Qt.ShortcutFocusReason)
    }
    Connections {
        target: settingsPage.Window.window
        enabled: settingsPage.visible && settingsPage.scrollTarget !== null
        // emitted on this thread after the frame's polish
        function onAfterAnimating() {
            const item = settingsPage.scrollTarget
            settingsPage.scrollTarget = null
            pageKeys.scrollTo(item.mapToItem(settingsScroll.contentItem, 0, 0).y - banner.height - Ui.sp(48))
            settingsPage.takeKeys(item)
            flash.cover(item)
        }
    }

    readonly property var trackLanguages: [
        ["en", "English"], ["ja", "日本語"], ["zh-Hans", "简体中文"], ["zh-Hant", "繁體中文"], ["ko", "한국어"],
        ["es", "Español"], ["pt", "Português"], ["fr", "Français"], ["de", "Deutsch"], ["it", "Italiano"],
        ["ru", "Русский"], ["ar", "العربية"], ["id", "Bahasa Indonesia"], ["th", "ไทย"], ["vi", "Tiếng Việt"]
    ]
    function perPress(actions) {
        const keys = keysOf(actions)
        return keys !== "" ? qsTr("Seconds per press of %1").arg(keys) : ""
    }
    function keysOf(actions) {
        let keys = []
        for (const action of actions) keys = keys.concat(App.shortcuts.bindings[action] ?? [])
        return keys.map(keyLabel).join(", ")
    }
    readonly property var keyNames: ({
        ",": qsTr("Comma"), ".": qsTr("Period"), ";": qsTr("Semicolon"), "'": qsTr("Quote"), "-": qsTr("Minus"),
        "=": qsTr("Equals"), "+": qsTr("Plus"), "/": qsTr("Slash"), "\\": qsTr("Backslash"), "[": qsTr("Left bracket"), "]": qsTr("Right bracket")
    })
    // Qt names numpad 5 without Num Lock "Clear"
    function keyLabel(key) {
        const text = String(key)
        return keyNames[text] ?? text.replace(/\bClear$/, "Num 5")
    }
    // what Settings reads, host:port or scheme://[user@]host[:port]
    function addressProblem(text, like) {
        const address = text.trim()
        if (address === "") return ""
        const match = /^(?:(?:https?|socks5h?):\/\/)?(?:[^\s@\/]+@)?(?:[\w.-]+|\[[0-9a-fA-F:.]+\])(?::(\d{1,5}))?\/?$/.exec(address)
        return match && (match[1] === undefined || Number(match[1]) <= 65535) ? "" : qsTr("Use an address like %1").arg(like)
    }

    function matchCount(category) {
        let count = 0
        for (const card of rootCol.cards)
            if (card.category === category && card.visible) count += Math.max(1, card.hits)
        return count
    }

    property string category: "general"
    property var topicsPicked: ({})
    readonly property var topics: query === "" ? page.topics ?? [] : []
    readonly property string topic: topics.length > 0 ? topicsPicked[category] ?? topics[0].key : ""
    function pickTopic(category, topic) { topicsPicked = Object.assign({}, topicsPicked, { [category]: topic }) }
    onCategoryChanged: {
        settingsScroll.contentY = scrolled[category] ?? 0
        if (visible) arrive()
    }
    onVisibleChanged: if (visible) arrive()
    function arrive() {
        if (category === "providers") {
            for (const site of App.providers.accounts) site.refreshIfOld()
        } else if (category === "network") {
            App.readToolVersions()
        } else if (category === "trackers") {
            for (const site of App.providers.accounts) site.refreshIfOld()
            App.trackers.checkIfOld()
        } else if (category === "data") {
            App.stored.measure()
        } else if (category === "appearance") {
            shelf = App.keepsakes.covers(24)
        }
    }

    property var shelf: []

    property var leaving: []
    function signOutLater(accounts) {
        const names = accounts.map(account => account.title), phone = accounts.some(account => account.phone)
        const others = accounts.filter(account => !account.phone).map(account => account.title)
        const said = [others.length > 0 ? qsTr("Signed out of %1.").arg(others.join(", ")) : "", phone ? qsTr("Unpaired from the Mangayomi hub.") : ""]
        const back = () => { leaving = leaving.filter(name => !names.includes(name)) }
        leaving = leaving.concat(names)
        Ui.offerUndo(said.filter(part => part !== "").join(" "), back,
                     () => { for (const account of accounts) account.signOut(); back() }, 10000)
    }
    readonly property var signIns: {
        void App.trackers.authenticatedCount
        const found = []
        for (const site of App.providers.accounts)
            if (site.signedIn) found.push({ title: site.label, detail: site.name, signOut: () => site.signOut() })
        for (const name of App.trackers.authenticatedNames())
            found.push({ title: name, detail: "", signOut: () => App.trackers.signOut(name) })
        if (App.mangayomi.paired) found.push({ title: "Mangayomi", detail: "", phone: true, signOut: () => App.mangayomi.unpair() })
        return found.filter(account => !leaving.includes(account.title))
    }

    function deleteStored(kind, name, months, entry) {
        const dropped = App.stored.drop(kind, months, entry ? [entry.id] : [])
        if (dropped === 0) Ui.showInfo(qsTr("Nothing is that old."))
        else Ui.offerStored(entry ? qsTr("Deleted “%1”.").arg(entry.title) : qsTr("%1 deleted.").arg(name), dropped)
    }
    function bytesText(parts) {
        const bytes = App.stored.bytes
        if (bytes.all === undefined) return qsTr("Measuring…")
        const all = parts.reduce((sum, part) => sum + (bytes[part] ?? 0), 0)
        return all > 0 ? Ui.sizeText(all) : ""
    }
    readonly property var choiceNames: ({ tracks: qsTr("Tracks"), skips: qsTr("Skipping"), skipShow: qsTr("Skipping"), skipSearch: qsTr("Skipping"),
                                          skipOffset: qsTr("Skipping"), season: qsTr("Episodes"), reversed: qsTr("Episodes"), subtitles: qsTr("Subtitles") })
    function entryDetail(kind, entry) {
        switch (kind) {
        case "history":    return [entry.file ? qsTr("File") : entry.provider, entry.at > 0 ? Ui.ago(entry.at) : ""]
        case "statistics": return [entry.provider, Ui.spanText(entry.seconds), Ui.airDay(new Date(entry.day + "T00:00:00") / 1000)]
        case "choices":    return entry.server ? [qsTr("Server"), entry.server]
                                               : entry.kinds.map(kind => choiceNames[kind] ?? "").filter((name, at, all) => all.indexOf(name) === at)
        case "sites":      return [entry.bytes > 0 ? Ui.sizeText(entry.bytes) : ""]
        }
        return [entry.detail]
    }

    property var discardingOutbox: []
    readonly property var waitingServices: Object.keys(App.library.syncOutboxCounts).filter(name => !discardingOutbox.includes(name))
    function discardOutbox(service, name) {
        discardingOutbox = discardingOutbox.concat([service])
        const release = () => { discardingOutbox = discardingOutbox.filter(name => name !== service) }
        Ui.offerUndo(qsTr("Discarded the updates waiting for %1.").arg(name), release,
                     () => { App.library.clearSyncOutbox(service); release() })
    }

    readonly property var keyParts: [
        { card: "playback", name: qsTr("Playback"), icon: "play-circle", side: 0 },
        { card: "episodes", name: qsTr("Episodes and chapters"), icon: "list-video", side: 1 },
        { card: "sound", name: qsTr("Sound and speed"), icon: "volume-2", side: 0 },
        { card: "subtitles", name: qsTr("Subtitles and danmaku"), icon: "captions", side: 1 },
        { card: "picture", name: qsTr("Picture"), icon: "image", side: 0 },
        { card: "window", name: qsTr("Window and panels"), icon: "maximize", side: 1 },
        { card: "files", name: qsTr("Files and links"), icon: "folder-open", side: 1 },
        { card: "browse", name: qsTr("Browse"), icon: "compass", side: 0 },
        { card: "pages", name: qsTr("Pages"), icon: "layout-grid", side: 1 },
        { card: "everywhere", name: qsTr("Everywhere"), icon: "keyboard", side: 0 }
    ]
    readonly property var keysPart: shortcutsPart.status === Loader.Ready ? (shortcutsPart.item as Group)?.lead ?? null : null

    readonly property var groups: [
        [ { id: "general", icon: "settings", name: qsTr("General"), holds: qsTr("Language, Windows, updates"), scenes: ["general", "about"] },
          { id: "appearance", icon: "palette", name: qsTr("Look"), holds: qsTr("Theme, paintings, sizes"),
            topics: [{ key: "theme", label: qsTr("Theme"), icon: "palette" }, { key: "size", label: qsTr("Size"), icon: "maximize" },
                     { key: "secrets", label: qsTr("Book of secrets"), icon: "sparkles" }] } ],
        [ { id: "player", icon: "video", name: qsTr("While watching"), holds: qsTr("Playback, skipping, picture") },
          { id: "audio", icon: "captions", name: qsTr("Sound and text"), holds: qsTr("Audio, subtitles, search") },
          { id: "danmaku", icon: "danmaku", name: qsTr("Danmaku"), holds: qsTr("How many, look, filters"),
            topics: [{ key: "look", label: qsTr("Look"), icon: "palette" }, { key: "filters", label: qsTr("Filters"), icon: "ban" }] } ],
        [ { id: "providers", icon: "plugin", name: qsTr("Sites"), holds: qsTr("Order, sign-ins, tests") },
          { id: "trackers", icon: "user", name: qsTr("Accounts"), holds: qsTr("Phone, watch lists, Discord") },
          { id: "data", icon: "folder-open", name: qsTr("Files and data"), holds: qsTr("Downloads, backup, clean up"), scenes: ["data", "downloads"],
            topics: [{ key: "downloads", label: qsTr("Downloads and backup"), icon: "download" }, { key: "kept", label: qsTr("Your data"), icon: "save" }] },
          { id: "network", icon: "globe", name: qsTr("Network and tools"), holds: qsTr("Proxy, relay, yt-dlp, log") } ]
    ]
    readonly property var keysPage: ({ id: "shortcuts", icon: "keyboard", name: qsTr("Keyboard shortcuts") })
    readonly property bool keysShown: query === "" && category === keysPage.id
    readonly property var categories: groups.reduce((pages, group) => pages.concat(group), [])
    readonly property var page: category === keysPage.id ? keysPage : categories.find(page => page.id === category) ?? categories[0]
    function saidOf(category) {
        switch (category) {
        case "general":    return ["English", "简体中文", "繁體中文", "日本語", "한국어"][["en", "zh_CN", "zh_TW", "ja", "ko"].indexOf(App.settings.uiLanguage)] ?? ""
        case "appearance": return Theme.look.label
        case "player":     return Ui.qualityName(App.settings.maxHeight)
        case "audio":      return trackLanguages.find(language => language[0] === App.settings.audioLanguage)?.[1] ?? ""
        case "danmaku":    return App.settings.danmakuEnabled ? qsTr("On") : qsTr("Off")
        case "providers":  return App.providers.ordered.filter(provider => provider.enabled).length
        case "trackers":   return App.trackers.authenticatedCount > 0 ? App.trackers.authenticatedCount : ""
        case "data":       return App.stored.bytes.all > 0 ? Ui.sizeText(App.stored.bytes.all) : ""
        }
        return ""
    }
    function nameOf(category) { return (category === keysPage.id ? keysPage : categories.find(page => page.id === category))?.name ?? "" }
    function goTo(id, found) {
        const searched = query !== ""
        if (searched) build(id)
        const hit = found > 0 ? rootCol.cards.find(card => card.category === id && card.visible) : null
        if (hit) return showItem(hit)
        if (!searched) {
            if (category !== id) turning.turn(() => turnTo(id))
            return
        }
        clearSearch()
        category = id
    }
    property bool walking: false
    function walk(by) {
        turning.turn(() => {
            const at = keysShown ? (by > 0 ? -1 : 0) : categories.findIndex(page => page.id === category)
            walking = true
            turnTo(categories[Math.max(0, Math.min(categories.length - 1, at + by))].id)
            walking = false
        })
    }

    Later {
        id: runtimeDialog
        FileDialog {
            id: runtimeDialogBox
            title: qsTr("JavaScript runtime")
            nameFilters: [qsTr("Deno or Node (deno.exe node.exe)")]
            onAccepted: App.useJsRuntime(selectedFile)
        }
    }

    readonly property string copyFilter: qsTr("Copies made by AoWave") + " (*.aowave)"
    Later {
        id: saveCopyDialog
        FileDialog {
            id: saveCopyDialogBox
            title: qsTr("Save a copy")
            fileMode: FileDialog.SaveFile
            defaultSuffix: "aowave"
            nameFilters: [settingsPage.copyFilter]
            onAccepted: App.stored.saveCopy(selectedFile)
            function ask() {
                selectedFile = currentFolder + "/" + encodeURIComponent("AoWave " + Qt.formatDate(new Date(), "yyyy-MM-dd") + ".aowave")
                open()
            }
        }
    }
    Later {
        id: readCopyDialog
        FileDialog {
            id: readCopyDialogBox
            title: qsTr("Read a copy back")
            nameFilters: [settingsPage.copyFilter]
            onAccepted: Ui.offerStored(qsTr("Read %1 back.").arg(Ui.localPath(selectedFile).split(/[\\/]/).pop()), App.stored.readCopy(selectedFile))
        }
    }

    readonly property string backupFilter: qsTr("Backups made by Mangayomi") + " (*.backup)"
    Later {
        id: saveBackupDialog
        FileDialog {
            id: saveBackupDialogBox
            title: qsTr("Save a backup")
            fileMode: FileDialog.SaveFile
            defaultSuffix: "backup"
            nameFilters: [settingsPage.backupFilter]
            onAccepted: App.stored.saveBackup(selectedFile)
            // Mangayomi knows its files by this name
            function ask() {
                selectedFile = currentFolder + "/mangayomi_" + Qt.formatDate(new Date(), "yyyy-MM-dd") + ".backup"
                open()
            }
        }
    }
    Later {
        id: readBackupDialog
        FileDialog {
            id: readBackupDialogBox
            title: qsTr("Open a backup")
            nameFilters: [settingsPage.backupFilter]
            onAccepted: {
                const read = App.stored.readBackup(selectedFile)
                if (read.message) Ui.offerStored(read.message, read.dropped)
            }
        }
    }

    Later {
        id: ageMenu
        anchors.fill: parent
        AppMenu {
            id: ageMenuBox
            modal: true
            property string kind
            property string name
            function ask(button, kind, name) {
                ageMenuBox.kind = kind
                ageMenuBox.name = name
                toggleFrom(button, button.width - implicitWidth, button.height + 4)
            }
            Action { text: qsTr("Older than a month"); onTriggered: settingsPage.deleteStored(ageMenuBox.kind, ageMenuBox.name, 1) }
            Action { text: qsTr("Older than half a year"); onTriggered: settingsPage.deleteStored(ageMenuBox.kind, ageMenuBox.name, 6) }
            Action { text: qsTr("Older than a year"); onTriggered: settingsPage.deleteStored(ageMenuBox.kind, ageMenuBox.name, 12) }
            TextMenu.Separator {}
            Action {
                property bool destructive: true
                text: qsTr("Everything")
                onTriggered: settingsPage.deleteStored(ageMenuBox.kind, ageMenuBox.name, 0)
            }
        }
    }

    Later {
        id: downloadDirDialog
        FolderDialog {
            id: downloadDirDialogBox
            currentFolder: Ui.fileUrl(App.settings.downloadDir)
            onAccepted: App.settings.downloadDir = Ui.localPath(selectedFolder)
        }
    }

    component ThemeTile: AbstractButton {
        id: tile
        required property var modelData
        readonly property bool chosen: App.settings.themeName === modelData.name || (App.settings.themeName === "surprise" && Theme.look.name === modelData.name)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        text: modelData.label
        Accessible.description: modelData.line
        Accessible.checkable: true
        Accessible.checked: chosen
        onClicked: App.settings.themeName = modelData.name
        Keys.onPressed: event => Ui.clickOnEnter(event, tile)
        readonly property url picture: "qrc:/App/resources/themes/" + modelData.name + "/theme.webp"
        readonly property real tall: Ui.sp(Theme.look.settings.swatch)
        implicitHeight: tileWords.y + tileWords.height + Ui.sp(10)
        background: Skinned { id: tileLook; part: "Choice"; control: tile }
        contentItem: Item {
            Column {
                id: tileWords
                readonly property real side: tileLook.skin?.inset || Ui.sp(12)
                anchors { left: parent.left; right: parent.right; leftMargin: side; rightMargin: side }
                y: tile.tall + Ui.sp(10)
                Text { width: parent.width; text: tile.text; color: tileLook.skin?.ink ?? Theme.textPrimary; font.pixelSize: Ui.tp(Theme.look.settings.swatchName) }
                Text {
                    width: parent.width
                    text: tile.modelData.line
                    color: tileLook.skin?.ink ?? Theme.textPrimary
                    opacity: 0.75
                    font.pixelSize: Ui.tp(Theme.captionSize)
                    wrapMode: Text.Wrap
                }
            }
        }
        Place.pointer: Qt.PointingHandCursor
        FocusRing { shown: tile.visualFocus; outset: Ui.sp(7) }
    }

    component Once: Loader {
        property bool wanted: false
        active: false
        visible: wanted
        onWantedChanged: if (wanted) active = true
    }

    component SignInForm: ColumnLayout {
        id: signInForm
        required property string name
        required property string way
        required property Shades pal
        spacing: Ui.sp(10)
        function focusFirst() { (idField.visible && idField.text.trim() === "" ? idField : secretField).forceActiveFocus() }
        function signIn() {
            if (way !== "app") {
                if (idField.visible && idField.text.trim() === "") return idField.forceActiveFocus()
                if (secretField.text === "") return secretField.forceActiveFocus()
                App.trackers.signIn(name, idField.text, secretField.text)
                secretField.clear()
                return
            }
            App.trackers.setClientId(name, idField.text)
            App.trackers.setClientSecret(name, secretField.text)
            if (App.trackers.canAuthenticate(name)) App.trackers.authenticate(name)
            else idField.forceActiveFocus()
        }
        RowLayout {
            spacing: 6
            CardHint {
                id: signInHint
                color: signInForm.pal.sub
                readonly property string redirect: (text.match(/http:\/\/127\.0\.0\.1:\d+|urn:[\w:.-]*\w/) ?? [""])[0]
                text: App.trackers.registrationHint(signInForm.name)
            }
            IconButton {
                size: "small"
                Layout.alignment: Qt.AlignTop
                visible: signInHint.redirect !== ""
                iconName: "copy"
                tip: qsTr("Copy %1").arg(signInHint.redirect)
                onClicked: App.copyToClipboard(signInHint.redirect)
            }
        }
        AppTextField {
            id: idField
            Layout.fillWidth: true
            visible: signInForm.way !== "key"
            text: App.trackers.clientId(signInForm.name)
            placeholderText: signInForm.way === "app" ? qsTr("%1 client ID").arg(signInForm.name) : qsTr("E-mail")
            onEditingFinished: if (signInForm.way === "app") App.trackers.setClientId(signInForm.name, text)
        }
        AppTextField {
            id: secretField
            Layout.fillWidth: true
            visible: signInForm.way !== "app" || App.trackers.takesClientSecret(signInForm.name)
            secret: true
            text: App.trackers.clientSecret(signInForm.name)
            placeholderText: signInForm.way === "app" ? qsTr("%1 client secret (optional)").arg(signInForm.name)
                           : signInForm.way === "key" ? qsTr("Access token") : qsTr("Password")
            onEditingFinished: if (signInForm.way === "app") App.trackers.setClientSecret(signInForm.name, text)
            onAccepted: signInForm.signIn()
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            AppButton {
                readonly property string page: App.trackers.registrationUrl(signInForm.name)
                visible: page !== ""
                text: signInForm.way === "key" ? qsTr("Get token") : qsTr("Open app page")
                secondary: true
                onClicked: Qt.openUrlExternally(page)
            }
            Item { Layout.fillWidth: true }
            AppButton {
                text: qsTr("Sign in")
                onClicked: signInForm.signIn()
            }
        }
    }

    component Group: Item {
        property var lead: null
    }

    component Part: Loader {
        id: part
        readonly property bool isPart: true
        property string category
        default property Component body
        readonly property bool current: settingsPage.category === category
        property bool visited: false
        property bool searched: false
        property bool hurried: false
        active: current || visited || searched
        asynchronous: !current && !visited && !hurried
        // cards still being made would show at the top
        visible: status === Loader.Ready
        sourceComponent: part.body
        onCurrentChanged: if (current) visited = true
        onActiveFocusChanged: if (activeFocus) visited = true
        Component.onCompleted: if (current) visited = true
    }

    component GroupBox: AppCheckBox {
        id: groupBox
        required property int state_
        signal picked(bool on)
        tristate: true
        checkState: state_
        nextCheckState: function() { return checkState === Qt.Checked ? Qt.Unchecked : Qt.Checked }
        onClicked: {
            picked(checkState === Qt.Checked)
            checkState = Qt.binding(() => groupBox.state_)
        }
    }

    component RowGround: ListRow {
        required property Item row
        readonly property SettingsCard card: row["card"]
        property bool own: card !== null && row.parent === card.column
        parent: card
        z: -1
        visible: own && row.visible
        x: card?.margin ?? 0
        y: own ? card.column.y + row.y - card.gap / 2 : 0
        width: (card?.width ?? 0) - x * 2
        height: row.height + (card?.gap ?? 0)
        last: own && card.lastRow === row
        hovered: own && card.pointerY >= Math.max(0, y) && card.pointerY < y + height
    }

    component KeyCap: Item {
        id: cap
        property string key
        property string of
        property bool listening: false
        signal picked()
        signal dropped(bool keyed)
        implicitWidth: capChip.implicitWidth
        implicitHeight: capChip.implicitHeight
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Delete && event.key !== Qt.Key_Backspace) return
            event.accepted = true
            dropped(true)
        }
        HoverHandler { id: capHover; margin: Ui.sp(8) }
        Chip {
            id: capChip
            label: settingsPage.keyLabel(cap.key)
            Accessible.name: cap.of + ", " + label
            cap: true
            interactive: true
            onClicked: cap.picked()
        }
        Once {
            wanted: !cap.listening && (capHover.hovered || capChip.activeFocus)
            x: cap.width - width + Ui.sp(7)
            y: -Ui.sp(7)
            sourceComponent: Rectangle {
                implicitWidth: Ui.sp(17)
                implicitHeight: implicitWidth
                radius: width / 2
                color: Theme.pal.deep
                border { width: 1; color: Theme.pal.deepInk }
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Remove") + " " + capChip.Accessible.name
                Accessible.onPressAction: cap.dropped(true)
                AppIcon { anchors.centerIn: parent; name: "x"; size: Ui.sp(11); color: Theme.pal.deepInk }
                // a MouseArea keeps the press from the key below
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cap.dropped(false)
                }
            }
        }
    }

    component SettingRow: LabeledRow {
        id: settingRow
        readonly property bool isSettingRow: true
        property bool shown: true
        property var options: []
        property string also: ""
        Layout.minimumHeight: Ui.controlHeight
        readonly property var searchTexts: [label, sublabel, more, also].concat(options)
        readonly property SettingsCard card: settingsPage.cardOf(settingRow)
        readonly property Item ground: RowGround { row: settingRow }
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        visible: shown && (settingsPage.query === "" || searchHit || (card !== null && card.titleHit))
        highlight: searchHit ? settingsPage.query : ""
    }

    component SettingSlider: LabeledSlider {
        id: settingSlider
        readonly property bool isSettingRow: true
        property bool shown: true
        property var options: []
        property string also: ""
        Layout.minimumHeight: Ui.controlHeight
        readonly property var searchTexts: [label, sublabel, more, also].concat(options)
        readonly property SettingsCard card: settingsPage.cardOf(settingSlider)
        readonly property Item ground: RowGround { row: settingSlider }
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        visible: shown && (settingsPage.query === "" || searchHit || (card !== null && card.titleHit))
        highlight: searchHit ? settingsPage.query : ""
        opacity: enabled ? 1 : 0.42
        sliderWidth: settingsPage.controlWidth - columnSpacing - valueWidth
    }

    component SettingBlock: ColumnLayout {
        id: block
        readonly property bool isSettingRow: true
        property bool lined: true
        property string label
        property bool shown: true
        property var options: []
        property string also: ""
        readonly property var searchTexts: [label, also].concat(options)
        readonly property SettingsCard card: settingsPage.cardOf(block)
        readonly property Item ground: RowGround { row: block; own: card !== null && block.lined && block.parent === card.column }
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        Layout.fillWidth: true
        spacing: 10
        visible: shown && (settingsPage.query === "" || searchHit || (card !== null && card.titleHit))
    }

    component SettingsCard: Item {
        id: card
        readonly property bool settingsCard: true
        property string title
        property string icon
        property string category
        property string topic: ""
        readonly property string page: settingsPage.nameOf(category)
        property string also: ""
        property bool byTitle: true
        readonly property bool titleHit: settingsPage.query !== "" && settingsPage.matches(byTitle ? [title, page, also] : [page], settingsPage.query)
        readonly property bool whole: settingsPage.query === "" || titleHit
        property int hits: settingsPage.query === "" ? 0 : settingsPage.hitsIn(cardCol)
        property bool shown: true
        readonly property bool listed: shown && (settingsPage.query !== "" ? titleHit || hits > 0
                                                 : category === settingsPage.category && (topic === "" || topic === settingsPage.topic))
        visible: listed
        property int side: 0
        property bool across: false
        property bool boxed: false
        // data, not children, as Connections cannot assign to a QQuickItem list
        default property alias content: cardCol.data
        property alias items: cardHead.items
        property bool headed: true
        property bool plain: false
        readonly property Measures.OfSheet cut: Theme.look.settings.sheet
        readonly property real gap: Ui.sp(16)
        readonly property real margin: boxed ? Ui.sp(20) : plain ? 0 : Ui.sp(cut.side)
        readonly property real sheetTop: cut.inside || !cardHead.visible ? 0 : cardHead.y + cardHead.height + Ui.sp(10)
        width: across ? rootCol.width : rootCol.column
        height: implicitHeight
        implicitHeight: cardCol.y + cardCol.implicitHeight + (boxed ? Ui.sp(13) : gap / 2 + (plain ? 0 : Ui.sp(cut.foot)))

        readonly property Item column: cardCol
        readonly property Item lastRow: {
            let last = null
            for (const child of cardCol.children) if (child.isSettingRow === true && child.visible) last = child
            return last
        }
        readonly property real pointerY: cardHover.hovered ? cardHover.point.position.y : -1
        Loader { z: -2; active: card.boxed; anchors.fill: parent; sourceComponent: Card {} }
        Skinned { z: -2; visible: !card.plain; y: card.sheetTop; width: card.width; height: card.height - y; part: "Sheet"; control: card }
        HoverHandler { id: cardHover }

        ColumnLayout {
            id: cardCol
            x: card.margin
            y: card.boxed ? Ui.sp(13) : card.plain || cardHead.visible && !card.cut.inside ? 0 : Ui.sp(card.cut.top)
            width: card.width - x * 2
            spacing: card.gap
            Heading {
                id: cardHead
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(4)
                Layout.bottomMargin: Ui.sp(2 + (card.plain || card.cut.inside ? 0 : card.cut.top))
                Layout.leftMargin: card.cut.inside || card.boxed ? 0 : -card.margin
                Layout.rightMargin: Layout.leftMargin
                ruled: !card.boxed || settingsPage.query === ""
                visible: text !== "" && (card.headed || settingsPage.query !== "") && !settingsPage.topics.some(topic => topic.label === card.title)
                iconName: card.icon
                readonly property string placed: card.page + " · " + card.title
                TextMetrics { id: placedWords; font { family: Ui.fontFamily; pixelSize: Ui.tp(cardHead.size) } text: cardHead.placed }
                text: card.title === card.page ? (settingsPage.query === "" ? "" : card.page)
                      : settingsPage.query === "" || placedWords.advanceWidth + Ui.sp(card.icon === "" ? 24 : 54) > cardCol.width ? card.title : placed
            }
        }
    }

    component HeadSwitch: RowLayout {
        id: headSwitch
        readonly property bool isSettingRow: true
        property string label
        property string sublabel
        property string reason: ""
        property bool shown: true
        property alias checked: headFlip.checked
        readonly property var searchTexts: [label, sublabel]
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        signal toggled(bool on)
        spacing: Ui.sp(14)
        HoverHandler { id: headHover }
        GridLayout {
            columns: headReason.visible && headReason.implicitWidth + headLabel.implicitWidth + Ui.sp(280) > rootCol.width ? 1 : 2
            columnSpacing: headSwitch.spacing
            rowSpacing: 0
            Text {
                id: headReason
                visible: !headSwitch.enabled && text !== ""
                Layout.alignment: Qt.AlignRight
                text: headSwitch.reason
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
            Text {
                id: headLabel
                Layout.alignment: Qt.AlignRight
                text: headSwitch.searchHit ? Ui.marked(headSwitch.label, settingsPage.query) : headSwitch.label
                textFormat: headSwitch.searchHit ? Text.StyledText : Text.PlainText
                color: Theme.textPrimary
                font.pixelSize: Ui.tp(Theme.bodySize)
                OnWords {
                    visible: headSwitch.enabled
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: headFlip.click() }
                }
            }
        }
        AppSwitch { id: headFlip; Accessible.name: headSwitch.label; onToggled: headSwitch.toggled(checked) }
        Tip { visible: headHover.hovered && headSwitch.sublabel !== ""; text: headSwitch.sublabel }
    }

    component RowButtons: GridLayout {
        id: buttons
        property int stacked: 1
        readonly property SettingsCard card: settingsPage.cardOf(buttons)
        readonly property real whole: Array.from(children).reduce((sum, one) => sum + (one.visible ? one.implicitWidth + columnSpacing : 0), 0)
        Layout.fillWidth: false
        columns: whole + Ui.sp(50) > (card?.column.width ?? 0) ? stacked : children.length
        columnSpacing: 8
        rowSpacing: Ui.sp(6)
    }

    component CardHint: Text {
        Layout.fillWidth: true
        color: Theme.textMuted
        font.pixelSize: Ui.tp(Theme.metadataSize)
        wrapMode: Text.Wrap
    }

    component SiteAccount: ColumnLayout {
        id: siteCard
        property var site: null
        readonly property SettingsCard card: settingsPage.cardOf(siteCard)
        readonly property bool whole: card !== null && card.whole
        spacing: 10

        AccountSummary {
            visible: siteCard.whole
            account: siteCard.site
            leaving: settingsPage.leaving.includes(siteCard.site.label)
            onSignOutAsked: {
                const site = siteCard.site
                settingsPage.signOutLater([{ title: site.label, signOut: () => site.signOut() }])
            }
        }

        CardHint {
            visible: siteCard.whole && !siteCard.site.signedIn && siteCard.site.loginStatus === ""
            text: siteCard.site.hint
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: siteCard.whole && siteCard.site.loginStatus !== ""
            spacing: 14

            Rectangle {
                Layout.preferredWidth: Ui.sp(148)
                Layout.preferredHeight: Ui.sp(148)
                radius: 8
                color: "white"
                visible: siteCard.site.loginQr !== ""
                Picture {
                    anchors.fill: parent
                    anchors.margins: 4
                    source: siteCard.site.loginQr
                    smooth: false
                    mipmap: false
                    fillMode: Image.PreserveAspectFit
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    text: siteCard.site.loginStatus
                    color: Theme.textPrimary
                    font.pixelSize: Ui.tp(Theme.bodySize)
                    wrapMode: Text.Wrap
                }
                CardHint {
                    text: qsTr("In the Bilibili app, tap the scanner in the top corner of the home screen "
                               + "and scan this code. It expires in three minutes.")
                }
                RowLayout {
                    spacing: 6
                    AppButton {
                        text: qsTr("Copy link for phone")
                        secondary: true
                        onClicked: siteCard.site.copyLoginLink()
                    }
                    AppButton {
                        text: qsTr("Cancel")
                        secondary: true
                        onClicked: siteCard.site.cancelLogin()
                    }
                }
            }
        }

        SettingRow {
            shown: siteCard.site.syncsProgress
            enabled: siteCard.site.signedIn
            reason: qsTr("Needs a signed-in account")
            label: qsTr("Sync progress with Bilibili")
            sublabel: qsTr("Sends your playback position to your account")
            AppSwitch { checked: App.settings.bilibiliSync && enabled; onToggled: App.settings.bilibiliSync = checked }
        }

        Repeater {
            model: siteCard.site.syncsProgress
                   ? settingsPage.waitingServices
                   : []
            delegate: SettingRow {
                id: pendingRow
                required property string modelData
                readonly property int pending: App.library.syncOutboxCounts[modelData] ?? 0
                label: pending === 1 ? qsTr("1 update waiting for %1").arg(siteCard.site.label)
                                     : qsTr("%1 updates waiting for %2").arg(pending).arg(siteCard.site.label)
                sublabel: qsTr("Not accepted yet; sent with the next playback there")
                AppButton {
                    text: qsTr("Discard")
                    secondary: true
                    onClicked: settingsPage.discardOutbox(pendingRow.modelData, siteCard.site.label)
                }
            }
        }
    }

    component StoredRow: SettingBlock {
        id: stored
        property string kind
        property string sublabel
        property string amount
        property string keep
        property bool some: true
        property bool opens: false
        property bool opened: false
        readonly property real keepMiddle: width - keepSwitch.x - keepSwitch.width / 2
        signal acted(Item button)
        signal dropped(var entry)

        options: [sublabel]
        spacing: 8
        onSomeChanged: if (!some) opened = false

        RowLayout {
            spacing: Ui.sp(8)

            LabeledRow {
                Layout.minimumHeight: Ui.controlHeight
                label: stored.label
                sublabel: stored.amount || stored.sublabel
                more: stored.amount !== "" ? stored.sublabel : ""
                highlight: stored.searchHit ? settingsPage.query : ""
            }
            AppSwitch {
                id: keepSwitch
                visible: stored.keep !== ""
                checked: stored.keep !== "" && App.settings[stored.keep] === true
                onToggled: App.settings[stored.keep] = checked
                Accessible.name: stored.label + ", " + qsTr("Keep")
                Tip { visible: keepSwitch.hovered; text: qsTr("Switched off, nothing new is added. What is there stays until you delete it.") }
            }
            IconButton {
                enabled: stored.opens && stored.some
                opacity: enabled ? 1 : stored.opens ? 0.35 : 0
                iconName: stored.opened ? "x" : "eye"
                tip: stored.opened ? qsTr("Close") : qsTr("Look inside")
                accessibleName: tip + " " + stored.label
                onClicked: stored.opened = !stored.opened
            }
            IconButton {
                id: dropButton
                enabled: stored.some && !App.stored.busy
                opacity: enabled ? 1 : 0.35
                iconName: "trash-2"
                destructive: true
                tip: qsTr("Delete")
                accessibleName: tip + " " + stored.label
                onClicked: stored.acted(dropButton)
            }
        }

        Loader {
            Layout.fillWidth: true
            active: stored.opened
            visible: active
            sourceComponent: EntryList { row: stored }
        }
    }

    component Swatch: Item {
        id: swatch
        required property var modelData
        required property int index
        property bool legend: false
        Skinned { anchors.fill: parent; part: "Swatch"; control: swatch }
    }

    component EntryList: Item {
        id: list
        property StoredRow row: null
        property var loaded: []
        readonly property string wanted: entryFilter.text.trim().toLowerCase()
        readonly property var entries: wanted === "" ? loaded : loaded.filter(entry => entry.title.toLowerCase().includes(wanted))

        function reload() {
            if (!row) return
            const at = entryView.contentY, current = entryView.currentIndex
            loaded = App.stored.list(row.kind)
            entryView.forceLayout()
            entryView.contentY = at
            entryView.returnToBounds()
            entryView.currentIndex = Math.min(current, entries.length - 1)
        }
        function drop(index) {
            if (index < 0 || index >= entries.length || App.stored.busy) return
            entryView.currentIndex = index
            row.dropped(entries[index])
        }
        Component.onCompleted: reload()
        Connections {
            target: App.stored
            function onCountsChanged() { Qt.callLater(list.reload) }
            function onBytesChanged() { Qt.callLater(list.reload) }
        }

        implicitHeight: entryColumn.implicitHeight + Ui.sp(20)
        Card { anchors.fill: parent }

        ColumnLayout {
            id: entryColumn
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Ui.sp(10) }
            spacing: Ui.sp(6)

            AppTextField {
                id: entryFilter
                visible: list.loaded.length > 12 || text !== ""
                Layout.fillWidth: true
                placeholderText: qsTr("Search %1").arg(list.row ? list.row.label : "")
                showClearButton: true
            }
            ListView {
                id: entryView
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, Ui.sp(320))
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                activeFocusOnTab: true
                keyNavigationEnabled: true
                highlightMoveDuration: 0
                model: list.entries.length
                ScrollBar.vertical: AppScrollBar {}
                Keys.onDeletePressed: list.drop(currentIndex)
                delegate: ListRow {
                    id: entryRow
                    required property int index
                    readonly property var entry: list.entries[index] ?? ({ title: "" })
                    width: entryView.width - (entryView.contentHeight > entryView.height ? Ui.sp(Theme.scrollbarGutter) : 0)
                    height: Ui.sp(38)
                    hovered: entryHover.hovered
                    keyed: entryView.activeFocus && ListView.isCurrentItem
                    last: index === entryView.count - 1
                    HoverHandler { id: entryHover }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 4 }
                        spacing: 12
                        Text {
                            Layout.fillWidth: true
                            text: entryRow.entry.title
                            textFormat: Text.PlainText
                            color: Theme.textPrimary
                            font.pixelSize: Ui.tp(Theme.metadataSize)
                            elide: Text.ElideRight
                        }
                        Text {
                            text: entryRow.entry.title === "" || !list.row ? ""
                                  : settingsPage.entryDetail(list.row.kind, entryRow.entry).filter(part => !!part).join(" · ")
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                        IconButton {
                            size: "small"
                            focusPolicy: Qt.NoFocus
                            iconName: "trash-2"
                            destructive: true
                            enabled: !App.stored.busy
                            tip: qsTr("Delete")
                            onClicked: list.drop(entryRow.index)
                        }
                    }
                }
            }
            Text {
                visible: list.entries.length === 0
                Layout.margins: 8
                text: qsTr("No matches")
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
        }
    }

    Item {
        id: rail
        readonly property Measures.OfList cut: Theme.look.settings.list
        readonly property int place: Math.max(0, settingsPage.categories.findIndex(page => page.id === settingsPage.category))
        readonly property real tall: Math.ceil(Ui.tp(Theme.bodySize + Theme.captionSize) * 1.3 + Ui.sp(12))
        readonly property bool told: !compact && railFlick.height >= settingsPage.categories.length * tall + (settingsPage.groups.length - 1) * Ui.sp(cut.rule) + Ui.sp(8)
        readonly property real spare: Math.max(0, height - railFlick.y - railList.y - railList.implicitHeight)
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        readonly property real whole: Math.max(Ui.sp(cut.wide), widest + Ui.sp(cut.left + cut.right + 24 + 30 + 36) + 4)
        readonly property bool compact: settingsPage.width - whole < Ui.sp(560)
        readonly property bool finding: searchField.activeFocus || searchField.text !== ""
        width: compact ? Ui.sp(cut.left + cut.right + 24 + 18 + 12) : whole
        z: compact && finding ? 5 : cut.over > 0 ? 1 : 0
        readonly property real widest: {
            void railMetrics.font
            void holdsMetrics.font
            return settingsPage.categories.reduce((most, page) => Math.max(most, railMetrics.advanceWidth(page.name), holdsMetrics.advanceWidth(page.holds) - Ui.sp(36)), 0)
        }
        FontMetrics { id: railMetrics; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) } }
        FontMetrics { id: holdsMetrics; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.captionSize) } }
        Skinned { anchors.fill: parent; part: "Rail"; control: rail }

        AppTextField {
            id: searchField
            x: Ui.sp(rail.cut.left)
            y: Ui.sp(56)
            width: rail.compact && rail.finding ? Ui.sp(260) : rail.width - x - Ui.sp(rail.compact ? 4 : rail.cut.field) - 1 - (rail.compact ? 0 : keysButton.width + Ui.sp(6))
            iconName: "search"
            placeholderText: rail.compact && !rail.finding ? "" : qsTr("Search settings")
            Accessible.name: qsTr("Search settings")
            showClearButton: true
            onTextChanged: queryLater.restart()
            onAccepted: settingsPage.toFirst()
        }
        IconButton {
            id: keysButton
            readonly property int matches: settingsPage.query === "" ? -1 : settingsPage.matchCount("shortcuts")
            x: rail.compact ? searchField.x : searchField.x + searchField.width + Ui.sp(6)
            y: rail.compact ? searchField.y + searchField.height + Ui.sp(6) : searchField.y
            size: "large"
            iconName: "keyboard"
            tip: settingsPage.keysPage.name
            active: settingsPage.keysShown
            opacity: matches === 0 ? 0.4 : 1
            onClicked: settingsPage.goTo("shortcuts", matches)
            CountBadge {
                visible: count > 0
                anchors { horizontalCenter: parent.right; verticalCenter: parent.top }
                count: Math.max(0, keysButton.matches)
            }
        }

        Flickable {
            id: railFlick
            anchors { left: parent.left; right: parent.right; top: rail.compact ? keysButton.bottom : searchField.bottom; bottom: parent.bottom; topMargin: Ui.sp(8); rightMargin: -Ui.sp(rail.cut.over) }
            contentHeight: railList.implicitHeight + Ui.sp(16)
            interactive: contentHeight > height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: AppScrollBar {}
            function keepInView(item) {
                if (!interactive) return
                const y = item.mapToItem(railList, 0, 0).y
                if (y < contentY) contentY = y
                else if (y + item.height > contentY + height) contentY = y + item.height - height
            }

            Column {
                id: railList
                x: Ui.sp(rail.cut.left)
                y: Ui.sp(4)
                width: railFlick.width - x - Ui.sp(rail.cut.right + (rail.cut.over)) - 1

                Repeater {
                    model: settingsPage.groups
                    delegate: Column {
                        id: railGroup
                        required property int index
                        required property var modelData
                        width: railList.width

                        Item {
                            visible: railGroup.index > 0
                            width: parent.width
                            height: Ui.sp(rail.cut.rule)
                            Skinned { id: railRule; anchors { fill: parent; leftMargin: Ui.sp(12); rightMargin: Ui.sp(12) } part: "RailRule"; control: railRule }
                        }
                        Repeater {
                            model: railGroup.modelData
                            delegate: Item {
                                id: railItem
                                required property var modelData
                                readonly property int place: settingsPage.categories.findIndex(page => page.id === modelData.id)
                                readonly property bool current: settingsPage.query === "" && settingsPage.category === modelData.id
                                readonly property bool hovered: railHover.hovered
                                readonly property int matches: settingsPage.query === "" ? -1 : settingsPage.matchCount(modelData.id)
                                readonly property string value: rail.cut.said && matches < 0 ? settingsPage.saidOf(modelData.id) : ""
                                readonly property string said: railWords.implicitWidth + railSaid.implicitWidth + Ui.sp(66) <= width ? value : ""
                                readonly property real wordsEnd: railText.x + railWords.contentWidth + Ui.sp(18)
                                readonly property real wordsLow: height / 2 + Ui.sp(5) - (rail.told ? railWords.height / 2 : 0)
                                readonly property real saidStart: width - Ui.sp(18) - railSaid.implicitWidth
                                width: parent?.width ?? 0
                                height: rail.told ? rail.tall : Ui.sp(rail.cut.row)
                                opacity: matches === 0 ? 0.4 : 1
                                function activate() { settingsPage.goTo(modelData.id, matches) }
                                onCurrentChanged: {
                                    if (!current) return
                                    railFlick.keepInView(railItem)
                                    if (settingsPage.walking) forceActiveFocus(Qt.TabFocusReason)
                                }
                                activeFocusOnTab: settingsPage.query === "" ? current || settingsPage.keysShown && place === 0 : matches > 0
                                onActiveFocusChanged: if (activeFocus) railFlick.keepInView(railItem)
                                Keys.onUpPressed: event => { event.accepted = activeFocusOnTab && settingsPage.query === ""; if (event.accepted) settingsPage.walk(-1) }
                                Keys.onDownPressed: event => { event.accepted = activeFocusOnTab && settingsPage.query === ""; if (event.accepted) settingsPage.walk(1) }
                                Keys.onSpacePressed: activate()
                                Keys.onReturnPressed: activate()
                                Keys.onEnterPressed: activate()
                                Accessible.role: Accessible.PageTab
                                Accessible.name: modelData.name
                                Accessible.description: modelData.holds
                                Accessible.selected: current
                                Accessible.focusable: true
                                Accessible.onPressAction: activate()
                                HoverHandler { id: railHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: railItem.activate() }
                                Skinned { id: railLook; anchors.fill: parent; part: "RailItem"; control: railItem }
                                FocusRing { shown: railItem.activeFocus; outset: 0 }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: Ui.sp(12); rightMargin: Ui.sp(12) }
                                    spacing: Ui.sp(12)
                                    AppIcon {
                                        name: railItem.modelData.icon
                                        filled: railItem.current
                                        size: Ui.sp(18)
                                        color: railLook.skin?.ink ?? Theme.textPrimary
                                    }
                                    Column {
                                        id: railText
                                        visible: !rail.compact
                                        Layout.fillWidth: true
                                        Text {
                                            id: railWords
                                            width: parent.width - (railHits.visible ? railHits.width + Ui.sp(8) : railSaid.visible ? railSaid.implicitWidth + Ui.sp(12) : 0)
                                            text: railItem.modelData.name
                                            color: railLook.skin?.ink ?? Theme.textPrimary
                                            font.pixelSize: Ui.tp(Theme.bodySize)
                                            elide: Text.ElideRight
                                            Text {
                                                id: railSaid
                                                visible: railItem.said !== "" && !railHits.visible
                                                x: railText.width - width
                                                anchors.baseline: parent.baseline
                                                text: railItem.value
                                                color: railLook.skin?.ink ?? Theme.textPrimary
                                                font.pixelSize: Ui.tp(Theme.captionSize)
                                            }
                                            CountBadge {
                                                id: railHits
                                                visible: !rail.compact && count > 0
                                                x: railText.width - width
                                                anchors.verticalCenter: parent.verticalCenter
                                                count: Math.max(0, railItem.matches)
                                            }
                                        }
                                        Text {
                                            visible: rail.told
                                            width: parent.width
                                            text: railItem.modelData.holds
                                            color: railLook.skin?.ink ?? Theme.textPrimary
                                            opacity: 0.72
                                            font.pixelSize: Ui.tp(Theme.captionSize)
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Item { visible: rail.compact; Layout.fillWidth: true }
                                }
                                CountBadge {
                                    visible: rail.compact && count > 0
                                    anchors { right: parent.right; top: parent.top }
                                    count: Math.max(0, railItem.matches)
                                }
                                Tip { visible: !rail.told && railHover.hovered; text: (rail.compact ? railItem.modelData.name + ": " : "") + railItem.modelData.holds }
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: body
        anchors { left: rail.right; right: parent.right; top: parent.top; bottom: parent.bottom }

        PageTop {
            id: banner
            scene: "settings"
            title: settingsPage.query === "" ? settingsPage.nameOf(settingsPage.category) : qsTr("Found")
            view: settingsScroll
            tool: folderButton.visible ? folderButton : null
            tall: own || Ui.sp(Theme.look.pageTop.low)
            sub: {
                const scenes = settingsPage.page.scenes ?? [settingsPage.category]
                return scenes[Math.floor(Date.now() / 86400000) % scenes.length]
            }
            PageTitle { id: named; visible: !(rail.compact && rail.finding); text: banner.title; low: true }
            AppButton {
                id: folderButton
                readonly property int beside: Theme.look.pageTop.beside
                x: beside > 0 ? named.x + named.width + Ui.sp(24) : Math.max(rootCol.x + rootCol.width - width, named.x + named.width + Ui.sp(12))
                anchors { bottom: parent.bottom; bottomMargin: Ui.sp(beside || 18) }
                visible: settingsPage.query === "" && settingsPage.category === "data"
                secondary: true
                iconName: "folder-open"
                text: qsTr("Data folder")
                onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir))
                Tip { visible: folderButton.hovered; text: qsTr("The data folder holds your settings, library, logs and mpv's configuration.") }
            }
        }

        PageRoom { id: room; starts: banner.below; view: settingsScroll }
        PageKeys { id: pageKeys; flick: settingsScroll; covered: room.starts + (jumpBar.visible ? jumpBar.height + jumpBar.gap : 0) }

        Item {
            id: jumpBar
            readonly property var keys: settingsPage.keysPart
            readonly property real home: keys ? rootCol.y + keys.y + keys.column.y + keys.spot.y - settingsScroll.contentY : 0
            readonly property real gap: Ui.sp(12)
            readonly property real highest: Math.max(Ui.barHeight, room.starts) + gap
            readonly property bool named: {
                void jumpMetrics.font
                let lines = 1, at = 0
                for (const part of settingsPage.keyParts) {
                    const wide = chipWidth(part.name)
                    if (at > 0 && at + wide > width) {
                        ++lines
                        at = 0
                    }
                    at += wide + Ui.sp(8)
                }
                return lines * Ui.controlHeight + (lines - 1) * Ui.sp(8) <= Window.height / 4
            }
            function chipWidth(name) { return Math.ceil(jumpMetrics.advanceWidth(name) + Ui.tp(Theme.bodySize) * 0.95) + Ui.sp(29) }
            FontMetrics { id: jumpMetrics; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) } }
            property int keyed: -1
            readonly property bool stuck: keys !== null && home < highest
            property int jumped: -1
            property real jumpedAt: 0
            readonly property int here: {
                const groups = keys?.groups
                if (!groups) return 0
                if (jumped >= 0 && Math.abs(settingsScroll.contentY - jumpedAt) < 1) return jumped
                if (settingsScroll.contentY > 0 && settingsScroll.contentY >= settingsScroll.contentHeight - settingsScroll.height - 1)
                    for (let i = groups.count - 1; i >= 0; --i)
                        if (groups.itemAt(i)?.listed) return i
                const line = settingsScroll.contentY + y + height + Ui.sp(40)
                let found = 0, top = -1
                for (let i = 0; i < groups.count; ++i) {
                    const group = groups.itemAt(i)
                    if (!group || !group.listed || rootCol.y + group.y > line || rootCol.y + group.y <= top + 1) continue
                    found = i
                    top = rootCol.y + group.y
                }
                return found
            }
            function jump(index) {
                const group = keys?.groups.itemAt(index)
                if (!group?.listed) return
                pageKeys.scrollTo(rootCol.y + group.y - Math.max(Ui.barHeight, banner.kept) - height - gap - Ui.sp(14))
                jumpedAt = settingsScroll.contentY
                jumped = index
            }
            visible: settingsPage.category === "shortcuts" && settingsPage.query === ""
            z: 4
            x: rootCol.x
            y: Math.max(home, highest)
            width: rootCol.width
            height: jumps.height

            Item {
                visible: jumpBar.stuck
                x: -jumpBar.x
                y: -jumpBar.gap
                width: body.width
                height: jumpBar.height + jumpBar.gap + Ui.sp(8)
                clip: true
                Skinned { id: jumpPaper; y: -jumpBar.y - parent.y; width: body.width; height: body.height; part: "Paper"; control: jumpPaper }
            }
            Flow {
                id: jumps
                width: parent.width
                spacing: Ui.sp(jumpBar.named ? 8 : 4)
                Repeater {
                    id: jumpChips
                    model: jumpBar.keys ? settingsPage.keyParts.length : 0
                    delegate: Chip {
                        id: jumpChip
                        required property int index
                        readonly property bool empty: !(jumpBar.keys?.groups.itemAt(index)?.listed ?? true)
                        readonly property string name: settingsPage.keyParts[index].name
                        readonly property bool spelled: jumpBar.named || checked
                        height: Ui.controlHeight
                        width: spelled ? implicitWidth
                                       : Math.min(Ui.controlHeight, (jumpBar.width - jumpBar.chipWidth(settingsPage.keyParts[jumpBar.here].name)
                                                                     - (settingsPage.keyParts.length - 1) * jumps.spacing) / (settingsPage.keyParts.length - 1))
                        interactive: true
                        // its stand-in in the page takes the keys, so Tab runs as the page reads
                        activeFocusOnTab: false
                        iconName: settingsPage.keyParts[index].icon
                        label: spelled ? name : ""
                        Accessible.name: name
                        checked: index === jumpBar.here && !empty
                        opacity: empty ? 0.42 : 1
                        onClicked: jumpBar.jump(index)
                        FocusRing { shown: jumpBar.keyed === jumpChip.index }
                        Tip {
                            visible: (jumpChip.hovered || jumpBar.keyed === jumpChip.index) && (jumpChip.empty || !jumpChip.spelled)
                            text: jumpChip.empty ? qsTr("No matches") : jumpChip.name
                        }
                    }
                }
            }
        }

        EmptyState {
            y: banner.height + Ui.sp(14)
            width: parent.width
            height: parent.height - y
            visible: settingsPage.query !== "" && settingsPage.allBuilt && !rootCol.cards.some(card => card.visible)
            scene: "found"
            title: qsTr("No settings match")
            hint: qsTr("Try another word.")
        }
    }

    Flickable {
        id: settingsScroll
        parent: room.still
        width: body.width
        height: body.height
        contentHeight: rootCol.y + rootCol.implicitHeight + Ui.sp(36) + Ui.miniRoom
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: AppScrollBar {
            parent: body
            x: body.width - width - Ui.sp(6)
            y: Ui.barHeight
            height: body.height - y
        }

        Rectangle {
            id: flash
            z: 2
            color: Qt.alpha(Theme.accent, 0.14)
            border { width: 1; color: Theme.accent }
            opacity: 0
            visible: opacity > 0
            function cover(item) {
                const at = item.mapToItem(settingsScroll.contentItem, 0, 0)
                x = at.x - 6
                y = at.y - 4
                width = item.width + 12
                height = item.height + 8
                fade.restart()
            }
            SequentialAnimation {
                id: fade
                NumberAnimation { target: flash; property: "opacity"; to: 1; duration: Theme.dur(120) }
                PauseAnimation { duration: 900 }
                NumberAnimation { target: flash; property: "opacity"; to: 0; duration: Theme.dur(400) }
            }
        }

        TabStrip {
            id: topicStrip
            visible: settingsPage.topics.length > 0
            x: rootCol.x
            y: banner.height + Ui.sp(4)
            width: rootCol.width
            parts: settingsPage.topics
            current: settingsPage.topic
            onPicked: key => settingsPage.pickTopic(settingsPage.category, key)
        }

        Item {
            id: rootCol
            x: Ui.sp(30)
            y: banner.height + Ui.sp(14) + (topicStrip.visible ? topicStrip.height + Ui.sp(14) : 0)
            width: Math.min(settingsScroll.width - x - Ui.sp(34), Ui.sp(1240))
            height: implicitHeight
            implicitHeight: arranged.height
            readonly property real gap: Ui.sp(60)
            readonly property bool two: width >= Ui.sp(900)
            readonly property real column: two ? (width - gap) / 2 : Math.min(width, Ui.sp(660))
            readonly property var cards: {
                const found = []
                for (let i = 0; i < children.length; ++i) {
                    const part = children[i]
                    if (part.isPart !== true || part.status !== Loader.Ready || !part.item) continue
                    for (const child of part.item.children)
                        if (child.settingsCard === true) found.push(child)
                }
                return found
            }
            readonly property var arranged: {
                const places = [], ends = [0, 0]
                const narrowed = settingsPage.query !== "" || (settingsPage.keysPart?.wanted ?? "") !== ""
                let height = 0
                for (const card of cards) {
                    if (!card.listed) continue
                    const across = !two || card.across
                    const side = across ? 0 : narrowed ? (ends[1] < ends[0] ? 1 : 0) : card.side
                    const top = across ? Math.max(ends[0], ends[1]) : ends[side]
                    places.push({ card: card, x: side * (column + gap), y: top })
                    height = Math.max(height, top + card.implicitHeight)
                    ends[side] = top + card.implicitHeight + Ui.sp(30)
                    if (across) ends[1] = ends[0]
                }
                return { places: places, height: height }
            }
            function place() {
                for (const spot of arranged.places) {
                    spot.card.x = spot.x
                    spot.card.y = spot.y
                }
            }
            onArrangedChanged: place()
            Component.onCompleted: place()

            Part {
                category: "general"
                Group {
                    SettingsCard {
                        icon: "translate"
                        title: qsTr("Language")
                        category: "general"

                        SettingRow {
                            id: languageRow
                            readonly property var codes: ["en", "zh_CN", "zh_TW", "ja", "ko"]
                            label: qsTr("Interface language")
                            sublabel: qsTr("Dates follow at the next start")
                            options: ["English", "简体中文", "繁體中文", "日本語", "한국어"]
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: languageRow.options
                                currentIndex: languageRow.codes.indexOf(App.settings.uiLanguage)
                                onActivated: App.settings.uiLanguage = languageRow.codes[currentIndex]
                            }
                        }

                        SettingRow {
                            label: qsTr("Show Traditional Chinese as Simplified")
                            sublabel: App.settings.appFont === "" ? qsTr("In the app and danmaku")
                                                                  : qsTr("Needs the Default font")
                            more: qsTr("In the app and danmaku; saved names stay as they are")
                            AppSwitch {
                                enabled: App.settings.appFont === ""
                                checked: App.settings.simplifyChinese && enabled
                                onToggled: App.settings.simplifyChinese = checked
                            }
                        }
                    }

                    SettingsCard {
                        icon: "layout-grid"
                        title: qsTr("Windows")
                        category: "general"
                        side: 1

                        SettingRow {
                            label: qsTr("New episode notifications")
                            also: qsTr("alerts")
                            sublabel: qsTr("The bell lists them either way")
                            more: qsTr("A Windows notification for new episodes; the bell lists them either way")
                            AppSwitch { checked: App.settings.episodeNotifications; onToggled: App.settings.episodeNotifications = checked }
                        }

                        SettingRow {
                            label: qsTr("Open with for video files")
                            also: qsTr("default player")
                            sublabel: qsTr("For every type AoWave plays")
                            more: qsTr("Adds this app to Open with for every type it plays; Windows picks the default")
                            AppSwitch { checked: App.openWith; onToggled: App.openWith = checked }
                        }
                    }

                    SettingsCard {
                        icon: "history"
                        title: qsTr("History")
                        category: "general"

                        SettingRow {
                            label: qsTr("Private viewing")
                            also: qsTr("incognito")
                            sublabel: qsTr("Leaves no trace until AoWave closes")
                            more: qsTr("Until AoWave closes, what you play stays out of History, progress, trackers and Discord")
                            AppSwitch { checked: App.playlist.privateViewing; onToggled: App.playlist.privateViewing = checked }
                        }

                        SettingRow {
                            id: historyRow
                            label: qsTr("History keeps")
                            sublabel: qsTr("The oldest leave first")
                            more: qsTr("The oldest shows leave History past this")
                            options: Ui.historyLimits.map(limit => Ui.historyLimitText(limit))
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: historyRow.options
                                currentIndex: Ui.historyLimits.indexOf(App.library.historyLimit)
                                onActivated: index => {
                                    Ui.setHistoryLimit(Ui.historyLimits[index])
                                    // an Undo sets the limit back, which a broken binding would not show
                                    currentIndex = Qt.binding(() => Ui.historyLimits.indexOf(App.library.historyLimit))
                                }
                            }
                        }
                    }
                }
            }

            Part {
                category: "general"
                Group {
                    SettingsCard {
                        icon: "info"
                        title: "AoWave"
                        category: "general"
                        side: 1

                        SettingRow {
                            Layout.minimumHeight: Ui.sp(52)
                            label: qsTr("Version %1").arg(App.version)
                            sublabel: App.updateChecking ? qsTr("Checking…") : App.updateVersion !== "" ? qsTr("Version %1 is available").arg(App.updateVersion) : ""
                            AppButton {
                                visible: App.updateVersion !== ""
                                text: qsTr("Release notes")
                                onClicked: Qt.openUrlExternally(App.updateUrl)
                            }
                            AppButton {
                                visible: App.updateVersion !== ""
                                text: qsTr("Skip this version")
                                secondary: true
                                onClicked: App.dismissUpdate()
                            }
                            AppButton {
                                iconName: "refresh-cw"
                                text: qsTr("Check now")
                                secondary: true
                                enabled: !App.updateChecking
                                onClicked: App.checkForUpdatesNow()
                            }
                        }

                        SettingRow {
                            label: qsTr("Check for updates at start-up")
                            sublabel: qsTr("Looks for a newer release on GitHub")
                            AppSwitch { checked: App.settings.updateCheck; onToggled: App.settings.updateCheck = checked }
                        }
                    }
                }
            }

            Part {
                category: "appearance"
                Group {
                    SettingsCard {
                        icon: "palette"
                        title: qsTr("Theme")
                        category: "appearance"
                        topic: "theme"
                        across: true
                        plain: true

                        SettingBlock {
                            label: qsTr("Theme")
                            also: qsTr("colours skin look")
                            options: Theme.all.map(look => look.label)
                            lined: false
                            GridLayout {
                                id: themeTiles
                                readonly property var lines: ({ wave: qsTr("Sea and land of Wano"), ink: qsTr("Black brush on white paper"),
                                                                manga: qsTr("Loud as a weekly magazine"), scrapbook: qsTr("Glued, taped and scribbled") })
                                Layout.fillWidth: true
                                Layout.bottomMargin: Ui.sp(4)
                                columns: width > Ui.sp(760) ? 4 : 2
                                columnSpacing: Ui.sp(16)
                                rowSpacing: Ui.sp(16)
                                uniformCellWidths: true
                                Repeater {
                                    model: Theme.all.map(look => ({ name: look.name, label: look.label, line: themeTiles.lines[look.name] }))
                                    delegate: ThemeTile { Layout.fillWidth: true; Layout.fillHeight: true }
                                }
                            }
                        }

                    }

                    SettingsCard {
                        icon: "dices"
                        title: qsTr("Appearance")
                        category: "appearance"
                        topic: "theme"

                        SettingRow {
                            label: qsTr("Surprise me")
                            sublabel: qsTr("Another of the four each day")
                            AppSwitch { checked: App.settings.themeName === "surprise"; onToggled: App.settings.themeName = checked ? "surprise" : Theme.look.name }
                        }

                    }

                    SettingsCard {
                        icon: "image"
                        title: qsTr("Paintings")
                        category: "appearance"
                        topic: "theme"
                        side: 1

                        SettingRow {
                            label: qsTr("Day and night")
                            also: qsTr("dark mode light mode")
                            sublabel: qsTr("Day is 7:00 to 19:00")
                            more: qsTr("By the clock: day from 7:00, night from 19:00")
                            options: [qsTr("Day"), qsTr("Night"), qsTr("By the clock")]
                            Segmented {
                                parts: [{ key: "day", label: qsTr("Day") }, { key: "night", label: qsTr("Night") }, { key: "clock", label: qsTr("By the clock") }]
                                Layout.preferredHeight: Ui.controlHeight
                                current: App.settings.daylight
                                onPicked: key => App.settings.daylight = key
                            }
                        }

                        SettingRow {
                            label: qsTr("Continue watching on Browse")
                            also: qsTr("home strip hide")
                            sublabel: qsTr("Off, a slim painting stands there")
                            AppSwitch { checked: App.settings.continueStrip; onToggled: App.settings.continueStrip = checked }
                        }

                        SettingRow {
                            label: qsTr("Visitors and surprises")
                            sublabel: qsTr("Now and then something passes by")
                            more: qsTr("Something passes through the paintings now and then")
                            AppSwitch { checked: App.settings.visitors; onToggled: App.settings.visitors = checked }
                        }

                        SettingRow {
                            label: qsTr("Your town")
                            also: qsTr("weather rain snow")
                            sublabel: qsTr("Paints its weather")
                            more: qsTr("Its weather joins the paintings; Open-Meteo learns only its position")
                            TownField { Layout.preferredWidth: settingsPage.controlWidth }
                        }

                        SettingRow {
                            label: qsTr("Less movement")
                            also: qsTr("animations")
                            sublabel: qsTr("Everything stands still")
                            AppSwitch { checked: App.settings.reduceMotion; onToggled: App.settings.reduceMotion = checked }
                        }

                    }

                    SettingsCard {
                        icon: "volume-2"
                        title: qsTr("Sounds")
                        category: "appearance"
                        topic: "theme"

                        SettingRow {
                            label: qsTr("Sounds")
                            also: qsTr("noise audio mute")
                            sublabel: qsTr("Of playful things only, never over a video")
                            AppSwitch { checked: App.settings.sounds; onToggled: App.settings.sounds = checked }
                        }
                        SettingSlider {
                            label: qsTr("Volume")
                            enabled: App.settings.sounds
                            from: 5; to: 100; stepSize: 5
                            unitSuffix: "%"
                            value: App.settings.soundVolume
                            commitOnRelease: true
                            onMoved: v => {
                                App.settings.soundVolume = v
                                Sounds.play("drop")
                            }
                        }
                    }

                    SettingsCard {
                        icon: "move-diagonal-2"
                        title: qsTr("Size")
                        category: "appearance"
                        topic: "size"

                        SettingRow {
                            label: qsTr("App font")
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.controlWidth
                                model: [qsTr("Default")].concat(App.settings.fontFamilies)
                                previewFont: index => index === 0 ? "" : App.settings.fontFamilies[index - 1]
                                currentIndex: App.settings.appFont === "" ? 0 : App.settings.fontFamilies.indexOf(App.settings.appFont) + 1
                                onActivated: App.settings.appFont = currentIndex === 0 ? "" : App.settings.fontFamilies[currentIndex - 1]
                            }
                        }

                        SettingRow {
                            label: qsTr("Window size")
                            sublabel: qsTr("When not maximised")
                            AppComboBox {
                                placeholderText: qsTr("Custom (%1 × %2)").arg(App.settings.windowWidth).arg(App.settings.windowHeight)
                                Layout.preferredWidth: settingsPage.controlWidth
                                readonly property rect area: {
                                    void settingsPage.Window.window
                                    return App.availableRect(settingsPage.Window.window)
                                }
                                readonly property var presets: Ui.sizePresets.filter((p) => p.w <= area.width && p.h <= area.height)
                                model: presets.map((p) => p.w + " × " + p.h)
                                currentIndex: {
                                    for (let i = 0; i < presets.length; i++)
                                        if (presets[i].w === App.settings.windowWidth
                                            && presets[i].h === App.settings.windowHeight) return i
                                    return -1
                                }
                                onActivated: {
                                    const preset = presets[currentIndex]
                                    if (!preset) return
                                    App.settings.windowWidth = preset.w
                                    App.settings.windowHeight = preset.h
                                }
                            }
                        }

                        SettingSlider {
                            label: qsTr("Text")
                            also: qsTr("font size letters")
                            options: [qsTr("Size")]
                            from: 85; to: 135; stepSize: 5
                            unitSuffix: "%"
                            value: Math.round(App.settings.textScale * 100)
                            commitOnRelease: true
                            onMoved: (v) => App.settings.textScale = v / 100
                        }

                        SettingSlider {
                            label: qsTr("Everything")
                            sublabel: qsTr("Text, icons and controls")
                            also: qsTr("zoom scale")
                            options: [qsTr("Size")]
                            from: 80; to: 140; stepSize: 5
                            unitSuffix: "%"
                            value: Math.round(App.settings.uiScale * 100)
                            commitOnRelease: true
                            onMoved: (v) => App.settings.uiScale = v / 100
                        }

                        SettingBlock {
                            id: posterBlock
                            label: qsTr("Poster size")
                            also: qsTr("covers posters thumbnails size")
                            LabeledSlider {
                                label: posterBlock.label
                                sublabel: qsTr("In Browse and the Library")
                                highlight: posterBlock.searchHit ? settingsPage.query : ""
                                from: 60; to: 200; stepSize: 5
                                unitSuffix: "%"
                                value: App.settings.cardSize
                                resetValue: 125
                                sliderWidth: settingsPage.controlWidth - columnSpacing - valueWidth
                                onMoved: v => App.settings.cardSize = v
                            }
                            Card {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Ui.sp(180)
                                Item { id: stage; anchors { fill: parent; margins: Ui.sp(10) } }
                                Item {
                                    id: small
                                    readonly property real page: settingsPage.width - 2 * Ui.pageMargin
                                    function across(size) { return Math.max(1, Math.floor(page / (Ui.posterCell * size / 100))) }
                                    readonly property real largest: (page / across(200) - Ui.sp(18)) * Ui.coverAspect
                                    readonly property real zoom: Math.min(stage.width / page, (stage.height - Ui.sp(7)) / largest)
                                    readonly property int columns: across(App.settings.cardSize)
                                    readonly property real cell: width / columns
                                    readonly property real poster: cell - Ui.sp(18) * zoom
                                    readonly property real step: poster * Ui.coverAspect + (Ui.coverFoot + Ui.sp(14)) * zoom
                                    readonly property real row: poster * Ui.coverAspect + Ui.sp(7)
                                    readonly property int lines: Math.max(1, Math.floor((height - row) / step) + 1)
                                    readonly property real above: Math.max(0, (height - row - (lines - 1) * step) / 2)
                                    anchors.centerIn: stage
                                    width: page * zoom
                                    height: stage.height
                                    Repeater {
                                        model: 48
                                        Item {
                                            id: tiny
                                            required property int index
                                            readonly property int line: Math.floor(index / small.columns)
                                            visible: line < small.lines
                                            x: index % small.columns * small.cell
                                            y: small.above + line * small.step
                                            width: small.poster
                                            height: small.poster * Ui.coverAspect
                                            Once {
                                                anchors.fill: parent
                                                wanted: tiny.line < small.lines
                                                sourceComponent: CoverImage {
                                                    radius: 2
                                                    decodeWidth: 160
                                                    source: tiny.visible && settingsPage.shelf.length > 0 ? settingsPage.shelf[tiny.index % settingsPage.shelf.length] : ""
                                                }
                                            }
                                            Rectangle {
                                                y: parent.height + Ui.sp(4)
                                                width: parent.width * (0.5 + tiny.index * 7 % 5 / 10)
                                                height: Ui.sp(3)
                                                radius: height / 2
                                                color: Theme.textMuted
                                                opacity: 0.5
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        icon: "magic"
                        title: qsTr("Book of secrets")
                        also: qsTr("easter eggs")
                        category: "appearance"
                        topic: "secrets"
                        across: true
                        shown: Secrets.all.length > 0

                        SettingBlock {
                            label: qsTr("Book of secrets")
                            lined: false
                            Text {
                                text: qsTr("%1 of %2 found").arg(Secrets.count).arg(Secrets.all.length)
                                color: Theme.textMuted
                                font.pixelSize: Ui.tp(Theme.bodySize)
                            }
                            SecretsBook { Layout.fillWidth: true }
                        }
                    }
                }
            }

            Part {
                id: shortcutsPart
                category: "shortcuts"
                Group {
                    lead: keysCard

                    SettingsCard {
                        id: keysCard
                        title: qsTr("Keyboard shortcuts")
                        also: qsTr("hotkeys")
                        category: "shortcuts"
                        plain: true
                        across: true
                        // the action whose key is listened for, and the key it replaces; "" adds one
                        property string recording: ""
                        property string replacing: ""
                        // cached, as each read builds them anew
                        readonly property var actions: App.shortcuts.actions
                        readonly property var bound: App.shortcuts.bindings
                        readonly property var words: actions.map(action => ({ name: (names[action.id] ?? action.id).toLowerCase(),
                                                                              keys: (bound[action.id] ?? []).map(key => settingsPage.keyLabel(key).toLowerCase()) }))
                        readonly property var places: actions.reduce((found, action, at) => {
                            if (!found[action.card]) found[action.card] = []
                            found[action.card].push(at)
                            return found
                        }, ({}))
                        readonly property string wanted: keyFilter.text.trim().toLowerCase()
                        readonly property bool nothing: !actions.some((action, at) => answers(at))
                        property string pressed: ""
                        readonly property Item spot: jumpSpot
                        readonly property Repeater groups: keyGroups
                        function clearFilter() { keyFilter.text = "" }
                        readonly property bool byKey: wanted !== "" && (wanted === pressed || words.some(word => word.keys.includes(wanted)))
                        function answers(at) { return wanted === "" || (byKey ? words[at].keys.includes(wanted) : has(at, wanted)) }
                        function has(at, text) { return words[at].keys.some(key => key.includes(text)) || words[at].name.includes(text) }
                        property Item asked: null
                        onRecordingChanged: {
                            Ui.recordingKey = recording !== ""
                            if (recording !== "") {
                                asked = Window.activeFocusItem
                                keyCatcher.forceActiveFocus()
                            } else {
                                const had = keyCatcher.activeFocus
                                keyCatcher.focus = false
                                if (had && asked) Qt.callLater(refocus, asked)
                            }
                        }
                        function refocus(item) { (item.visible ? item : item.nextItemInFocusChain(false)).forceActiveFocus(Qt.TabFocusReason) }
                        // the property itself is a live view, which an Undo would find changed
                        function bindingsNow() { return JSON.parse(JSON.stringify(App.shortcuts.bindings)) }
                        function removeKey(action, key) {
                            const before = bindingsNow()[action] ?? []
                            App.shortcuts.restore({ [action]: before.filter(kept => kept !== key) })
                            Ui.offerUndo(qsTr("Removed %1 from “%2”.").arg(settingsPage.keyLabel(key)).arg(names[action] ?? action),
                                         () => App.shortcuts.restore({ [action]: before }))
                        }
                        function listen(action, old) {
                            replacing = old
                            recording = action
                        }
                        function take(key) {
                            if (recording === "") return
                            const action = recording, old = replacing, before = bindingsNow()
                            const owner = App.shortcuts.actionFor(key, App.shortcuts.groupOf(action))
                            App.shortcuts.setKey(action, key, old)
                            if (Object.keys(changedSince(before)).length === 0) return
                            const label = settingsPage.keyLabel(key)
                            offerBack(before, owner !== "" && owner !== action ? qsTr("Moved %1 from “%2”.").arg(label).arg(names[owner] ?? owner)
                                              : old !== "" ? qsTr("Changed %1 to %2.").arg(settingsPage.keyLabel(old)).arg(label)
                                                           : qsTr("Added %1 to “%2”.").arg(label).arg(names[action] ?? action))
                        }
                        function changedSince(before) {
                            const after = App.shortcuts.bindings, changed = {}
                            for (const id in before)
                                if (String(before[id]) !== String(after[id])) changed[id] = before[id]
                            return changed
                        }
                        function offerBack(before, message) {
                            const changed = changedSince(before)
                            Ui.offerUndo(message, () => App.shortcuts.restore(changed))
                        }
                        function reset(action) {
                            const before = bindingsNow()
                            App.shortcuts.reset(action)
                            const others = Object.keys(changedSince(before)).filter(id => id !== action).map(id => names[id] ?? id)
                            offerBack(before, others.length > 0 ? qsTr("Reset “%1”, whose keys “%2” had.").arg(names[action] ?? action).arg(others.join("”, “"))
                                                                : qsTr("Reset “%1”.").arg(names[action] ?? action))
                        }
                        readonly property var names: ({
                            playPause: qsTr("Play or pause"),
                            seekBack: App.settings.seekShort === 1 ? qsTr("Back 1 second") : qsTr("Back %1 seconds").arg(App.settings.seekShort),
                            seekForward: App.settings.seekShort === 1 ? qsTr("Forward 1 second") : qsTr("Forward %1 seconds").arg(App.settings.seekShort),
                            skipBack: App.settings.seekLong === 1 ? qsTr("Back 1 second") : qsTr("Back %1 seconds").arg(App.settings.seekLong),
                            skipForward: App.settings.seekLong === 1 ? qsTr("Forward 1 second") : qsTr("Forward %1 seconds").arg(App.settings.seekLong),
                            previousEpisode: qsTr("Previous episode"),
                            nextEpisode: qsTr("Next episode"),
                            previousPlaylist: qsTr("Previous playlist"),
                            nextPlaylist: qsTr("Next playlist"),
                            previousChapter: qsTr("Previous chapter"),
                            nextChapter: qsTr("Next chapter"),
                            subtitlesEarlier: qsTr("Subtitles earlier"),
                            subtitlesLater: qsTr("Subtitles later"),
                            previousLine: qsTr("Previous subtitle line"),
                            lineAgain: qsTr("Subtitle line again"),
                            nextLine: qsTr("Next subtitle line"),
                            subtitlesBlur: qsTr("Blur second subtitle on or off"),
                            subtitlesHold: qsTr("Clear second subtitle while held"),
                            audioEarlier: qsTr("Audio earlier"),
                            audioLater: qsTr("Audio later"),
                            volumeUp: qsTr("Volume up"),
                            volumeDown: qsTr("Volume down"),
                            mute: qsTr("Mute"),
                            faster: qsTr("Faster"),
                            slower: qsTr("Slower"),
                            doubleSpeed: qsTr("Double speed"),
                            skipSegment: qsTr("Skip opening or ending"),
                            fullscreen: qsTr("Fullscreen"),
                            pip: qsTr("Picture-in-picture"),
                            leave: qsTr("Exit fullscreen or picture-in-picture"),
                            subtitles: qsTr("Show or hide subtitles"),
                            danmaku: qsTr("Show or hide danmaku"),
                            frameStep: qsTr("Next frame"),
                            frameBackStep: qsTr("Previous frame"),
                            deband: qsTr("Smooth stripes on or off"),
                            debandFull: qsTr("Smooth stripes at full strength"),
                            upscalerAnime4k: qsTr("Upscaler: %1").arg("Anime4K"),
                            upscalerVsr: qsTr("Upscaler: %1").arg("VSR"),
                            upscalerArtCnn: qsTr("Upscaler: %1").arg("ArtCNN C4F32"),
                            upscalerArtCnnFast: qsTr("Upscaler: %1").arg("ArtCNN C4F16"),
                            upscalerOff: qsTr("Upscaler off"),
                            pictureCompare: qsTr("Untouched picture while held"),
                            toggleWatched: qsTr("Mark watched or unwatched"),
                            abLoop: qsTr("A-B loop"),
                            panel: qsTr("Player settings"),
                            playlist: qsTr("Playlist"),
                            searchList: qsTr("Search the list"),
                            title: qsTr("Now-playing card"),
                            peek: qsTr("Show controls"),
                            screenshot: qsTr("Screenshot"),
                            copyFrame: qsTr("Copy frame"),
                            copyLink: qsTr("Copy video link"),
                            openFile: qsTr("Open file"),
                            openFolder: qsTr("Open folder"),
                            openDownloads: qsTr("Open download folder"),
                            openClipboard: qsTr("Open copied link"),
                            sortLatest: qsTr("Sort by latest"),
                            sortPopular: qsTr("Sort by popular"),
                            sortRated: qsTr("Sort by top rated"),
                            sortAdded: qsTr("Sort by newly added"),
                            sortMenu: qsTr("Sort menu"),
                            filters: qsTr("Go to the filters"),
                            resetFilters: qsTr("Reset filters"),
                            reload: qsTr("Reload"),
                            quickSearch: qsTr("Command palette"),
                            back: qsTr("Back"),
                            forward: qsTr("Forward"),
                            nextPage: qsTr("Next page"),
                            previousPage: qsTr("Previous page"),
                            pageSearch: qsTr("Go to Browse"),
                            pageInfo: qsTr("Go to Details"),
                            pageLibrary: qsTr("Go to Library"),
                            pagePlayer: qsTr("Go to Player"),
                            pageDownloads: qsTr("Go to Downloads"),
                            pageLogs: qsTr("Go to Logs"),
                            pageHistory: qsTr("Go to History"),
                            pageSettings: qsTr("Go to Settings"),
                            bossKey: qsTr("Boss key"),
                            bossScreen: qsTr("Cover screen"),
                            close: qsTr("Close window")
                        })

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: Ui.sp(8)
                            visible: keysCard.whole
                            spacing: Ui.sp(12)
                            AppTextField {
                                id: keyFilter
                                Layout.fillWidth: true
                                Layout.maximumWidth: Ui.sp(360)
                                iconName: "keyboard"
                                placeholderText: qsTr("Press a key or type what it does")
                                showClearButton: true
                                Keys.onPressed: event => {
                                    if (text !== "" && selectedText !== text) return
                                    if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Escape,
                                         Qt.Key_Backspace, Qt.Key_Delete].includes(event.key)) return
                                    const writes = event.text.length === 1 && event.text > " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
                                    if (writes) return
                                    text = settingsPage.keyLabel(App.shortcuts.keyText(event.key, event.modifiers))
                                    keysCard.pressed = text.toLowerCase()
                                    selectAll()
                                    event.accepted = true
                                }
                            }
                            CardHint { Layout.fillWidth: false; visible: keysCard.width > Ui.sp(680); text: qsTr("Click a key to change it") }
                            AppButton {
                                Layout.preferredHeight: Ui.controlHeight
                                text: qsTr("Reset all")
                                iconName: "rotate-ccw"
                                flat: true
                                onClicked: {
                                    const before = keysCard.bindingsNow()
                                    App.shortcuts.resetAll()
                                    Ui.offerUndo(qsTr("Reset every shortcut."), () => App.shortcuts.restore(before))
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Item {
                            id: jumpSpot
                            visible: settingsPage.query === ""
                            Layout.fillWidth: true
                            implicitHeight: jumpBar.height
                            Repeater {
                                model: settingsPage.keyParts.length
                                delegate: Item {
                                    id: stand
                                    required property int index
                                    readonly property Item chip: jumpChips.count > index ? jumpChips.itemAt(index) : null
                                    x: chip?.x ?? 0
                                    y: chip?.y ?? 0
                                    width: chip?.width ?? 0
                                    height: chip?.height ?? 0
                                    activeFocusOnTab: true
                                    onActiveFocusChanged: if (activeFocus) jumpBar.keyed = index; else if (jumpBar.keyed === index) jumpBar.keyed = -1
                                    Accessible.role: Accessible.Button
                                    Accessible.name: settingsPage.keyParts[index].name
                                    Accessible.onPressAction: jumpBar.jump(index)
                                    Keys.onSpacePressed: jumpBar.jump(stand.index)
                                    Keys.onReturnPressed: jumpBar.jump(stand.index)
                                    Keys.onEnterPressed: jumpBar.jump(stand.index)
                                }
                            }
                        }

                        Item {
                            id: keyCatcher
                            parent: settingsPage
                            Keys.onPressed: (event) => {
                                event.accepted = true
                                if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(event.key)) return
                                const own = keysCard.actions.find(action => action.id === keysCard.recording)?.defaults.includes("Esc")
                                if (event.key !== Qt.Key_Escape || own) keysCard.take(App.shortcuts.keyText(event.key, event.modifiers))
                                keysCard.recording = ""
                            }
                            onActiveFocusChanged: if (!activeFocus) keysCard.recording = ""
                        }
                        MouseArea {
                            parent: Overlay.overlay
                            anchors.fill: parent
                            visible: keysCard.recording !== ""
                            acceptedButtons: Qt.AllButtons
                            onPressed: keysCard.recording = ""
                        }

                        CardHint {
                            visible: keysCard.whole && keysCard.nothing
                            text: qsTr("No matches")
                        }
                    }

                    Repeater {
                        id: keyGroups
                        model: settingsPage.keyParts.length
                        delegate: SettingsCard {
                            id: keyGroup
                            required property int index
                            readonly property var part: settingsPage.keyParts[index]
                            readonly property var places: keysCard.places[part.card] ?? []
                            title: part.name
                            category: "shortcuts"
                            byTitle: false
                            headed: false
                            plain: true
                            boxed: true
                            side: part.side
                            shown: !whole || keysCard.wanted === "" || places.some(at => keysCard.answers(at))
                            hits: settingsPage.query === "" ? 0 : places.filter(at => keysCard.has(at, settingsPage.query)).length

                            Row {
                                visible: settingsPage.query === ""
                                spacing: Ui.sp(10)
                                AppIcon { anchors.verticalCenter: parent.verticalCenter; name: keyGroup.part.icon; size: Ui.sp(21); color: Theme.textAccent }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: keyGroup.title
                                    color: Theme.textPrimary
                                    font.pixelSize: Ui.tp(Theme.headingSize)
                                    Accessible.role: Accessible.Heading
                                    Accessible.name: text
                                }
                            }
                            Column {
                                Layout.fillWidth: true
                                Repeater {
                                    // by number, so a row keeps the focus while the list behind it changes
                                    model: keyGroup.places.length
                                    delegate: ListRow {
                                        id: keyRow
                                        required property int index
                                        readonly property var action: keysCard.actions[keyGroup.places[index]] ?? ({ id: "" })
                                        readonly property var held: keysCard.bound[action.id] ?? []
                                        readonly property string name: keysCard.names[action.id] ?? action.id
                                        readonly property bool searchHit: settingsPage.query !== "" && keysCard.has(keyGroup.places[index], settingsPage.query)
                                        readonly property bool shown: keyGroup.whole ? keysCard.answers(keyGroup.places[index]) : searchHit
                                        readonly property Item more: held.length > 0 ? plus : first.item as Item
                                        readonly property Item listening: keysCard.recording !== action.id ? null
                                                : keysCard.replacing === "" ? (held.length > 0 ? plus : first) : caps.itemAt(held.indexOf(keysCard.replacing))
                                        visible: shown
                                        width: parent?.width ?? 0
                                        height: Math.max(Ui.sp(42), keys.implicitHeight + Ui.sp(14))
                                        last: index === keyGroup.places.length - 1
                                        hovered: keyRowHover.hovered
                                        HoverHandler { id: keyRowHover }
                                        Text {
                                            anchors { left: parent.left; right: keys.left; rightMargin: Ui.sp(8); verticalCenter: parent.verticalCenter }
                                            text: keyRow.searchHit ? Ui.marked(keyRow.name, settingsPage.query) : keyRow.name
                                            textFormat: keyRow.searchHit ? Text.StyledText : Text.PlainText
                                            color: Theme.textPrimary
                                            font.pixelSize: Ui.tp(Theme.bodySize)
                                            elide: Text.ElideRight
                                        }
                                        Flow {
                                            id: keys
                                            readonly property real tall: Ui.sp(28)
                                            readonly property real whole: {
                                                let sum = -spacing
                                                for (const one of children) if (one.visible && one.width > 0) sum += one.width + spacing
                                                return Math.ceil(Math.max(0, sum)) + 1
                                            }
                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                            width: Math.min(whole, keyRow.width * 0.62)
                                            spacing: Ui.sp(8)
                                            Item {
                                                width: Ui.sp(26)
                                                height: keys.tall
                                                Once {
                                                    anchors.centerIn: parent
                                                    wanted: keyRow.action.custom === true
                                                    sourceComponent: IconButton {
                                                        size: "small"
                                                        iconName: "rotate-ccw"
                                                        tip: qsTr("Reset to default")
                                                        accessibleName: tip + " " + keyRow.name
                                                        onClicked: keysCard.reset(keyRow.action.id)
                                                    }
                                                }
                                            }
                                            Repeater {
                                                id: caps
                                                model: keyRow.held.length
                                                delegate: KeyCap {
                                                    required property int index
                                                    key: keyRow.held[index] ?? ""
                                                    of: keyRow.name
                                                    listening: keyRow.listening === this
                                                    onPicked: keysCard.listen(keyRow.action.id, key)
                                                    onDropped: keyed => {
                                                        const row = keyRow
                                                        keysCard.removeKey(row.action.id, key)
                                                        // later, as which button shows depends on the keys left
                                                        if (keyed) Qt.callLater(() => row.more.forceActiveFocus(Qt.TabFocusReason))
                                                    }
                                                }
                                            }
                                            IconButton {
                                                id: plus
                                                width: keys.tall
                                                height: keys.tall
                                                size: "small"
                                                visible: keyRow.held.length > 0
                                                iconName: "plus"
                                                tip: qsTr("Add a key")
                                                accessibleName: tip + " " + keyRow.name
                                                onClicked: keysCard.listen(keyRow.action.id, "")
                                            }
                                            Once {
                                                id: first
                                                height: keys.tall
                                                wanted: keyRow.held.length === 0
                                                sourceComponent: AppButton {
                                                    compact: true
                                                    flat: true
                                                    text: qsTr("Add a key")
                                                    Accessible.name: text + " " + keyRow.name
                                                    onClicked: keysCard.listen(keyRow.action.id, "")
                                                }
                                            }
                                        }
                                        Loader {
                                            active: keyRow.listening !== null
                                            x: keyRow.listening ? keys.x + keyRow.listening.x + keyRow.listening.width - width : 0
                                            y: keyRow.listening ? keys.y + keyRow.listening.y + (keyRow.listening.height - height) / 2 : 0
                                            sourceComponent: Rectangle {
                                                implicitWidth: said.implicitWidth
                                                implicitHeight: said.implicitHeight
                                                color: Theme.pal.card
                                                Chip { id: said; label: qsTr("Press a key…"); cap: true; checked: true }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Part {
                category: "player"
                Group {
                    SettingsCard {
                        icon: "play-circle"
                        title: qsTr("Playback")
                        category: "player"

                        SettingRow {
                            id: afterEpisodeRow
                            label: qsTr("When an episode ends")
                            also: qsTr("autoplay next episode")
                            options: [qsTr("Play the next"), qsTr("Show the next and wait"), qsTr("Stop")]
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: afterEpisodeRow.options
                                currentIndex: App.settings.afterEpisode
                                onActivated: index => App.settings.afterEpisode = index
                            }
                        }

                        SettingSlider {
                            label: qsTr("Mark as watched at")
                            also: qsTr("percent seen")
                            sublabel: qsTr("Past this much of it")
                            more: qsTr("Episode counts as watched past this much")
                            from: 5; to: 100; stepSize: 5
                            unitSuffix: "%"
                            value: App.settings.watchedPercent
                            onMoved: (v) => App.settings.watchedPercent = v
                        }

                        SettingRow {
                            id: maxQualityRow
                            label: qsTr("Maximum quality")
                            also: qsTr("resolution")
                            sublabel: qsTr("For videos and new downloads")
                            more: qsTr("Videos play at or below this; downloads start here")
                            options: Ui.qualityHeights.map(Ui.qualityName)
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: maxQualityRow.options
                                currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                                onActivated: index => App.settings.maxHeight = Ui.qualityHeights[index]
                            }
                        }

                        SettingRow {
                            label: qsTr("Seek previews")
                            also: qsTr("thumbnails")
                            sublabel: qsTr("A small picture above the seek bar")
                            AppSwitch { checked: App.settings.seekPreviewsEnabled; onToggled: App.settings.seekPreviewsEnabled = checked }
                        }
                    }

                    SettingsCard {
                        icon: "fast-forward"
                        title: qsTr("Skipping")
                        category: "player"

                        SettingRow {
                            label: qsTr("Find openings and endings")
                            also: qsTr("intro outro credits")
                            sublabel: qsTr("Times from AniSkip")
                            AppSwitch { checked: App.settings.aniskipEnabled; onToggled: App.settings.aniskipEnabled = checked }
                        }

                        SettingRow {
                            enabled: App.settings.aniskipEnabled
                            label: qsTr("Skip them automatically")
                            sublabel: qsTr("Off shows a Skip button")
                            AppSwitch {
                                checked: App.settings.aniskipAuto && enabled
                                onToggled: App.settings.aniskipAuto = checked
                            }
                        }
                    }

                    SettingsCard {
                        icon: "video"
                        title: qsTr("Picture")
                        category: "player"
                        side: 1

                        SettingRow {
                            id: upscalerRow
                            readonly property var choices: Ui.mpv ? Ui.mpv.upscalers : []
                            label: qsTr("Upscaler")
                            also: qsTr("sharper")
                            sublabel: App.settings.picture.upscaler === "vsr" && choices.some(choice => choice.id === "vsr" && choice.nvidia)
                                      ? qsTr("Turn it on in the NVIDIA App") : qsTr("Sharpens small videos")
                            more: App.settings.picture.upscaler === "vsr" ? qsTr("Turn on Super Resolution in the NVIDIA App; its quality setting applies.")
                                                                          : qsTr("Sharpens a video that is smaller than the screen")
                            options: choices.map(choice => choice.name)
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: upscalerRow.options
                                currentIndex: Math.max(0, upscalerRow.choices.findIndex(choice => choice.id === App.settings.picture.upscaler))
                                onActivated: index => Ui.mpv.pickUpscaler(upscalerRow.choices[index].id)
                            }
                        }

                        SettingRow {
                            label: qsTr("Smooth motion")
                            also: qsTr("judder interpolation")
                            sublabel: qsTr("Evens out the frame rate")
                            more: qsTr("Even movement where the video's frame rate does not suit the screen")
                            AppSwitch { checked: App.settings.smoothMotion; onToggled: App.settings.smoothMotion = checked }
                        }

                    }

                    SettingsCard {
                        icon: "contrast"
                        title: qsTr("Fix a problem")
                        category: "player"
                        side: 1

                        SettingRow {
                            label: qsTr("Too dark")
                            also: qsTr("brightness gamma")
                            sublabel: qsTr("Lifts dark scenes, black stays black")
                            more: qsTr("Dark scenes get lighter and black stays black")
                            AppSwitch { checked: App.settings.picture.tooDark; onToggled: App.settings.picture = { tooDark: checked } }
                        }

                        SettingRow {
                            label: qsTr("Stripes")
                            also: qsTr("banding")
                            sublabel: qsTr("Smooths skies and shadows")
                            more: qsTr("Removes the steps in skies and shadows, common in anime")
                            AppSwitch { checked: App.settings.picture.deband; onToggled: App.settings.picture = { deband: checked } }
                        }
                    }

                    SettingsCard {
                        icon: "sliders-horizontal"
                        title: qsTr("Controls")
                        category: "player"
                        side: 1

                        SettingRow {
                            label: qsTr("Short seek")
                            also: qsTr("skip forward back")
                            sublabel: qsTr("Seconds per press")
                            more: settingsPage.perPress(["seekBack", "seekForward"])
                            AppSpinBox {
                                from: 1; to: 600
                                value: App.settings.seekShort
                                onValueModified: App.settings.seekShort = value
                            }
                        }

                        SettingRow {
                            label: qsTr("Long seek")
                            also: qsTr("skip forward back")
                            sublabel: qsTr("Seconds per press")
                            more: settingsPage.perPress(["skipBack", "skipForward"])
                            AppSpinBox {
                                from: 1; to: 600
                                value: App.settings.seekLong
                                onValueModified: App.settings.seekLong = value
                            }
                        }

                        SettingSlider {
                            label: qsTr("Panel opacity")
                            also: qsTr("transparency")
                            sublabel: qsTr("The panel over the video")
                            from: 50; to: 100; stepSize: 5
                            unitSuffix: "%"
                            value: App.settings.panelOpacity
                            onMoved: (v) => App.settings.panelOpacity = v
                        }
                    }

                    SettingsCard {
                        icon: "picture-in-picture"
                        title: qsTr("Window")
                        category: "player"

                        SettingRow {
                            label: qsTr("Small player")
                            also: qsTr("mini player")
                            sublabel: qsTr("In a corner while you browse")
                            more: qsTr("In a corner while you browse other pages; drag to move, pull the inner corner to resize")
                            AppSwitch { checked: App.settings.miniPlayer; onToggled: App.settings.miniPlayer = checked }
                        }

                        SettingRow {
                            label: qsTr("Picture-in-picture when hidden")
                            sublabel: qsTr("When AoWave is minimised or covered")
                            more: qsTr("Moves a playing video to a small window on top when the app is minimised or covered")
                            AppSwitch { checked: App.settings.autoPip; onToggled: App.settings.autoPip = checked }
                        }
                    }
                }
            }

            Part {
                category: "audio"
                Group {
                    SettingsCard {
                        icon: "audio-lines"
                        title: qsTr("Audio")
                        category: "audio"

                        SettingRow {
                            label: qsTr("Prefer the dub")
                            sublabel: qsTr("Where a site has both")
                            more: qsTr("Where a site has both; off plays the original with subtitles")
                            AppSwitch { checked: App.settings.preferDub; onToggled: App.settings.preferDub = checked }
                        }

                        SettingRow {
                            label: qsTr("Audio language")
                            sublabel: qsTr("When a video has several")
                            more: qsTr("When a video has several; a show keeps what you picked for it")
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: [qsTr("Default")].concat(settingsPage.trackLanguages.map(language => language[1]))
                                currentIndex: 1 + settingsPage.trackLanguages.findIndex(language => language[0] === App.settings.audioLanguage)
                                onActivated: index => App.settings.audioLanguage = index === 0 ? "" : settingsPage.trackLanguages[index - 1][0]
                            }
                        }

                        SettingRow {
                            label: qsTr("Normalise volume")
                            also: qsTr("loudness")
                            sublabel: qsTr("Evens out loud and quiet scenes")
                            AppSwitch { checked: App.settings.normalizeAudio; onToggled: App.settings.normalizeAudio = checked }
                        }
                    }

                    SettingsCard {
                        icon: "captions"
                        title: qsTr("Subtitles")
                        category: "audio"
                        side: 1

                        SettingRow {
                            id: subtitleModeRow
                            label: qsTr("Show subtitles")
                            also: qsTr("captions")
                            sublabel: qsTr("Forced: signs and songs")
                            more: qsTr("Forced subtitles are the signs and songs a file marks as such")
                            options: [qsTr("Always"), qsTr("For foreign audio"), qsTr("Forced only")]
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: subtitleModeRow.options
                                currentIndex: App.settings.subtitleMode
                                onActivated: index => App.settings.subtitleMode = index
                            }
                        }

                        SettingRow {
                            label: qsTr("Subtitle language")
                            sublabel: qsTr("When a video has several")
                            more: qsTr("When a video has several; a show keeps what you picked for it")
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: [qsTr("Default")].concat(settingsPage.trackLanguages.map(language => language[1]))
                                currentIndex: 1 + settingsPage.trackLanguages.findIndex(language => language[0] === App.settings.subtitleLanguage)
                                onActivated: index => App.settings.subtitleLanguage = index === 0 ? "" : settingsPage.trackLanguages[index - 1][0]
                            }
                        }

                        SettingRow {
                            id: secondLanguageRow
                            readonly property var choices: [["", qsTr("Off")], ["show", qsTr("The show's own")]].concat(settingsPage.trackLanguages)
                            label: qsTr("Second subtitle language")
                            sublabel: qsTr("Two subtitles at once")
                            more: qsTr("Shows two subtitles at once, the show's own language on top; one the site lacks "
                                           + "is fetched from SubDL or Jimaku when it fits")
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: secondLanguageRow.choices.map(language => language[1])
                                currentIndex: Math.max(0, secondLanguageRow.choices.findIndex(language => language[0] === App.settings.secondSubtitleLanguage))
                                onActivated: index => App.settings.secondSubtitleLanguage = secondLanguageRow.choices[index][0]
                            }
                        }

                    }

                    SettingsCard {
                        icon: "search"
                        title: qsTr("Subtitle search")
                        category: "audio"

                        SettingRow {
                            label: qsTr("Subtitle search languages")
                            sublabel: qsTr("For SubDL")
                            more: qsTr("Languages SubDL searches for")
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: App.subtitleSearch.languages
                                textRole: "name"
                                valueRole: "code"
                                chosen: App.settings.subdlLanguages.split(",").filter(code => code.length > 0)
                                onToggled: (code, on) => {
                                    const next = chosen.filter(c => c !== code)
                                    if (on) next.push(code)
                                    if (next.length > 0) App.settings.subdlLanguages = next.join(",")
                                    else Ui.root.showWarning(qsTr("Keep at least one language for subtitle search."), qsTr("Subtitles"), "")
                                }
                            }
                        }

                        SettingRow {
                            label: qsTr("SubDL API key")
                            sublabel: qsTr("Free at subdl.com")
                            more: qsTr("Needed for subtitle search, free at subdl.com")
                            AppButton {
                                id: subdlApiKeyPage
                                visible: App.settings.subdlApiKey === ""
                                text: qsTr("Get key")
                                secondary: true
                                onClicked: Qt.openUrlExternally("https://subdl.com")
                            }
                            AppTextField {
                                text: App.settings.subdlApiKey
                                secret: true
                                Layout.preferredWidth: settingsPage.controlWidth - (subdlApiKeyPage.visible ? subdlApiKeyPage.implicitWidth + 8 : 0)
                                onEditingFinished: App.settings.subdlApiKey = text
                            }
                        }

                        SettingRow {
                            label: qsTr("Jimaku API key")
                            sublabel: qsTr("Free at jimaku.cc")
                            more: qsTr("Japanese subtitles for anime, free at jimaku.cc")
                            AppButton {
                                id: jimakuApiKeyPage
                                visible: App.settings.jimakuApiKey === ""
                                text: qsTr("Get key")
                                secondary: true
                                onClicked: Qt.openUrlExternally("https://jimaku.cc/account")
                            }
                            AppTextField {
                                text: App.settings.jimakuApiKey
                                secret: true
                                Layout.preferredWidth: settingsPage.controlWidth - (jimakuApiKeyPage.visible ? jimakuApiKeyPage.implicitWidth + 8 : 0)
                                onEditingFinished: App.settings.jimakuApiKey = text
                            }
                        }
                    }
                }
            }

            Part {
                category: "danmaku"
                Group {
                    SettingsCard {
                        id: countsCard
                        icon: "chart"
                        title: qsTr("This video")
                        category: "danmaku"
                        shown: Ui.mpv !== null && (Ui.mpv.state !== MpvPlayer.Stopped || Ui.mpv.isLoading)

                        SettingBlock {
                            id: counts
                            shown: countsCard.shown
                            label: qsTr("This video")
                            also: qsTr("danmaku count")
                            lined: false
                            Text {
                                text: qsTr("%L1 shown of %L2").arg(Ui.mpv?.danmakuDrawn ?? 0).arg(Ui.mpv?.danmakuTotal ?? 0)
                                color: Theme.textPrimary
                                font.pixelSize: Ui.tp(Theme.nameSize)
                            }
                            DanmakuShares {
                                Layout.fillWidth: true
                                counts: Ui.mpv?.danmakuCounts ?? []
                                total: Ui.mpv?.danmakuTotal ?? 0
                            }
                        }
                    }

                    SettingsCard {
                        title: qsTr("Danmaku")
                        category: "danmaku"

                        SettingRow {
                            label: qsTr("Show danmaku")
                            also: qsTr("comments")
                            sublabel: qsTr("For shows you have not turned it on or off for")
                            AppSwitch { checked: App.settings.danmakuEnabled; onToggled: App.settings.danmakuEnabled = checked }
                        }
                    }

                    SettingsCard {
                        title: qsTr("Danmaku")
                        category: "danmaku"
                        side: 1
                        plain: true
                        headed: false
                        shown: settingsPage.query === ""

                        DanmakuSample { Layout.fillWidth: true }
                    }

                    SettingsCard {
                        icon: "palette"
                        title: qsTr("Look")
                        category: "danmaku"
                        topic: "look"

                        SettingSlider {
                            label: qsTr("Size")
                            from: 50; to: 200; stepSize: 10
                            unitSuffix: "%"
                            commitOnRelease: true
                            value: App.settings.danmakuFontScale
                            onMoved: (v) => App.settings.danmakuFontScale = v
                        }

                        SettingSlider {
                            label: qsTr("Opacity")
                            also: qsTr("transparency")
                            from: 10; to: 100; stepSize: 5
                            unitSuffix: "%"
                            commitOnRelease: true
                            value: App.settings.danmakuOpacity
                            onMoved: (v) => App.settings.danmakuOpacity = v
                        }

                        SettingRow {
                            label: qsTr("Scroll speed")
                            options: Ui.danmakuStepNames("speed")
                            DanmakuStepBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                kind: "speed"
                                value: App.settings.danmakuSpeed
                                onPicked: step => App.settings.danmakuSpeed = step
                            }
                        }

                        SettingRow {
                            label: qsTr("Keep clear of subtitles")
                            sublabel: qsTr("Leaves the bottom free")
                            more: qsTr("Leaves the bottom of the picture to a subtitle while one shows")
                            AppSwitch { checked: App.settings.danmakuAvoidSubs; onToggled: App.settings.danmakuAvoidSubs = checked }
                        }

                        SettingRow {
                            label: qsTr("Font")
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.controlWidth
                                model: App.settings.fontFamilies
                                previewFont: index => App.settings.fontFamilies[index]
                                currentIndex: App.settings.fontFamilies.indexOf(App.settings.danmakuFont)
                                displayText: App.settings.danmakuFont
                                onActivated: index => App.settings.danmakuFont = App.settings.fontFamilies[index]
                            }
                        }

                        SettingRow {
                            label: qsTr("Bold")
                            AppSwitch { checked: App.settings.danmakuBold; onToggled: App.settings.danmakuBold = checked }
                        }

                        SettingRow {
                            id: danmakuOutlineRow
                            label: qsTr("Outline")
                            options: [qsTr("None"), qsTr("Outline"), qsTr("Outline + shadow")]
                            AppComboBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                model: danmakuOutlineRow.options
                                currentIndex: App.settings.danmakuOutline
                                onActivated: index => App.settings.danmakuOutline = index
                            }
                        }
                    }

                    SettingsCard {
                        icon: "layers"
                        title: qsTr("How many")
                        category: "danmaku"
                        topic: "look"
                        side: 1

                        SettingSlider {
                            label: qsTr("At once")
                            sublabel: qsTr("The best liked come first")
                            more: qsTr("Where a site counts likes, the best liked of each scene come first")
                            from: 1; to: App.settings.danmakuRoom; stepSize: 1
                            endText: qsTr("All that fit")
                            commitOnRelease: true
                            value: App.settings.danmakuAtOnce > 0 ? Math.min(App.settings.danmakuAtOnce, to) : to
                            onMoved: (v) => App.settings.danmakuAtOnce = v >= to ? 0 : v
                        }

                        SettingRow {
                            label: qsTr("Area")
                            sublabel: qsTr("How much of the picture they cover")
                            more: qsTr("How much of the picture comments may cover")
                            options: Ui.danmakuStepNames("area")
                            DanmakuStepBox {
                                Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                kind: "area"
                                value: App.settings.danmakuArea
                                onPicked: step => App.settings.danmakuArea = step
                            }
                        }

                        SettingRow {
                            label: qsTr("Kinds")
                            options: [qsTr("Scrolling"), qsTr("Top"), qsTr("Bottom"), qsTr("Special")]
                            Flow {
                                // its own implicitWidth follows the wrapping
                                readonly property real oneLine: Array.from(children).reduce((sum, kind) => kind.implicitWidth > 0 ? sum + kind.implicitWidth + spacing : sum, -spacing)
                                Layout.preferredWidth: Math.min(oneLine, rootCol.column * 0.75)
                                spacing: Ui.sp(8)
                                Repeater {
                                    model: [{ name: qsTr("Scrolling"), off: "danmakuBlockScroll" }, { name: qsTr("Top"), off: "danmakuBlockTop" },
                                            { name: qsTr("Bottom"), off: "danmakuBlockBottom" }, { name: qsTr("Special"), off: "danmakuBlockSpecial" }]
                                    Chip {
                                        required property var modelData
                                        label: modelData.name
                                        interactive: true
                                        checkable: true
                                        checked: !App.settings[modelData.off]
                                        onClicked: App.settings[modelData.off] = checked
                                        Tip { text: qsTr("Comments placed at a spot on the picture"); visible: parent.hovered && parent.modelData.off === "danmakuBlockSpecial" }
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        icon: "ban"
                        title: qsTr("Filters")
                        category: "danmaku"
                        topic: "filters"

                        SettingRow {
                            label: qsTr("Colours")
                            sublabel: qsTr("Off shows every comment in white")
                            AppSwitch { checked: !App.settings.danmakuBlockColour; onToggled: App.settings.danmakuBlockColour = !checked }
                        }

                        SettingRow {
                            label: qsTr("Hide repeats within 5 s")
                            AppSwitch { checked: App.settings.danmakuBlockRepeat; onToggled: App.settings.danmakuBlockRepeat = checked }
                        }

                        SettingBlock {
                            id: blockWordsBlock
                            label: qsTr("Block words")
                            also: qsTr("filter mute")
                            spacing: 6
                            // saved one word a line, which the danmaku layout reads
                            readonly property var words: App.settings.danmakuBlockWords.split("\n").map(word => word.trim())
                                                                                       .filter(word => word !== "")
                            function save(words) { App.settings.danmakuBlockWords = words.join("\n") }
                            function add(text) {
                                const word = text.trim()
                                blockWordField.text = ""
                                if (word !== "" && words.indexOf(word) < 0) save(words.concat([word]))
                            }
                            // at is the index if it had focus, which moves to the next word or the field
                            function remove(word, at) {
                                save(words.filter(kept => kept !== word))
                                if (at >= 0) Qt.callLater(focusWord, at)
                                Ui.offerUndo(qsTr("Removed “%1”.").arg(word), () => { if (words.indexOf(word) < 0) save(words.concat([word])) })
                            }
                            function focusWord(at) {
                                (wordChips.itemAt(Math.min(at, wordChips.count - 1)) ?? blockWordField).forceActiveFocus(Qt.TabFocusReason)
                            }
                            LabeledRow {
                                label: blockWordsBlock.label
                                sublabel: qsTr("Hides comments with any of these")
                                more: qsTr("Comments with any of these are hidden; a /pattern/ is a regular expression")
                                highlight: blockWordsBlock.searchHit ? settingsPage.query : ""
                            }
                            Flow {
                                id: blockedWords
                                Layout.fillWidth: true
                                visible: blockWordsBlock.words.length > 0
                                spacing: 6
                                Repeater {
                                    id: wordChips
                                    model: blockWordsBlock.words
                                    delegate: Chip {
                                        id: wordChip
                                        required property string modelData
                                        required property int index
                                        readonly property string problem: App.settings.blockPatternError(modelData)
                                        label: modelData
                                        width: Math.min(implicitWidth, blockedWords.width)
                                        removable: true
                                        tint: problem !== "" ? Theme.danger : "transparent"
                                        Accessible.description: problem
                                        onRemoved: blockWordsBlock.remove(modelData, activeFocus ? index : -1)
                                        Tip {
                                            visible: wordChip.hovered && (wordChip.cut || wordChip.problem !== "")
                                            text: wordChip.problem !== "" ? qsTr("Skipped: %1").arg(wordChip.problem) : wordChip.label
                                        }
                                    }
                                }
                            }
                            AppTextField {
                                id: blockWordField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Add a word or /pattern/")
                                Accessible.name: qsTr("Block words")
                                keepsFocus: true
                                onAccepted: blockWordsBlock.add(text)
                            }
                        }
                    }

                    SettingsCard {
                        id: likedCard
                        icon: "thumbs-up"
                        title: qsTr("Only liked ones")
                        category: "danmaku"
                        topic: "filters"
                        side: 1
                        // site 0 stands for Bilibili's own rating
                        readonly property var rules: [1, 2, 3, 5, 4, 6, 7, 8, 0].map(site => ({ site: site, name: site > 0 ? Ui.danmakuSites[site] : qsTr("Bilibili's level") }))
                        function least(site) { return site > 0 ? App.settings.danmakuLikes[site] : App.settings.danmakuMinWeight }
                        function setLeast(site, least) {
                            if (site > 0) App.settings.setDanmakuLikes(site, least)
                            else App.settings.danmakuMinWeight = least
                        }
                        readonly property var unset: rules.filter(rule => least(rule.site) === 0)

                        SettingRow {
                            label: likedCard.unset.length === likedCard.rules.length ? qsTr("All sites") : qsTr("All other sites")
                            sublabel: qsTr("Any number of likes")
                            options: likedCard.rules.map(rule => rule.name)
                            AppButton {
                                id: addRule
                                visible: likedCard.unset.length > 0
                                iconName: "plus"
                                text: qsTr("Add a site")
                                secondary: true
                                onClicked: ruleMenu.made().toggleFrom(addRule, addRule.width - ruleMenu.made().implicitWidth, addRule.height + 4)
                                Later {
                                    id: ruleMenu
                                    AppMenu {
                                        id: ruleMenuBox
                                        Instantiator {
                                            model: likedCard.unset
                                            delegate: Action {
                                                required property var modelData
                                                text: modelData.name
                                                // the pick takes this action out of the menu, which would then stay open
                                                onTriggered: Qt.callLater(likedCard.setLeast, modelData.site, 1)
                                            }
                                            onObjectAdded: (index, object) => ruleMenuBox.insertAction(index, object as Action)
                                            onObjectRemoved: (index, object) => ruleMenuBox.removeAction(object as Action)
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: likedCard.rules
                            delegate: SettingRow {
                                id: ruleRow
                                required property var modelData
                                shown: likedCard.least(modelData.site) > 0
                                label: modelData.name
                                sublabel: modelData.site > 0 ? "" : qsTr("Its own rating, up to 11")
                                also: qsTr("Likes")
                                DanmakuStepBox {
                                    Layout.preferredWidth: settingsPage.fit(implicitWidth)
                                    kind: ruleRow.modelData.site > 0 ? "likes" : "level"
                                    value: likedCard.least(ruleRow.modelData.site)
                                    onPicked: step => {
                                        likedCard.setLeast(ruleRow.modelData.site, step)
                                        if (step === 0) addRule.forceActiveFocus(Qt.OtherFocusReason)
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        id: danmakuCard
                        plain: true
                        across: true
                        title: qsTr("Danmaku")
                        category: "danmaku"

                        AppButton {
                            visible: danmakuCard.whole
                            iconName: "rotate-ccw"
                            text: qsTr("Reset all")
                            secondary: true
                            Accessible.description: qsTr("Puts the look and filters back; Show danmaku and Block words stay")
                            onClicked: {
                                const before = App.settings.resetDanmakuAppearance()
                                Ui.offerUndo(qsTr("Danmaku settings reset."), () => App.settings.restoreDanmakuAppearance(before))
                            }
                        }
                    }
                }
            }

            Part {
                category: "providers"
                Group {
                    SettingsCard {
                        id: providersCard
                        icon: "plugin"
                        title: qsTr("Providers")
                        also: qsTr("sites sources login")
                        category: "providers"
                        across: true
                        plain: true

                        RowLayout {
                            Layout.fillWidth: true
                            visible: providersCard.whole
                            spacing: 12
                            CardHint {
                                text: providerOrder.enabledCount === 1 ? qsTr("Browse needs a provider, so one always stays on.")
                                                                       : qsTr("Drag to change the order; Browse opens on the first.")
                            }
                            AppButton {
                                Layout.preferredHeight: Ui.controlHeight
                                text: qsTr("Test all")
                                iconName: "pulse"
                                flat: true
                                onClicked: {
                                    const running = Object.assign({}, settingsPage.testing)
                                    for (const provider of App.providers.ordered) {
                                        if (!provider.enabled || running[provider.name]) continue
                                        running[provider.name] = true
                                        App.providers.testProvider(provider.name)
                                    }
                                    settingsPage.testing = running
                                    App.providers.testRelay()
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            visible: providersCard.whole
                            spacing: 16
                            GroupBox {
                                text: qsTr("All")
                                state_: App.providers.allCheckState
                                onPicked: on => App.providers.setAllEnabled(on)
                            }
                            Repeater {
                                // by number, so a box keeps the keys while the list behind it changes
                                model: App.providers.languageGroups.length
                                delegate: GroupBox {
                                    required property int index
                                    readonly property var group: App.providers.languageGroups[index]
                                    text: group.label
                                    state_: group.checkState
                                    onPicked: on => App.providers.setLanguageEnabled(group.language, on)
                                }
                            }
                        }
                    }

                    SettingsCard {
                        icon: "plugin"
                        title: qsTr("Providers")
                        category: "providers"
                        across: true
                        headed: false

                        Column {
                            id: providerOrder
                            Layout.fillWidth: true
                            visible: providersCard.whole || settingsPage.hitsIn(providerOrder) > 0
                            spacing: 0
                            readonly property bool tight: width < Ui.sp(440)
                            readonly property real rowHeight: Ui.sp(tight ? 90 : 54)
                            readonly property real rowStep: rowHeight + spacing
                            readonly property int count: App.providers.ordered.length
                            readonly property int firstEnabled: App.providers.ordered.findIndex(p => p.enabled)
                            readonly property int enabledCount: App.providers.ordered.filter(p => p.enabled).length
                            property int dragFrom: -1
                            property int dropAt: -1
                            property var dragRow: null
                            property real startY: 0
                            // the pointer in scene coordinates, so a scroll under a still pointer moves the drop too
                            property point pointer

                            function hold(row, at) {
                                pointer = at
                                // the drag counts in rows of one height, so an open account closes first
                                if (settingsPage.openedSite !== "") {
                                    const stood = row.mapToItem(settingsScroll.contentItem, 0, 0).y
                                    settingsPage.openedSite = ""
                                    for (let i = 0; i < providerRows.count; ++i) (providerRows.itemAt(i) as Column).forceLayout()
                                    forceLayout()
                                    pageKeys.scrollTo(settingsScroll.contentY - stood + row.mapToItem(settingsScroll.contentItem, 0, 0).y)
                                }
                                startY = mapFromItem(null, at.x, at.y).y
                                row.dragOffset = 0
                                dragRow = row
                                dropAt = row.index
                                dragFrom = row.index
                            }
                            function follow() {
                                if (!dragRow) return
                                const y = mapFromItem(null, pointer.x, pointer.y).y
                                dragRow.dragOffset = Math.max(-dragFrom * rowStep, Math.min((count - 1 - dragFrom) * rowStep, y - startY))
                                dropAt = Math.max(0, Math.min(count - 1, dragFrom + Math.round((y - startY) / rowStep)))
                            }
                            function finish(commit) {
                                const from = dragFrom, to = dropAt
                                if (dragRow) dragRow.dragOffset = 0
                                dragRow = null
                                dragFrom = -1
                                dropAt = -1
                                if (commit && from >= 0 && to >= 0 && from !== to) App.providers.moveProvider(from, to)
                            }
                            function step(from, to, button) {
                                const keyed = button.activeFocus
                                App.providers.moveProvider(from, to)
                                if (keyed) providerRows.itemAt(to).takeKeys(to < from)
                            }
                            Timer {
                                interval: 16
                                repeat: true
                                running: providerOrder.dragFrom >= 0
                                onTriggered: {
                                    const y = room.mapFromItem(null, providerOrder.pointer.x, providerOrder.pointer.y).y
                                    const edge = Ui.sp(48)
                                    const step = y < edge ? -(edge - y) / 3
                                               : y > room.height - edge ? (y - room.height + edge) / 3 : 0
                                    if (step === 0) return
                                    pageKeys.scrollTo(settingsScroll.contentY + step)
                                    providerOrder.follow()
                                }
                            }

                            Repeater {
                                id: providerRows
                                model: providerOrder.count
                                delegate: Column {
                                    id: entry
                                    required property int index
                                    readonly property var provider: App.providers.ordered[index] ?? ({})
                                    readonly property var site: provider.account ?? null
                                    readonly property bool dragging: providerOrder.dragFrom === index
                                    readonly property real shift: {
                                        const from = providerOrder.dragFrom, to = providerOrder.dropAt
                                        if (from < 0 || dragging) return 0
                                        if (from < to && index > from && index <= to) return -providerOrder.rowStep
                                        if (from > to && index >= to && index < from) return providerOrder.rowStep
                                        return 0
                                    }
                                    readonly property int place: dragging ? providerOrder.dropAt : index + Math.round(shift / providerOrder.rowStep)
                                    readonly property bool lastOn: provider.enabled === true && providerOrder.enabledCount === 1
                                    readonly property bool searchHit: settingsPage.query !== "" && String(provider.name).toLowerCase().includes(settingsPage.query)
                                    readonly property bool foundInside: settingsPage.query !== "" && !providersCard.whole && settingsPage.hitsIn(accountBox) > 0
                                    property real dragOffset: 0
                                    property var stats: ({})
                                    readonly property bool signedIn: site !== null && site.signedIn && !settingsPage.leaving.includes(site.label)
                                    readonly property bool refused: signedIn && site.problem !== "" && !site.unreachable
                                    readonly property bool settled: signedIn && !refused
                                    readonly property bool wrong: refused || (signedIn && site.caution !== "")
                                    readonly property int waiting: signedIn && site.syncsProgress ? settingsPage.waitingServices.reduce((sum, name) => sum + App.library.syncOutboxCounts[name], 0) : 0
                                    readonly property string standing: !signedIn ? ""
                                        : refused ? site.problem
                                        : [site.caution !== "" ? site.caution : site.name !== "" ? qsTr("Signed in as %1").arg(site.name) : qsTr("Signed in"),
                                           waiting > 0 ? (waiting === 1 ? qsTr("1 update waiting") : qsTr("%1 updates waiting").arg(waiting))
                                                       : site.syncsProgress && App.settings.bilibiliSync ? qsTr("syncs your place") : ""].filter(part => part !== "").join(" · ")
                                    readonly property var result: settingsPage.tested[provider.name] ?? null
                                    readonly property bool failing: result ? !result.ok : stats.failing === true
                                    readonly property int ms: result ? result.elapsedMs : stats.medianMs ?? 0
                                    readonly property string answers: failing ? qsTr("Did not answer") : ms > 0 ? qsTr("Answers in %1 s").arg((ms / 1000).toFixed(1)) : ""
                                    function takeKeys(up) { (up && up_.enabled || !down.enabled ? up_ : down).forceActiveFocus(Qt.TabFocusReason) }

                                    width: providerOrder.width
                                    visible: providersCard.whole || searchHit || foundInside
                                    z: dragging ? 2 : 0
                                    spacing: 0

                                    function refresh() { stats = App.providers.health(provider.name) }
                                    onProviderChanged: refresh()
                                    onVisibleChanged: if (visible) refresh()
                                    Connections {
                                        target: App.providers
                                        function onHealthChanged() { entry.refresh() }
                                    }

                                    ListRow {
                                        id: providerRow
                                        width: parent.width
                                        height: providerOrder.rowHeight
                                        hovered: rowHover.hovered
                                        last: entry.index === providerOrder.count - 1
                                        transform: Translate {
                                            y: entry.dragging ? entry.dragOffset : entry.shift
                                            // only while a row is held, as on the drop the rows are already in place
                                            Behavior on y {
                                                enabled: !entry.dragging && providerOrder.dragFrom >= 0
                                                NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic }
                                            }
                                        }

                                        HoverHandler { id: rowHover }

                                        Item {
                                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom
                                                      right: providerOrder.tight ? parent.right : controls.left }
                                            opacity: entry.provider.enabled ? 1 : 0.5
                                            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }

                                            Item {
                                                id: gripArea
                                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                                width: Ui.sp(36)
                                                Grid {
                                                    anchors.centerIn: parent
                                                    columns: 2
                                                    spacing: 3
                                                    Repeater {
                                                        model: 6
                                                        Rectangle {
                                                            width: Ui.sp(3.5); height: width; radius: width / 2
                                                            color: gripMouse.containsMouse || entry.dragging ? Theme.textSecondary : Theme.textMuted
                                                        }
                                                    }
                                                }
                                                MouseArea {
                                                    id: gripMouse
                                                    anchors.fill: parent
                                                    // a search hides rows, so a move would pass ones out of sight
                                                    enabled: providersCard.whole
                                                    hoverEnabled: true
                                                    preventStealing: true
                                                    cursorShape: !enabled ? Qt.ArrowCursor : entry.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                                    onPressed: (mouse) => providerOrder.hold(entry, mapToItem(null, mouse.x, mouse.y))
                                                    onPositionChanged: (mouse) => {
                                                        if (!pressed) return
                                                        providerOrder.pointer = mapToItem(null, mouse.x, mouse.y)
                                                        providerOrder.follow()
                                                    }
                                                    onReleased: providerOrder.finish(true)
                                                    onCanceled: providerOrder.finish(false)
                                                }
                                            }

                                            SiteLogo {
                                                id: logo
                                                anchors { left: gripArea.right; verticalCenter: names.verticalCenter }
                                                site: entry.provider.name ?? ""
                                                implicitWidth: Ui.sp(40)
                                            }

                                            ColumnLayout {
                                                id: names
                                                anchors { left: logo.right; leftMargin: Ui.sp(12); right: parent.right; rightMargin: Ui.sp(8)
                                                          verticalCenter: parent.verticalCenter
                                                          verticalCenterOffset: providerOrder.tight ? -Ui.sp(17) : 0 }
                                                spacing: 0
                                                Row {
                                                    spacing: Ui.sp(10)
                                                    Text {
                                                        id: siteName
                                                        width: Math.min(implicitWidth, names.width)
                                                        elide: Text.ElideRight
                                                        text: entry.searchHit ? Ui.marked(entry.provider.name, settingsPage.query) : entry.provider.name
                                                        textFormat: entry.searchHit ? Text.StyledText : Text.PlainText
                                                        color: Theme.textPrimary
                                                        font.pixelSize: Ui.tp(Theme.bodySize)
                                                    }
                                                    Text {
                                                        visible: entry.place === providerOrder.firstEnabled && implicitWidth < names.width - siteName.width - Ui.sp(10)
                                                        anchors.baseline: siteName.baseline
                                                        text: qsTr("Browse opens here")
                                                        color: Theme.textMuted
                                                        font.pixelSize: Ui.tp(Theme.captionSize)
                                                    }
                                                }
                                                Text {
                                                    id: offer
                                                    Layout.fillWidth: true
                                                    text: entry.failing ? entry.answers : entry.wrong ? entry.standing
                                                          : [entry.standing, entry.answers, entry.provider.language, (entry.provider.types ?? []).join(", ")].filter(part => !!part).join(" · ")
                                                    HoverHandler { id: offerHover }
                                                    Tip {
                                                        visible: offerHover.hovered && text !== ""
                                                        text: [offer.truncated ? offer.text : "",
                                                               entry.result ? (entry.result.ok ? (entry.result.results === 1 ? qsTr("1 result") : qsTr("%1 results").arg(entry.result.results)) : entry.result.error)
                                                               : entry.stats.requests > 0 ? qsTr("%1 of %2 requests failed this session").arg(entry.stats.failures ?? 0).arg(entry.stats.requests) : ""].filter(part => part !== "").join("\n")
                                                    }
                                                    elide: Text.ElideRight
                                                    color: entry.failing || entry.refused ? Theme.textDanger : entry.wrong ? Theme.textWarning : Theme.textMuted
                                                    font.pixelSize: Ui.tp(Theme.captionSize)
                                                }
                                            }
                                        }

                                        Row {
                                            id: controls
                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter
                                                      verticalCenterOffset: providerOrder.tight ? Ui.sp(22) : 0 }
                                            spacing: Ui.sp(6)

                                            AppSpinner {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: settingsPage.testing[entry.provider.name] === true
                                                running: visible
                                                radius: 7
                                                width: Ui.sp(18)
                                                height: Ui.sp(18)
                                            }
                                            AppButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: entry.site !== null
                                                secondary: !entry.refused
                                                text: entry.site === null ? "" : entry.settled || accountBox.shown ? qsTr("Account")
                                                      : entry.signedIn ? qsTr("Sign in again") : qsTr("Sign in")
                                                Accessible.name: text + " " + entry.provider.name
                                                onClicked: {
                                                    const signing = !entry.settled && !accountBox.shown
                                                    settingsPage.openedSite = accountBox.shown ? "" : entry.provider.name
                                                    if (signing) entry.site.signIn()
                                                }
                                            }
                                            AppButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                height: Ui.controlHeight
                                                flat: true
                                                text: qsTr("Test")
                                                Accessible.name: text + " " + entry.provider.name
                                                onClicked: {
                                                    const name = entry.provider.name
                                                    if (settingsPage.testing[name]) return
                                                    settingsPage.testing = Object.assign({}, settingsPage.testing, { [name]: true })
                                                    App.providers.testProvider(name)
                                                }
                                            }
                                            IconButton {
                                                id: up_
                                                size: "small"
                                                anchors.verticalCenter: parent.verticalCenter
                                                iconName: "arrow-up"
                                                enabled: providersCard.whole && entry.place > 0
                                                opacity: !rowHover.hovered && !up_.activeFocus && !down.activeFocus ? 0 : enabled ? 1 : 0.5
                                                tip: qsTr("Move up")
                                                accessibleName: tip + " " + entry.provider.name
                                                onClicked: providerOrder.step(entry.index, entry.index - 1, up_)
                                            }
                                            IconButton {
                                                id: down
                                                size: "small"
                                                anchors.verticalCenter: parent.verticalCenter
                                                iconName: "arrow-down"
                                                enabled: providersCard.whole && entry.place < providerOrder.count - 1
                                                opacity: !rowHover.hovered && !up_.activeFocus && !down.activeFocus ? 0 : enabled ? 1 : 0.5
                                                tip: qsTr("Move down")
                                                accessibleName: tip + " " + entry.provider.name
                                                onClicked: providerOrder.step(entry.index, entry.index + 1, down)
                                            }
                                            Item { width: 6; height: 1 }
                                            AppSwitch {
                                                anchors.verticalCenter: parent.verticalCenter
                                                checked: entry.provider.enabled === true
                                                enabled: !entry.lastOn
                                                Accessible.name: entry.provider.name
                                                onClicked: {
                                                    App.providers.setProviderEnabled(entry.provider.name, checked)
                                                    checked = Qt.binding(() => entry.provider.enabled === true)
                                                }
                                                Tip {
                                                    visible: parent.hovered
                                                    text: parent.checked ? qsTr("Turn off") : qsTr("Turn on")
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        id: accountBox
                                        readonly property bool shown: entry.site !== null && settingsPage.openedSite === entry.provider.name
                                        readonly property bool wanted: shown || settingsPage.wholeWanted
                                        property bool had: false
                                        onWantedChanged: if (wanted) had = true
                                        Component.onCompleted: if (wanted) had = true
                                        visible: shown || entry.foundInside
                                        width: parent.width
                                        height: accountLoader.height + Ui.sp(52)
                                        Card { anchors { fill: parent; leftMargin: Ui.sp(36); topMargin: Ui.sp(10); bottomMargin: Ui.sp(14) } }
                                        Loader {
                                            id: accountLoader
                                            anchors { left: parent.left; right: parent.right; margins: Ui.sp(16); leftMargin: Ui.sp(52) }
                                            y: Ui.sp(24)
                                            active: entry.site !== null && (accountBox.wanted || accountBox.had)
                                            sourceComponent: SiteAccount { site: entry.site }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Part {
                category: "trackers"
                Group {
                    SettingsCard {
                        title: "Mangayomi"
                        category: "trackers"
                        across: true
                        headed: false
                        plain: true

                        SettingBlock {
                            id: mangayomiRow
                            readonly property bool unpairing: settingsPage.leaving.includes("Mangayomi")
                            property bool pairing: false
                            readonly property bool linked: App.mangayomi.paired && !unpairing
                            readonly property bool busy: App.mangayomi.syncing || pairing
                            // still paired while Unpair waits behind its Undo
                            readonly property bool takesLink: !App.mangayomi.paired || linked && App.mangayomi.mustPair
                            readonly property string when: !linked ? "" : App.mangayomi.lastSync > 0 ? Ui.ago(App.mangayomi.lastSync / 1000) : qsTr("Not synced yet")
                            function pair() {
                                if (pairing || pairLink.text.trim() === "") return
                                pairing = true
                                App.mangayomi.pair(pairLink.text)
                            }
                            label: qsTr("Sync with your phone")
                            lined: false

                            Item {
                                id: phone
                                readonly property bool linked: mangayomiRow.linked
                                readonly property bool busy: mangayomiRow.busy
                                readonly property string when: mangayomiRow.when
                                Layout.fillWidth: true
                                implicitHeight: Math.max(Ui.sp(140), phoneWords.implicitHeight + Ui.sp(36), phoneLook.skin?.tall ?? 0)
                                transform: Translate { x: phoneLook.skin?.drift ?? 0 }
                                Skinned { id: phoneLook; anchors.fill: parent; part: "Phone"; control: phone }
                                ColumnLayout {
                                    id: phoneWords
                                    readonly property color ink: phoneLook.skin?.ink ?? Theme.textPrimary
                                    Place.slip: phoneLook.skin?.frame.slip ?? false
                                    x: Ui.sp(24)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(Ui.sp(560), phone.width - Ui.sp(48) - (phoneLook.skin?.inset ?? 0))
                                    spacing: Ui.sp(4)
                                    Heading { text: "Mangayomi"; color: phoneWords.ink; ruled: !Theme.look.heading.plate; size: ruled ? Theme.headingSize : 28 }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.bottomMargin: Ui.sp(8)
                                        text: mangayomiRow.pairing ? qsTr("Waiting for the hub to allow AoWave…")
                                              : !mangayomiRow.linked ? qsTr("Shares your lists, marks and History with your phone")
                                              : App.mangayomi.syncing ? qsTr("Syncing…")
                                              : App.mangayomi.mustPair ? App.mangayomi.lastError + " " + qsTr("Pair again with a new link.")
                                              : App.mangayomi.lastError !== "" ? App.mangayomi.lastError
                                              : [App.mangayomi.hub.replace(/^https?:\/\/|:\d+\/?$/g, ""),
                                                 App.mangayomi.shows === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(App.mangayomi.shows)]
                                                .concat(phoneLook.skin?.draws ? [] : [mangayomiRow.when]).join(" · ")
                                        color: mangayomiRow.linked && !mangayomiRow.busy && App.mangayomi.lastError !== "" ? Ui.shadesOf(phoneWords).bad : phoneWords.ink
                                        font.pixelSize: Ui.tp(Theme.bodySize)
                                        wrapMode: Text.Wrap
                                    }
                                    RowLayout {
                                        spacing: Ui.sp(10)
                                        Connections {
                                            target: App.mangayomi
                                            function onPairFinished(ok) {
                                                mangayomiRow.pairing = false
                                                if (ok) pairLink.text = ""
                                            }
                                        }
                                        AppTextField {
                                            id: pairLink
                                            visible: mangayomiRow.takesLink
                                            iconName: "smartphone"
                                            placeholderText: qsTr("Pairing link")
                                            Layout.fillWidth: true
                                            Layout.maximumWidth: Ui.sp(320)
                                            onAccepted: mangayomiRow.pair()
                                        }
                                        AppButton {
                                            visible: mangayomiRow.takesLink
                                            secondary: mangayomiRow.pairing
                                            text: mangayomiRow.pairing ? qsTr("Cancel") : qsTr("Pair")
                                            enabled: mangayomiRow.pairing || pairLink.text.trim() !== ""
                                            onClicked: {
                                                if (!mangayomiRow.pairing) { mangayomiRow.pair(); return }
                                                App.mangayomi.cancelPairing()
                                                mangayomiRow.pairing = false
                                            }
                                        }
                                        AppButton {
                                            visible: mangayomiRow.linked && !App.mangayomi.mustPair
                                            iconName: "refresh-cw"
                                            text: qsTr("Sync now")
                                            enabled: !App.mangayomi.syncing
                                            onClicked: App.mangayomi.syncNow()
                                        }
                                        AppButton {
                                            visible: mangayomiRow.linked
                                            secondary: true
                                            text: qsTr("Unpair")
                                            onClicked: settingsPage.signOutLater([{ title: "Mangayomi", phone: true, signOut: () => App.mangayomi.unpair() }])
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        id: watchListsCard
                        icon: "list-checks"
                        title: qsTr("Watch lists")
                        also: qsTr("login tracking") + " " + qsTr("Sign in")
                        category: "trackers"
                        across: true

                        plain: true
                        items: HeadSwitch {
                            enabled: App.trackers.authenticatedCount > 0
                            label: qsTr("Update by themselves")
                            sublabel: qsTr("Sends progress once an episode counts as watched")
                            reason: qsTr("Needs a signed-in account")
                            checked: App.settings.trackerAutoPush && enabled
                            onToggled: on => App.settings.trackerAutoPush = on
                        }

                        Item {
                            id: trackerTiles
                            readonly property Measures.OfTile cut: Theme.look.settings.tile
                            readonly property int columns: width >= Ui.sp(720) ? 2 : 1
                            readonly property real cell: (width - (columns - 1) * Ui.sp(cut.gapX)) / columns
                            // itemAt gives null for a tile still being made, and nothing would ask again
                            property int made: 0
                            function shownBefore(index) {
                                void made
                                const shown = []
                                for (let i = 0; i < index; ++i) if (tiles.itemAt(i)?.shown) shown.push(tiles.itemAt(i))
                                return shown
                            }
                            Layout.fillWidth: true
                            Layout.topMargin: Ui.sp(cut.over)
                            implicitHeight: shownBefore(tiles.count).reduce((end, tile) => Math.max(end, tile.y + tile.height), 0)
                            visible: watchListsCard.whole || settingsPage.hitsIn(trackerTiles) > 0

                            Repeater {
                                id: tiles
                                model: App.trackers
                                onItemAdded: ++trackerTiles.made
                                onItemRemoved: --trackerTiles.made
                                delegate: Item {
                                    id: tracker
                                    Place.slip: trackerTiles.cut.slip
                                    readonly property Shades pal: Ui.shadesOf(tracker)
                                    required property int index
                                    readonly property bool shown: watchListsCard.whole || searchHit
                                    readonly property var before: trackerTiles.shownBefore(index)
                                    readonly property Item above: before[before.length - trackerTiles.columns] ?? null
                                    required property string name
                                    required property bool authenticated
                                    required property string account
                                    required property bool checking
                                    required property bool refused
                                    required property real checkedAt
                                    required property string pendingCode
                                    // "app", "password" or "key"
                                    readonly property string way: App.trackers.signInWith(name)
                                    readonly property bool leaving: settingsPage.leaving.includes(name)
                                    readonly property bool signedIn: authenticated && !leaving
                                    readonly property bool known: {
                                        void App.trackers.authenticatedCount
                                        return way === "app" && App.trackers.canAuthenticate(name)
                                    }
                                    property bool opened: false
                                    readonly property bool asks: opened && (!signedIn || refused)
                                    readonly property bool searchHit: settingsPage.query !== "" && name.toLowerCase().includes(settingsPage.query)
                                    readonly property string checked: {
                                        if (checkedAt <= 0) return qsTr("Not checked yet")
                                        const at = new Date(checkedAt)
                                        return (at.toDateString() === new Date(Ui.now).toDateString() ? "" : Ui.dateText(at, "dayYear") + " ") + Ui.clockText(at)
                                    }
                                    onAuthenticatedChanged: if (authenticated) opened = false

                                    function begin() {
                                        if (known) return App.trackers.authenticate(name)
                                        opened = true
                                        Qt.callLater(() => (formSpot.item as SignInForm)?.focusFirst())
                                    }
                                    function signOutLater() {
                                        const name = tracker.name
                                        settingsPage.signOutLater([{ title: name, signOut: () => App.trackers.signOut(name) }])
                                    }

                                    readonly property int place: before.length
                                    x: before.length % trackerTiles.columns * (trackerTiles.cell + Ui.sp(trackerTiles.cut.gapX))
                                    y: above ? above.y + above.height + Ui.sp(trackerTiles.cut.gapY) : 0
                                    width: trackerTiles.cell
                                    visible: shown
                                    implicitHeight: Math.max(Ui.sp(trackerTiles.cut.high), trackerCol.implicitHeight + Ui.sp(24))
                                    Skinned { anchors.fill: parent; part: "Service"; control: tracker }

                                    ColumnLayout {
                                        id: trackerCol
                                        anchors { left: parent.left; right: parent.right; leftMargin: Ui.sp(trackerTiles.cut.left); rightMargin: Ui.sp(trackerTiles.cut.right) }
                                        y: Ui.sp(12)
                                        spacing: Ui.sp(10)

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Ui.sp(trackerTiles.cut.apart)
                                            Picture {
                                                Layout.preferredWidth: Ui.sp(32)
                                                Layout.preferredHeight: Ui.sp(32)
                                                source: Ui.trackerIcon(tracker.name)
                                                sourceSize: Qt.size(96, 96)
                                                mipmap: true
                                                fillMode: Image.PreserveAspectFit
                                                opacity: tracker.signedIn ? 1 : 0.7
                                                layer.enabled: !tracker.signedIn
                                                layer.effect: MultiEffect { saturation: -1 }
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 0
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: tracker.searchHit ? Ui.marked(tracker.name, settingsPage.query) : tracker.name
                                                    textFormat: tracker.searchHit ? Text.StyledText : Text.PlainText
                                                    color: tracker.pal.text
                                                    font { pixelSize: Ui.tp(Theme.bodySize) }
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: !tracker.signedIn ? qsTr("Not signed in")
                                                          : tracker.refused ? qsTr("%1 did not accept the saved sign-in.").arg(tracker.name)
                                                          : tracker.account !== "" ? qsTr("Signed in as %1").arg(tracker.account) : qsTr("Signed in")
                                                    color: tracker.signedIn && tracker.refused ? tracker.pal.bad : tracker.pal.sub
                                                    font.pixelSize: Ui.tp(Theme.captionSize)
                                                    wrapMode: Text.Wrap
                                                    maximumLineCount: 2
                                                    elide: Text.ElideRight
                                                    leftPadding: tick.active ? Ui.sp(20) : 0
                                                    Loader {
                                                        id: tick
                                                        active: trackerTiles.cut.mark !== "" && tracker.signedIn
                                                        y: Ui.sp(3)
                                                        sourceComponent: Tinted { width: Ui.sp(13); height: width; source: Theme.art(trackerTiles.cut.mark); ink: Theme.pal.primary }
                                                    }
                                                }
                                            }
                                            IconButton {
                                                size: "large"
                                                visible: tracker.known && (!tracker.signedIn || tracker.refused) && !tracker.asks
                                                iconName: "pencil"
                                                tip: qsTr("Client ID")
                                                accessibleName: tip + " " + tracker.name
                                                onClicked: tracker.opened = true
                                            }
                                            IconButton {
                                                size: "large"
                                                visible: tracker.signedIn
                                                iconName: "refresh-cw"
                                                busy: tracker.checking
                                                tip: qsTr("Check now") + "\n" + qsTr("Last checked") + ": " + tracker.checked
                                                accessibleName: qsTr("Check now") + " " + tracker.name
                                                onClicked: App.trackers.check(tracker.name)
                                            }
                                            IconButton {
                                                size: "large"
                                                visible: tracker.signedIn && tracker.refused
                                                iconName: "log-out"
                                                tip: qsTr("Sign out")
                                                accessibleName: tip + " " + tracker.name
                                                onClicked: tracker.signOutLater()
                                            }
                                            AppButton {
                                                secondary: tracker.signedIn || tracker.asks || trackerTiles.cut.framed
                                                enabled: !tracker.leaving
                                                text: tracker.asks ? qsTr("Close") : tracker.signedIn && !tracker.refused ? qsTr("Sign out")
                                                      : tracker.signedIn ? qsTr("Sign in again") : qsTr("Sign in")
                                                Accessible.name: text + " " + tracker.name
                                                onClicked: {
                                                    if (tracker.asks) tracker.opened = false
                                                    else if (tracker.signedIn && !tracker.refused) tracker.signOutLater()
                                                    else tracker.begin()
                                                }
                                            }
                                        }

                                        Once {
                                            Layout.fillWidth: true
                                            wanted: tracker.pendingCode !== ""
                                            sourceComponent: RowLayout {
                                                spacing: 8
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Enter %1 on the %2 page that opened").arg(tracker.pendingCode).arg(tracker.name)
                                                    color: tracker.pal.text
                                                    font.pixelSize: Ui.tp(Theme.bodySize)
                                                    wrapMode: Text.Wrap
                                                }
                                                AppButton {
                                                    text: qsTr("Copy")
                                                    secondary: true
                                                    onClicked: App.copyToClipboard(tracker.pendingCode)
                                                }
                                                AppButton {
                                                    text: qsTr("Cancel")
                                                    secondary: true
                                                    onClicked: App.trackers.cancelSignIn(tracker.name)
                                                }
                                            }
                                        }

                                        Once {
                                            id: formSpot
                                            Layout.fillWidth: true
                                            wanted: tracker.asks
                                            sourceComponent: SignInForm { name: tracker.name; way: tracker.way; pal: tracker.pal }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        icon: "plugin"
                        title: qsTr("Sites")
                        also: qsTr("login")
                        category: "trackers"
                        side: 1
                        shown: siteAccounts.count > 0

                        Repeater {
                            id: siteAccounts
                            model: App.providers.ordered.filter(provider => provider.account)
                            delegate: SettingRow {
                                id: siteRow
                                required property var modelData
                                readonly property var site: modelData.account
                                readonly property bool signedIn: site.signedIn && !settingsPage.leaving.includes(site.label)
                                label: modelData.name
                                sublabel: !signedIn ? qsTr("Not signed in") : site.name !== "" ? qsTr("Signed in as %1").arg(site.name) : qsTr("Signed in")
                                AppButton {
                                    text: siteRow.signedIn ? qsTr("Show") : qsTr("Sign in")
                                    Accessible.name: text + " " + siteRow.label
                                    secondary: true
                                    onClicked: settingsPage.open("providers", siteRow.label)
                                }
                            }
                        }
                    }

                    SettingsCard {
                        icon: "message-circle"
                        title: "Discord"
                        category: "trackers"

                        SettingRow {
                            label: "Rich Presence"
                            also: qsTr("status")
                            sublabel: qsTr("Shows what you watch on your profile")
                            AppSwitch { checked: App.settings.discordEnabled; onToggled: App.settings.discordEnabled = checked }
                        }

                        SettingRow {
                            enabled: App.settings.discordEnabled
                            reason: qsTr("Needs Rich Presence")
                            label: qsTr("Hide the title")
                            AppSwitch { checked: App.settings.discordPrivate; onToggled: App.settings.discordPrivate = checked }
                        }
                    }

                    SettingsCard {
                        id: signedInCard
                        plain: true
                        across: true
                        title: qsTr("Accounts")
                        also: qsTr("Sign out of all")
                        category: "trackers"
                        shown: settingsPage.signIns.length > 0

                        AppButton {
                            id: signOutAll
                            visible: signedInCard.whole
                            iconName: "log-out"
                            text: qsTr("Sign out of all")
                            secondary: true
                            onClicked: settingsPage.signOutLater(settingsPage.signIns)
                            Tip { visible: signOutAll.hovered; text: settingsPage.signIns.map(account => account.title).join(", ") }
                        }
                    }
                }
            }

            Part {
                category: "data"
                Group {
                    SettingsCard {
                        icon: "download"
                        title: qsTr("Downloads")
                        category: "data"
                        topic: "downloads"

                        SettingBlock {
                            id: folderBlock
                            label: qsTr("Folder")
                            also: qsTr("Download folder") + " " + qsTr("location")
                            GridLayout {
                                Layout.minimumHeight: Ui.sp(52)
                                readonly property real across: folderBlock.card?.column.width ?? 0
                                TextMetrics { id: folderWords; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) } text: folderBlock.label }
                                columns: folderWords.advanceWidth + downloadDirField.whole + chooseFolder.implicitWidth + Ui.sp(34) > across ? 1 : 2
                                columnSpacing: Ui.sp(14)
                                rowSpacing: Ui.sp(6)
                                LabeledRow {
                                    label: folderBlock.label
                                    sublabel: downloadDirField.rejected ? qsTr("Could not use that folder. Pick one that exists and can be written to.") : ""
                                    highlight: folderBlock.searchHit ? settingsPage.query : ""
                                }
                                RowLayout {
                                    Layout.alignment: Qt.AlignRight
                                    spacing: 8
                                    AppTextField {
                                        id: downloadDirField
                                        property bool rejected: false
                                        readonly property string saved: Ui.nativePath(App.settings.downloadDir)
                                        readonly property real whole: Math.ceil(contentWidth) + leftPadding + rightPadding + 2
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: Ui.sp(110)
                                        Layout.preferredWidth: whole
                                        Layout.maximumWidth: whole
                                        text: saved
                                        onTextEdited: rejected = false
                                        onEditingFinished: {
                                            rejected = text.trim() !== "" && !App.settings.commitDownloadDir(text)
                                            if (!rejected) text = Qt.binding(() => saved)
                                        }
                                    }
                                    AppButton {
                                        id: chooseFolder
                                        Layout.alignment: Qt.AlignRight
                                        text: qsTr("Choose…")
                                        secondary: true
                                        onClicked: downloadDirDialog.made().open()
                                    }
                                }
                            }
                        }

                        SettingRow {
                            label: qsTr("Downloads at once")
                            AppSpinBox {
                                from: 1; to: 8
                                value: App.downloads.maxDownloads
                                onValueModified: App.downloads.maxDownloads = value
                            }
                        }

                        SettingRow {
                            label: qsTr("Speed limit")
                            also: qsTr("bandwidth")
                            sublabel: speedField.rejected ? qsTr("Use a number with K, M or G, like 5M.")
                                                          : qsTr("For new downloads")
                            more: speedField.rejected ? "" : qsTr("Applies to downloads that start next")
                            AppTextField {
                                id: speedField
                                property bool rejected: false
                                Layout.preferredWidth: Ui.sp(104)
                                placeholderText: qsTr("e.g. 5M")
                                text: App.settings.maxSpeed
                                onTextEdited: rejected = false
                                onEditingFinished: {
                                    rejected = !App.settings.commitMaxSpeed(text)
                                    if (!rejected) text = Qt.binding(() => App.settings.maxSpeed)
                                }
                            }
                        }

                        SettingRow {
                            label: qsTr("Include danmaku")
                            sublabel: qsTr("As a subtitle track in new downloads")
                            more: qsTr("Saved as a subtitle track in downloads that start next")
                            AppSwitch { checked: App.settings.downloadDanmaku; onToggled: App.settings.downloadDanmaku = checked }
                        }

                        SettingRow {
                            label: qsTr("Delete once watched")
                            sublabel: qsTr("Goes to the Recycle Bin when you leave it")
                            more: qsTr("A watched episode goes to the Recycle Bin when you leave it")
                            AppSwitch { checked: App.settings.deleteWatched; onToggled: App.settings.deleteWatched = checked }
                        }
                    }
                }
            }

            Part {
                category: "data"
                Group {
                    SettingsCard {
                        icon: "save"
                        title: qsTr("Your data")
                        category: "data"
                        topic: "kept"
                        across: true
                        plain: true
                        side: 1

                        SettingBlock {
                            id: total
                            label: qsTr("Stored on this PC")
                            lined: false
                            readonly property real all: App.stored.bytes.all ?? 0
                            readonly property var parts: [{ name: qsTr("Sites"), parts: ["sites"] }, { name: qsTr("Pictures"), parts: ["pictures"] },
                                                          { name: qsTr("Shaders"), parts: ["shaders"] }, { name: qsTr("Library"), parts: ["library"] },
                                                          { name: qsTr("Show names"), parts: ["names"] }, { name: qsTr("Other"), parts: ["danmaku", "logs", "other"], rest: true }]
                                .map(part => Object.assign(part, { bytes: part.parts.reduce((sum, name) => sum + (App.stored.bytes[name] ?? 0), 0) }))
                                .filter(part => part.bytes > 0)
                                .sort((a, b) => a.rest ? 1 : b.rest ? -1 : b.bytes - a.bytes)

                            Item {
                                Layout.fillWidth: true
                                implicitHeight: store.implicitHeight + Ui.sp(Theme.look.settings.storage.pad)
                                Card { anchors.fill: parent; kind: "store" }
                                ColumnLayout {
                                    id: store
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Ui.sp(Theme.look.settings.storage.side) }
                                    spacing: Ui.sp(10)
                                    RowLayout {
                                        spacing: Ui.sp(8)
                                        Text {
                                            text: settingsPage.bytesText(["all"])
                                            color: Theme.textPrimary
                                            font.pixelSize: Ui.tp(26)
                                        }
                                        CardHint {
                                            Layout.alignment: Qt.AlignBaseline
                                            text: qsTr("on this PC, downloads not counted")
                                        }
                                    }
                                    Item {
                                        id: bar
                                        property real grown: total.parts.length > 0 ? 1 : 0
                                        Behavior on grown { NumberAnimation { duration: Theme.dur(240); easing.type: Easing.OutCubic } }
                                        Layout.fillWidth: true
                                        implicitHeight: Ui.sp(Theme.look.settings.storage.high)
                                        Row {
                                            spacing: Ui.sp(Theme.look.settings.storage.gap)
                                            Repeater {
                                                model: total.parts
                                                Swatch {
                                                    width: Math.max(Ui.sp(6), (bar.width - parent.spacing * (total.parts.length - 1)) * modelData.bytes / total.all) * bar.grown
                                                    height: bar.height
                                                }
                                            }
                                        }
                                    }
                                    // in even rows, or the last one would stand alone in the second
                                    Grid {
                                        readonly property real oneLine: Array.from(children).reduce((sum, part) => part.implicitWidth > 0 ? sum + part.implicitWidth + columnSpacing : sum, -columnSpacing)
                                        Layout.fillWidth: true
                                        Layout.minimumHeight: Ui.sp(22)
                                        columns: Math.max(1, oneLine > width ? Math.ceil(total.parts.length / 2) : total.parts.length)
                                        columnSpacing: Ui.sp(18)
                                        rowSpacing: Ui.sp(8)
                                        Repeater {
                                            model: total.parts
                                            Row {
                                                id: legend
                                                required property var modelData
                                                required property int index
                                                spacing: Ui.sp(7)
                                                Swatch {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    modelData: legend.modelData
                                                    index: legend.index
                                                    legend: true
                                                    width: Ui.sp(Theme.look.settings.storage.key); height: Ui.sp(11)
                                                }
                                                Text {
                                                    text: legend.modelData.name + " " + Ui.sizeText(legend.modelData.bytes)
                                                    color: Theme.textMuted
                                                    font.pixelSize: Ui.tp(Theme.captionSize)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SettingsCard {
                        id: doingCard
                        icon: "eye"
                        title: qsTr("What you do")
                        items: Text {
                            rightPadding: historyKept.keepMiddle - contentWidth / 2 + (doingCard.cut.inside ? 0 : doingCard.margin)
                            text: qsTr("Keep")
                            color: Theme.textMuted
                            font.pixelSize: Ui.tp(Theme.captionSize)
                        }
                        category: "data"
                        topic: "kept"
                        readonly property var counts: visible ? App.stored.counts : ({ shows: 0, files: 0, days: 0, searches: 0, choices: 0, servers: 0 })
                        function shows(count) { return count === 0 ? "" : count === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(count.toLocaleString(Qt.locale(), "f", 0)) }

                        StoredRow {
                            id: historyKept
                            kind: "history"; keep: "keepHistory"; opens: true
                            label: qsTr("History")
                            sublabel: qsTr("Shows, places and when")
                            some: doingCard.counts.shows + doingCard.counts.files > 0
                            amount: [doingCard.shows(doingCard.counts.shows),
                                     doingCard.counts.files === 0 ? "" : doingCard.counts.files === 1 ? qsTr("1 file") : qsTr("%1 files").arg(doingCard.counts.files)]
                                    .filter(part => part !== "").join(" · ")
                            onActed: button => ageMenu.made().ask(button, kind, label)
                            onDropped: entry => settingsPage.deleteStored(kind, label, 0, entry)
                        }
                        StoredRow {
                            kind: "statistics"; keep: "keepStatistics"; opens: true
                            label: qsTr("Statistics")
                            sublabel: qsTr("Time watched by day and show")
                            some: doingCard.counts.days > 0
                            amount: !some ? "" : doingCard.counts.days === 1 ? qsTr("1 day") : qsTr("%1 days").arg(doingCard.counts.days)
                            onActed: button => ageMenu.made().ask(button, kind, label)
                            onDropped: entry => settingsPage.deleteStored(kind, label, 0, entry)
                        }
                        StoredRow {
                            kind: "searches"; keep: "keepSearches"; opens: true
                            label: qsTr("Searches")
                            sublabel: qsTr("What you typed on Browse")
                            some: doingCard.counts.searches > 0
                            amount: some ? doingCard.counts.searches : ""
                            onActed: settingsPage.deleteStored(kind, label, 0)
                            onDropped: entry => settingsPage.deleteStored(kind, label, 0, entry)
                        }
                        StoredRow {
                            kind: "choices"; keep: "keepChoices"; opens: true
                            label: qsTr("Choices per show")
                            sublabel: qsTr("Tracks, servers, skips, delays")
                            some: doingCard.counts.choices + doingCard.counts.servers > 0
                            amount: doingCard.shows(doingCard.counts.choices)
                            onActed: button => ageMenu.made().ask(button, kind, label)
                            onDropped: entry => settingsPage.deleteStored(kind, label, 0, entry)
                        }
                    }

                    SettingsCard {
                        icon: "globe"
                        title: qsTr("Sites")
                        category: "data"
                        topic: "kept"
                        side: 1

                        StoredRow {
                            kind: "sites"; opens: true
                            label: qsTr("Site cookies and browser")
                            sublabel: qsTr("Keeps sites from asking again")
                            amount: settingsPage.bytesText(["sites"])
                            some: amount !== ""
                            onActed: App.stored.empty("sites")
                            onDropped: entry => App.stored.empty("sites", entry.id)
                        }
                    }

                    SettingsCard {
                        icon: "refresh-cw"
                        title: qsTr("Made again when needed")
                        category: "data"
                        topic: "kept"
                        side: 1

                        StoredRow {
                            label: qsTr("Pictures")
                            also: qsTr("cache")
                            sublabel: qsTr("Covers and previews")
                            amount: settingsPage.bytesText(["pictures"])
                            some: amount !== ""
                            onActed: App.stored.empty("pictures")
                        }
                        StoredRow {
                            label: qsTr("Shaders, danmaku, show names")
                            also: qsTr("cache")
                            sublabel: qsTr("The next start takes longer")
                            amount: settingsPage.bytesText(["shaders", "danmaku", "names"])
                            some: amount !== ""
                            onActed: App.stored.empty("made")
                        }
                        StoredRow {
                            label: qsTr("Logs and crash reports")
                            sublabel: qsTr("The last five starts")
                            amount: settingsPage.bytesText(["logs"])
                            some: amount !== ""
                            onActed: App.stored.empty("logs")
                        }
                    }

                    SettingsCard {
                        icon: "folder-open"
                        title: qsTr("Files")
                        category: "data"
                        topic: "downloads"
                        side: 1

                        SettingRow {
                            label: qsTr("A copy of everything")
                            also: qsTr("backup export import restore")
                            sublabel: qsTr("One file, no sign-ins")
                            more: qsTr("Your library, settings and choices in one file. Your sign-ins stay out of it.")
                            RowButtons {
                                AppButton { Layout.fillWidth: true; text: qsTr("Save"); Accessible.name: qsTr("Save a copy"); iconName: "save"; secondary: true; onClicked: saveCopyDialog.made().ask() }
                                AppButton { Layout.fillWidth: true; text: qsTr("Open"); Accessible.name: qsTr("Read a copy back"); iconName: "folder-open"; secondary: true; onClicked: readCopyDialog.made().open() }
                            }
                        }
                        SettingRow {
                            label: qsTr("Mangayomi backup")
                            also: "tabiyomi " + qsTr("backup export import restore")
                            sublabel: qsTr("Shows, episodes and History")
                            more: qsTr("Shows, watched episodes and History")
                            RowButtons {
                                AppButton { Layout.fillWidth: true; text: qsTr("Save"); Accessible.name: qsTr("Save a backup"); iconName: "save"; secondary: true; onClicked: saveBackupDialog.made().ask() }
                                AppButton { Layout.fillWidth: true; text: qsTr("Open"); Accessible.name: qsTr("Open a backup"); iconName: "folder-open"; secondary: true; onClicked: readBackupDialog.made().open() }
                            }
                        }
                        SettingRow {
                            label: qsTr("Open")
                            also: qsTr("Configuration")
                            options: [qsTr("Data folder"), qsTr("mpv folder"), "mpv.conf", "settings.ini"]
                            RowButtons {
                                stacked: 2
                                AppButton { Layout.fillWidth: true; visible: settingsPage.query !== ""; text: qsTr("Data folder"); secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir)) }
                                AppButton { Layout.fillWidth: true; text: qsTr("mpv folder"); secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir + "/mpv")) }
                                AppButton { Layout.fillWidth: true; text: "mpv.conf"; secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir + "/mpv/mpv.conf")) }
                                AppButton { Layout.fillWidth: true; text: "settings.ini"; secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.path)) }
                            }
                        }
                    }
                }
            }

            Part {
                category: "network"
                Group {
                    SettingsCard {
                        icon: "globe"
                        title: qsTr("Network")
                        category: "network"

                        SettingRow {
                            label: qsTr("Proxy")
                            also: "VPN"
                            sublabel: proxyField.problem !== "" ? proxyField.problem
                                    : App.settings.proxy === "" ? qsTr("Sites, downloads, player")
                                    : App.settings.proxyEnabled ? qsTr("On") : qsTr("Off (address kept)")
                            more: qsTr("Applies to providers, the downloader and mpv")
                            AppTextField {
                                id: proxyField
                                readonly property string problem: settingsPage.addressProblem(text, placeholderText)
                                text: App.settings.proxy
                                placeholderText: "http://127.0.0.1:7890"
                                showClearButton: true
                                Layout.preferredWidth: settingsPage.controlWidth
                                onEditingFinished: if (problem === "") App.settings.proxy = text
                                onCleared: App.settings.proxy = ""
                            }
                            AppSwitch {
                                enabled: App.settings.proxy !== ""
                                checked: App.settings.proxyEnabled && App.settings.proxy !== ""
                                onToggled: App.settings.proxyEnabled = checked
                            }
                        }

                        SettingRow {
                            label: qsTr("Accept untrusted certificates")
                            sublabel: qsTr("For stream hosts only, never sign-ins")
                            more: qsTr("Connects to stream hosts whose certificates Windows does not trust; sign-ins are always checked")
                            AppSwitch { checked: App.settings.lenientTls; onToggled: App.settings.lenientTls = checked }
                        }
                    }

                    SettingsCard {
                        icon: "map-pin"
                        title: qsTr("Chinese sites")
                        category: "network"

                        SettingRow {
                            label: qsTr("Relay in mainland China")
                            also: "proxy VPN Bilibili Tencent iQIYI Youku"
                            sublabel: relayField.problem || App.providers.relayStanding
                                      || qsTr("Your own server there")
                            more: qsTr("Opens what these sites show only in China, through a server of your own there")
                            AppTextField {
                                id: relayField
                                readonly property string problem: settingsPage.addressProblem(text, placeholderText)
                                function keep(address) {
                                    if (address.trim() === App.settings.chinaRelay) return
                                    App.settings.chinaRelay = address
                                    App.providers.testRelay()
                                }
                                text: App.settings.chinaRelay
                                secret: true
                                placeholderText: "http://relay:secret@host:9000"
                                showClearButton: true
                                Layout.preferredWidth: settingsPage.controlWidth
                                onEditingFinished: if (problem === "") keep(text)
                                onCleared: keep("")
                            }
                        }
                    }

                    SettingsCard {
                        icon: "settings"
                        title: qsTr("Tools")
                        category: "network"
                        side: 1

                        SettingRow {
                            Layout.minimumHeight: Ui.sp(52)
                            label: qsTr("Use yt-dlp")
                            sublabel: App.ytdlpBusy ? qsTr("Working…") : App.ytdlpStatus
                            AppButton {
                                text: qsTr("Update")
                                secondary: true
                                enabled: !App.ytdlpBusy
                                onClicked: App.updateYtdlp()
                            }
                            AppSwitch { checked: App.settings.mpvYtdlEnabled; onToggled: App.settings.mpvYtdlEnabled = checked }
                        }

                        // YouTube challenges need a JavaScript runtime; yt-dlp finds only Deno itself
                        SettingRow {
                            enabled: App.settings.mpvYtdlEnabled
                            reason: qsTr("Needs “Use yt-dlp”")
                            label: qsTr("JavaScript runtime")
                            sublabel: !enabled ? "" : App.jsRuntimeBusy ? qsTr("Looking…")
                                    : App.jsRuntime !== "" ? App.jsRuntime.split(" · ")[0] : qsTr("None found, YouTube needs one")
                            more: App.jsRuntime !== "" ? App.jsRuntime : qsTr("None found. yt-dlp needs Deno 2.3+ or Node 22+ for YouTube")
                            AppButton {
                                text: qsTr("Find")
                                secondary: true
                                enabled: !App.jsRuntimeBusy
                                onClicked: App.findJsRuntime()
                            }
                            AppButton {
                                text: qsTr("Choose…")
                                secondary: true
                                enabled: !App.jsRuntimeBusy
                                onClicked: runtimeDialog.made().open()
                            }
                        }
                    }

                    SettingsCard {
                        icon: "scroll-text"
                        title: qsTr("Logs")
                        category: "network"
                        side: 1

                        SettingRow {
                            label: qsTr("App log")
                            also: qsTr("debug")
                            sublabel: App.logList.errorsUnseen ? qsTr("New errors since you last looked")
                                                               : qsTr("For troubleshooting")
                            more: qsTr("What the app did, for troubleshooting")
                            AppButton {
                                id: logsButton
                                text: qsTr("View logs")
                                secondary: true
                                onClicked: Ui.showPage(MainWindow.Logs)
                                Tip { visible: logsButton.hovered; text: Ui.tipWithKey(qsTr("Go to Logs"), "pageLogs") }
                            }
                        }
                    }

                    SettingsCard {
                        icon: "list"
                        title: qsTr("Versions")
                        category: "network"
                        across: true

                        SettingRow {
                            label: qsTr("Tools inside")
                            also: "yt-dlp ffmpeg N_m3u8DL-RE mpv Qt"
                            sublabel: App.toolVersions.split("\n").map(tool => /^(\S+)\s+v?(\d+(?:\.\d+)*|.*)/.exec(tool)).filter(tool => tool !== null)
                                                      .map(tool => tool[1] + " " + tool[2]).join(" · ")
                            AppButton {
                                text: qsTr("Copy")
                                iconName: "copy"
                                secondary: true
                                onClicked: App.copyToClipboard(App.diagnostics())
                            }
                        }
                    }
                }
            }
        }
    }

    CrossFade { id: turning; of: settingsScroll }
}
