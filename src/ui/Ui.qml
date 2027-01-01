pragma Singleton
import QtQml
import QtQuick
import QtQuick.Templates as T
import App

QtObject {

    property bool maximised: false
    property bool fullscreen: false
    property bool pipMode: false

    property real appWidth:  root ? root.width  : 0
    property real appHeight: root ? root.height : 0

    property int page: MainWindow.Browse
    property var newEpisodeLinks: []
    readonly property int newEpisodeShows: newEpisodeLinks.length
    property bool recordingKey: false
    property real toastLift: 0
    property real toastAside: 0
    // every menu or card that opens bumps this, which sends tooltips away
    property int popups: 0
    // where what plays stands in the title bar, measured across the page; both 0 where it does not
    property real playsFrom: 0
    property real playsUntil: 0
    // the Boss key's cover is up, and nothing may draw over it
    property bool covered: false

    property var root: null
    property var mpv: null
    property var bellActions: ({})
    function keepBellAction(id, text, run) { bellActions = Object.assign({}, bellActions, { [id]: { text: text, run: run } }) }

    property real scrolled: 0
    property real scrollRoom: 0
    property string lastSearch: ""
    property string barTitle: ""
    signal barTitleOpened(Item at)
    property real miniRoom: 0
    readonly property var libraryTypeNames: [qsTr("Watching"), qsTr("Planned"), qsTr("Paused"),
                                             qsTr("Dropped"), qsTr("Completed")]
    readonly property var libraryTypeIcons: ["play-circle", "clock", "pause", "ban", "check"]
    // Library::cycleDisplayLibraryType repeats this order
    readonly property var libraryTypeOrder: [0, 1, 2, 4, 3]
    // indexed by show type, 0 being no filter
    readonly property var showTypeNames: [qsTr("All types"), qsTr("Anime"), qsTr("Movies"), qsTr("TV series"),
                                          qsTr("Variety shows"), qsTr("Documentaries"), qsTr("Videos")]
    property var browseFilters: ({})
    property var browseFilterSets: ({})
    function setBrowseFilters(filters) {
        browseFilters = filters
        browseFilterSets = Object.assign({}, browseFilterSets,
                                           { [App.providers.currentName + "/" + App.providers.currentTypeIndex]: filters })
    }
    property Connections filterSwitch: Connections {
        target: App.providers
        function onCurrentTypeIndexChanged() {
            Ui.browseFilters = Ui.browseFilterSets[App.providers.currentName + "/" + App.providers.currentTypeIndex] ?? ({})
        }
    }
    // {provider, genre, toggles} or {provider, uploader, uploaderName}, toggles ends a genre already set
    property var pendingGenre: null
    function keyFor(action) {
        const keys = App.shortcuts.bindings[action] ?? []
        return keys.length > 0 ? keys[0] : ""
    }
    function withKey(label, key) { return key === "" ? label : label + " · " + (key.length === 1 ? qsTr("Key %1").arg(key) : key) }
    function tipWithKey(label, action) { return withKey(label, keyFor(action)) }
    function labelled(label, value) { return qsTr("%1: %2").arg(label).arg(value) }
    function genreOption(groups, genre) {
        const key = text => String(text).toLowerCase().replace(/[\s\-_'.·]+/g, "")
        const wanted = key(genre)
        const genres = (groups || []).find(group => group.key === "genre")
        return (genres ? genres.options : []).find(option => key(option.label) === wanted || key(option.value) === wanted) || null
    }
    // most posters are 1.33 to 1.5 times as high as wide
    readonly property real coverAspect: 1.39
    // height over width
    readonly property var coverShapes: ({})
    readonly property real coverFoot: sp(10) + 2 * Math.ceil(tp(Theme.bodySize) * 1.36)
    readonly property real coverNote: Math.ceil(tp(Theme.captionSize) * 1.36)
    readonly property FontMetrics nameMetrics: FontMetrics { font { family: fontFamily; pixelSize: tp(Theme.bodySize) } }
    readonly property FontMetrics noteMetrics: FontMetrics { font { family: fontFamily; pixelSize: tp(Theme.captionSize) } }
    // a word too wide for a line would run over the next poster, CJK breaks anywhere
    function nameFor(name, width) {
        void nameMetrics.font
        return name.replace(/[\u0021-\u002c\u002e-\u2e7f]{5,}/g, word => nameMetrics.advanceWidth(word) > width ? nameMetrics.elidedText(word, Qt.ElideRight, width) : word)
    }
    readonly property Text probe: Text { textFormat: Text.PlainText; wrapMode: Text.WordWrap }
    // the narrowest width that takes no more lines, so that no word or character is left alone on the last
    // called from a handler, as a binding would depend on what this writes
    function balanced(label, room) {
        probe.font = label.font
        probe.text = label.text
        probe.width = room
        const lines = probe.lineCount
        // a word wider than a line is split wherever the line ends
        if (lines < 2 || lines > label.maximumLineCount || probe.contentWidth > room) return room
        let short = 0, long = room
        while (long - short > 1) {
            const width = (short + long) / 2
            probe.width = width
            if (probe.lineCount > lines || probe.contentWidth > width) short = width
            else long = width
        }
        // chinese breaks between any two characters, so a space or a pause close by is the better place
        const least = Math.ceil(long), pauses = /[\s\uff1a\uff0c\u3002\uff01\uff1f\u3001]+/g
        for (let pause = pauses.exec(label.text); pause; pause = pauses.exec(label.text)) {
            probe.text = label.text.slice(0, pauses.lastIndex).trim()
            const width = Math.ceil(probe.implicitWidth)
            probe.text = label.text
            probe.width = width
            if (width >= least && width <= Math.min(room, least * 1.25) && probe.lineCount <= lines) return width
        }
        return least
    }
    // as narrow as keeps a Flow at the same number of lines, so that no item is left alone on the last
    function evenWidth(items, spacing, room) {
        const widths = Array.from(items).filter(item => item.visible && item.width > 0).map(item => Math.ceil(item.width))
        const lines = width => widths.reduce((at, item) => at.used + spacing + item > width
                                                 ? { count: at.count + 1, used: item }
                                                 : { count: at.count, used: at.used + spacing + item }, { count: 1, used: -spacing }).count
        const most = lines(room)
        if (most < 2) return room
        let short = Math.max(...widths), long = room
        while (long - short > 1) {
            const width = (short + long) / 2
            if (lines(width) > most) short = width
            else long = width
        }
        return Math.ceil(long)
    }
    // poster plus gap at 100 % UI size
    readonly property real posterCell: 143

    readonly property int minWidth: 960
    readonly property int minHeight: 600

    readonly property int defaultWidth:  App.settings.windowWidth
    readonly property int defaultHeight: App.settings.windowHeight

    readonly property var sizePresets: [
        { w: 1280, h: 720 },  { w: 1280, h: 800 },  { w: 1366, h: 768 },  { w: 1440, h: 900 },
        { w: 1600, h: 900 },  { w: 1680, h: 1050 }, { w: 1920, h: 1080 }
    ]

    property real uiScale: 1.0
    property real textScale: 1.0

    readonly property string fontFamily: App.settings.appFont || Application.font.family

    function sp(n) { return Math.round(n * uiScale) }
    // for text, which has a size slider of its own
    function tp(n) { return Math.round(n * uiScale * textScale) }

    readonly property int controlHeight: sp(38)
    readonly property int pageMargin: sp(28)
    readonly property int barHeight: sp(42)

    function gotoPage(page)     { if (root) root.gotoPage(page) }
    function goBack()           { if (root) root.goHistory(-1) }
    function showPage(page)     { if (root) root.showPage(page) }
    function searchWeb(query) { Qt.openUrlExternally("https://www.google.com/search?q=" + encodeURIComponent(query)) }
    property string pendingSearch: ""
    property bool pendingTyped: false
    function searchProviders(query, typed = false) {
        query = query.trim()
        lastSearch = query
        pendingTyped = typed
        pendingSearch = query
        showPage(MainWindow.Browse)
    }
    property bool switching: false
    function searchOn(index, query) {
        switching = true
        App.providers.currentIndex = index
        Qt.callLater(() => { switching = false; searchProviders(query) })
    }
    // Browse shows a search or an uploader's videos, which Back leaves before the page
    property bool browseInside: false
    function offerUndo(message, undo, commit, lasts, cover) { if (root) root.offerUndo(message, undo, commit, lasts, cover) }
    function offerStored(message, dropped) {
        if (dropped > 0) offerUndo(message, () => App.stored.undo(dropped), () => App.stored.settle(dropped), 10000)
    }
    // a key merges repeats into one toast
    function showInfo(message, key) { if (root) root.showInfo(message, key) }
    function offerAction(message, text, action, key) { if (root) root.offerAction(message, text, action, key) }
    function isMenuKey(event) {
        return event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier) !== 0)
    }
    // index -1 is the show open in Details, else a Browse result
    function addToLibrary(index, type) { tellAdded(App.addToLibrary(index, type), type) }
    function tellAdded(done, type) {
        if (!done.link) return
        const rows = done.rows
        const list = libraryTypeNames[type]
        offerUndo(rows.length > 0 ? qsTr("Moved “%1” to %2.").arg(done.title).arg(list)
                                  : qsTr("Added “%1” to %2.").arg(done.title).arg(list),
                  () => rows.length > 0 ? App.library.restoreRows("shows", rows) : App.library.remove([done.link]))
    }
    function removeFromLibrary(links, cards) {
        vanish(cards, () => {
            const rows = App.library.remove(links)
            if (rows.length === 0) return
            offerUndo(rows.length === 1 ? qsTr("Removed “%1” from the library.").arg(rows[0].title)
                                        : qsTr("Removed %1 shows from the library.").arg(rows.length),
                      () => { App.library.restoreRows("shows", rows); unvanish(links) }, null, 0, rows.length === 1 ? rows[0].cover : "")
        })
    }
    function removeFromHistory(links, cards) {
        vanish(cards, () => {
            const rows = App.library.removeFromHistory(links)
            if (rows.length === 0) return
            offerUndo(rows.length === 1 ? qsTr("Removed “%1” from History.").arg(rows[0].title)
                                        : qsTr("Removed %1 shows from History.").arg(rows.length),
                      () => { App.library.restoreRows("history", rows); unvanish(links) }, null, 0, rows.length === 1 ? rows[0].cover : "")
        })
    }
    function trackerIcon(name) { return "qrc:/App/resources/images/links/" + (name === "MyAnimeList" ? "mal" : name.toLowerCase()) + ".png" }
    function siteGone(r) { return r.provider !== "" && !App.providers.has(r.provider) }
    function hasDetails(provider) { return provider !== "" && App.providers.has(provider) }
    function playLabel(r) {
        if (siteGone(r)) return ""
        switch (r.watchState) {
        case "notStarted": return qsTr("Play")
        case "resume": return qsTr("Resume")
        case "next": return qsTr("Next episode")
        case "finished": return qsTr("Rewatch")
        }
        return ""
    }
    function playHistory(r) { if (playLabel(r) !== "") App.resumeFromHistory(r.link, r.watchState === "finished") }
    function resumeLabel(r) {
        const tag = episodeTag(r)
        return tag === "" ? playLabel(r) : (r.watchState === "next" ? qsTr("Play %1") : qsTr("Resume %1")).arg(tag)
    }
    function tagOf(r) {
        if (r.titled || !(r.episode >= 0)) return ""
        return ((r.season ?? 0) > 1 ? "S" + String(r.season).padStart(2, "0") : "") + (r.episode < 10 ? "E0" : "E") + r.episode
    }
    // nobody knows where a season ends before the next one is asked for
    function episodeTag(r) {
        if (r.watchState !== "next") return tagOf(r)
        return r.titled || !(r.episode >= 0) || (r.season ?? 0) > 1 ? "" : tagOf({ episode: Math.floor(r.episode) + 1 })
    }
    function episodeParts(r) {
        if (r.kind === "video" && !(r.total > 1)) return [qsTr("Video")]
        if (r.titled && r.episodeTitle === r.title) return [qsTr("Film")]
        return [r.titled ? r.episodeTitle.trim()
                : r.episode < 0 ? qsTr("Not started")
                : (r.season ?? 0) > 1 ? qsTr("Season %1, episode %2").arg(r.season).arg(r.episode) : episodeOf(r.episode, r.total),
                r.titled ? (r.aired > 0 ? dateText(new Date(r.aired * 1000), "dayYear") : "") : r.episodeTitle.trim()]
            .filter(part => part.length > 0)
    }
    function episodeLine(r) { return episodeParts(r).join(" · ") }
    function stateLine(r) {
        if (siteGone(r)) return qsTr("%1 is not available").arg(r.provider)
        switch (r.watchState) {
        case "finished": return qsTr("All watched")
        case "caughtUp": return qsTr("All caught up")
        case "next": return qsTr("Watched")
        case "resume": return r.duration > 0 ? qsTr("%1 left").arg(spanText(Math.max(60, (1 - r.episodeProgress) * r.duration)))
                                             : qsTr("%1% watched").arg(percentPlayed(r.episodeProgress))
        }
        return ""
    }
    readonly property var historyLimits: [100, 500, 1000, 0]
    function historyLimitText(limit) {
        return limit === 0 ? qsTr("Every show") : qsTr("%1 shows").arg(Number(limit).toLocaleString(Qt.locale(), "f", 0))
    }
    function setHistoryLimit(limit) {
        const before = App.library.historyLimit, shown = App.library.historyModel.count
        const rows = App.library.setHistoryLimit(limit)
        const gone = shown - App.library.historyModel.count
        if (gone <= 0) return
        offerUndo(gone === 1 ? qsTr("Removed the oldest show from History.")
                             : qsTr("Removed the %1 oldest shows from History.").arg(gone), () => {
            App.library.setHistoryLimit(before)
            App.library.restoreRows("history", rows)
        })
    }
    function escapeHtml(text) {
        return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }
    function marked(text, query) {
        if (query === "") return escapeHtml(text)
        const lower = text.toLowerCase()
        let out = "", from = 0
        for (let at = lower.indexOf(query); at >= 0; at = lower.indexOf(query, from)) {
            out += escapeHtml(text.slice(from, at)) + "<font color=\"" + Theme.textAccent + "\">"
                 + escapeHtml(text.slice(at, at + query.length)) + "</font>"
            from = at + query.length
        }
        return out + escapeHtml(text.slice(from))
    }
    readonly property real now: Theme.now.getTime()
    // one shared sweep for all that waits, running only while something does
    property int shimmerUsers: 0
    property real shimmer: 0
    property Timer shimmerClock: Timer {
        interval: 33
        repeat: true
        running: Ui.shimmerUsers > 0 && !Theme.reduceMotion
        onTriggered: Ui.shimmer = (Ui.shimmer + interval / 2400) % 1
    }
    // within a sentence "just now" has words of its own
    function isNow(seconds) { return now / 1000 - seconds < 60 }
    function ago(seconds) {
        const elapsed = Math.max(0, now / 1000 - seconds)
        if (isNow(seconds)) return qsTr("Just now")
        if (elapsed < 3600) return qsTr("%1 min ago").arg(Math.floor(elapsed / 60))
        if (elapsed < 86400) return qsTr("%1 h ago").arg(Math.floor(elapsed / 3600))
        return airDay(seconds)
    }
    function airDay(seconds) {
        const day = new Date(seconds * 1000)
        return dateText(day, day.getFullYear() === new Date(now).getFullYear() ? "day" : "dayYear")
    }
    function dateText(date, form) {
        const pattern = form === "dayName" ? "dddd"
                      : form === "day" ? qsTr("d MMM")
                      : form === "dayYear" ? qsTr("d MMM yyyy")
                      : form === "dayShort" ? "ddd"
                      : form === "dayLong" ? qsTr("d MMMM")
                      : form === "dayLongYear" ? qsTr("d MMMM yyyy")
                      : form === "weekday" ? qsTr("dddd d MMM")
                      : form === "weekdayTime" ? qsTr("ddd d MMM, HH:mm")
                      : form === "month" ? qsTr("MMMM yyyy")
                      : qsTr("MMM yyyy")
        return Qt.locale().toString(date, pattern.replace("HH:mm", Settings.clockForm))
    }
    function clockText(at) { return Qt.locale().toString(new Date(at), Settings.clockForm) }
    function daysTo(at) { return Math.round((new Date(at).setHours(0, 0, 0, 0) - new Date(now).setHours(0, 0, 0, 0)) / 86400000) }
    // a kilobyte is 1024 bytes, as in Explorer
    function sizeText(bytes) {
        const digits = bytes >= 1024 ** 3 ? 2 : bytes < 1024 ** 2 || bytes >= 10 * 1024 ** 2 ? 0 : 1
        return Qt.locale().formattedDataSize(bytes, digits, Locale.DataSizeTraditionalFormat)
    }
    function spanText(seconds) {
        const minutes = Math.round(Math.max(0, seconds) / 60)
        const hours = Math.floor(minutes / 60)
        if (hours === 0) return qsTr("%1 min").arg(minutes)
        return minutes % 60 === 0 ? qsTr("%1 h").arg(hours.toLocaleString(Qt.locale(), "f", 0))
                                  : qsTr("%1 h %2 min").arg(hours.toLocaleString(Qt.locale(), "f", 0)).arg(minutes % 60)
    }
    function episodeOf(number, count) {
        const n = Math.round(number * 10) / 10
        return count > 0 && count >= n ? qsTr("Episode %1 of %2").arg(n).arg(count) : qsTr("Episode %1").arg(n)
    }
    function placeOf(r) { return r.number > -1 ? episodeOf(r.number, r.count) : r.name ?? "" }
    // an episode just started is not at 0%
    function percentPlayed(progress) { return Math.max(1, Math.round(progress * 100)) }
    readonly property var qualityHeights: [0, 2160, 1440, 1080, 720, 480]
    function qualityName(height) { return height > 0 ? height + "p" : qsTr("Best quality") }
    function danmakuStepNames(kind) {
        switch (kind) {
        case "speed":  return [qsTr("Slowest"), qsTr("Slow"), qsTr("Normal"), qsTr("Fast"), qsTr("Fastest")]
        case "area":   return ["1/4", "1/2", "3/4", qsTr("Full")]
        }
        return App.settings.danmakuSteps(kind).map(least => least === 0 ? qsTr("Any") : qsTr("%L1 or more").arg(least))
    }
    function pickQuality(player, index, locked) {
        if (locked === "") { player.setVideoIndex(index); return }
        const site = App.playlist.nowPlaying().provider
        const account = site ? App.providers.accounts.find(entry => entry.label.startsWith(site)) : null
        root.showWarning(qsTr("%1 is for members only.").arg(locked), site, account && account.signedIn ? "" : "openAccounts")
    }
    // indexed by player.danmakuSite, the last two count no likes
    readonly property var danmakuSites: ["", "Bilibili", qsTr("Tencent Video"), "iQIYI", qsTr("Mango TV"), qsTr("Youku"), "AcFun", qsTr("Douyin"), qsTr("Sohu Video"), qsTr("LeTV"), qsTr("Bahamut")]
    function danmakuInk(site) {
        const at = danmakuSites.indexOf(site)
        return Theme.siteInks[at > 0 ? at : 0]
    }
    function timeText(seconds) {
        const s = Math.max(0, Math.floor(seconds)) || 0
        const pad = n => n < 10 ? "0" + n : "" + n
        const h = Math.floor(s / 3600)
        return (h > 0 ? pad(h) + ":" : "") + pad(Math.floor(s % 3600 / 60)) + ":" + pad(s % 60)
    }
    // each part encoded, as a # in a show's name ends the path; // starts a network (UNC) share
    function fileUrl(path) {
        const parts = String(path).replace(/\\/g, "/")
        const encoded = parts.split("/").map(encodeURIComponent).join("/")
        return (parts.startsWith("//") ? "file:" : "file:///") + encoded
    }
    function nativePath(path) { return String(path).replace(/\//g, "\\") }
    function localPath(url) {
        const text = String(url)
        return decodeURIComponent(text.startsWith("file:///") ? text.slice(8) : text.replace(/^file:/, ""))
    }
    readonly property bool film: Theme.look.filmAround && page === MainWindow.Player && !finished
    property bool finished: false
    // a surface over video marks itself Place.over, so shared controls take the overlay look
    function inOverlay(item) { return sideOf(item) === 1 }
    readonly property real hang: sp(Theme.look.menu.drop)
    signal visit()
    // 0 to 1 each
    readonly property real busy: App.show.isLoading || App.playlist.isLoading || App.results.isLoading ? 1 : App.downloads.active > 0 ? 0.55 : 0
    property real swell: busy
    Behavior on swell { NumberAnimation { duration: 2600; easing.type: Easing.InOutSine } } // uilint: ok a mood, read by paintings that run anyway
    property real trouble: 0
    property real joy: 0
    function worry() { troubled.restart() }
    function rejoice() { joyful.restart() }
    property SequentialAnimation troubled: SequentialAnimation {
        NumberAnimation { target: Ui; property: "trouble"; to: 1; duration: 900 } // uilint: ok a mood
        PauseAnimation { duration: 9000 }
        NumberAnimation { target: Ui; property: "trouble"; to: 0; duration: 5000 } // uilint: ok a mood
    }
    property SequentialAnimation joyful: SequentialAnimation {
        NumberAnimation { target: Ui; property: "joy"; to: 1; duration: 2500 } // uilint: ok a mood
        PauseAnimation { duration: 180000 }
        NumberAnimation { target: Ui; property: "joy"; to: 0; duration: 9000 } // uilint: ok a mood
    }
    function vanish(cards, act) { if (root && cards && cards.length > 0) root.vanish(cards, act); else act() }
    function unvanish(links) {
        mended = mended.concat(links)
        if (root) root.unvanish()
    }
    property var mended: []
    property var returning: []
    function cardsOf(view, links) { return Array.from(view.contentItem.children).filter(card => links.includes(card.link)) }
    function pickTonight() { if (root) root.pickTonight() }
    function openSecrets() { if (root) root.openSettings("appearance", qsTr("Book of secrets")) }
    // taken runs once item may change
    function savePicture(item, name, taken, size) {
        item.grabToImage(shot => {
            if (taken) taken()
            const file = App.savePicture(shot, name)
            if (file !== "") offerAction(qsTr("Picture saved"), qsTr("Show in folder"), () => App.downloads.showInFolder(file), "picture")
        }, size ?? Qt.size(item.width * 2, item.height * 2))
    }
    function copyPicture(item, size) { item.grabToImage(shot => App.copyPicture(shot), size) }
    function shadesOf(item) { return [Theme.pal, Theme.over, Theme.slip][sideOf(item)] }
    function sideOf(item) { return item?.Place.side ?? 0 }
    readonly property SlipFrame plainSlip: SlipFrame {}
    // made only while a control shows one, as most never do
    readonly property Component ring: FocusRing { shown: true }
    readonly property Component tip: AppToolTip {
        property var by: parent
        text: by?.said ?? by?.tip ?? by?.text ?? ""
        visible: true
    }
    readonly property Component turning: RotationAnimator { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: true } // uilint: ok a sign that turns while it works
    function lend(part, item, on, had, values) {
        if (on) return had ?? part.createObject(item, values ?? {})
        had?.destroy()
        return null
    }
    // pressed turns null with its button, so the shared animation never keeps a dead pointer
    property Item pressed: null
    property NumberAnimation pressing: NumberAnimation { target: Ui.pressed; property: "pressScale"; duration: Theme.dur(110); easing.type: Easing.OutCubic }
    function press(button, down) {
        if (pressed !== button) pressing.complete()
        pressing.stop()
        pressed = button
        pressing.to = down ? 0.96 : 1
        pressing.start()
    }
    function labelOf(item) {
        let owner = item.parent
        for (let depth = 0; owner && depth < 4; ++depth, owner = owner.parent)
            if (typeof owner.label === "string" && owner.label !== "") return owner.label
        return ""
    }
    function flipOf(items) {
        const own = Array.from(items).filter(item => item instanceof T.Control || item instanceof TextInput)
        return own.length === 1 && (own[0] instanceof AppSwitch || own[0] instanceof AppCheckBox) ? own[0] : null
    }
    function clickOnEnter(event, button) {
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return
        event.accepted = true
        if (!event.isAutoRepeat) button.click()
    }
    function togglePip()        { if (root) root.togglePip() }
    function toggleFullscreen() { if (root) root.toggleFullscreen() }
}
