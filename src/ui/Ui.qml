pragma Singleton
import QtQml
import QtQuick
import App

QtObject {

    property bool maximised: false
    property bool fullscreen: false
    property bool pipMode: false

    property real appWidth:  root ? root.width  : 0
    property real appHeight: root ? root.height : 0

    property int page: MainWindow.Explore
    property int newEpisodeShows: 0
    property bool recordingKey: false
    property bool miniHold: false
    // the player's control bar while it shows, which toasts sit above
    property real toastLift: 0
    // the cover (Boss key) shows: nothing may draw over it
    property bool covered: false
    onPageChanged: if (page === MainWindow.Library) newEpisodeShows = 0

    property var root: null
    property var mpv: null
    // the buttons of toasts the bell took in, for this session, since what they run lives only that long
    property var bellActions: ({})
    function keepBellAction(id, text, run) { bellActions = Object.assign({}, bellActions, { [id]: { text: text, run: run } }) }

    property real libraryLastContentY: 0
    property real explorerLastContentY: 0
    property string lastSearch: ""
    readonly property var libraryTypeNames: [qsTr("Watching"), qsTr("Planned"), qsTr("Paused"),
                                             qsTr("Dropped"), qsTr("Completed")]
    // indexed by show type, 0 being no filter
    readonly property var showTypeNames: [qsTr("All types"), qsTr("Anime"), qsTr("Movies"), qsTr("TV series"),
                                          qsTr("Variety shows"), qsTr("Documentaries"), qsTr("Videos")]
    // a site and type's filters, kept for the session
    property var explorerFilters: ({})
    property var explorerFilterSets: ({})
    function setExplorerFilters(filters) {
        explorerFilters = filters
        explorerFilterSets = Object.assign({}, explorerFilterSets,
                                           { [App.providers.currentName + "/" + App.providers.currentTypeIndex]: filters })
    }
    property Connections filterSwitch: Connections {
        target: App.providers
        function onCurrentTypeIndexChanged() {
            Ui.explorerFilters = Ui.explorerFilterSets[App.providers.currentName + "/" + App.providers.currentTypeIndex] ?? ({})
        }
    }
    // {provider, genre} or {provider, uploader, uploaderName} for Explore to open
    property var pendingGenre: null
    function keyFor(action) {
        const keys = App.shortcuts.bindings[action] ?? []
        return keys.length > 0 ? keys[0] : ""
    }
    // a key after its label, "Filter (F)" and 筛选（F）
    function withKey(label, key) { return key === "" ? label : label + qsTr(" (%1)").arg(key) }
    function tipWithKey(label, action) { return withKey(label, keyFor(action)) }
    // a label and its value, "Genre: Horror" and 类型：恐怖
    function labelled(label, value) { return qsTr("%1: %2").arg(label).arg(value) }
    // the site's genre filter option named like a genre chip
    function genreOption(groups, genre) {
        const key = text => String(text).toLowerCase().replace(/[\s\-_'.·]+/g, "")
        const wanted = key(genre)
        const genres = (groups || []).find(group => group.key === "genre")
        return (genres ? genres.options : []).find(option => key(option.label) === wanted || key(option.value) === wanted) || null
    }
    readonly property real coverAspect: 319 / 225

    readonly property int minWidth: 960
    readonly property int minHeight: 600

    readonly property int defaultWidth:  App.settings.windowWidth
    readonly property int defaultHeight: App.settings.windowHeight

    readonly property var sizePresets: [
        { w: 1280, h: 720 },  { w: 1366, h: 768 },  { w: 1440, h: 900 },
        { w: 1600, h: 900 },  { w: 1680, h: 1050 }, { w: 1920, h: 1080 }
    ]

    property real uiScale: 1.0

    readonly property string fontFamily: App.settings.appFont || Application.font.family

    readonly property real baseScale: 1.15

    function sp(n) {
        return Math.round(n * uiScale * baseScale)
    }

    readonly property int controlHeight: sp(40)
    readonly property int toolbarHeight: controlHeight + 12

    function gotoPage(page)     { if (root) root.gotoPage(page) }
    // leaves fullscreen first, for a page asked for outright
    function showPage(page)     { if (root) root.showPage(page) }
    function searchWeb(query) { Qt.openUrlExternally("https://www.google.com/search?q=" + encodeURIComponent(query)) }
    property string pendingSearch: ""
    function searchProviders(query) {
        lastSearch = query
        pendingSearch = query
        setExplorerFilters({})
        showPage(MainWindow.Explore)
    }
    function offerUndo(message, undo, commit) { if (root) root.offerUndo(message, undo, commit) }
    // a key merges repeats into one toast
    function showInfo(message, key) { if (root) root.showInfo(message, key) }
    // the Menu key or Shift+F10, as Windows opens a context menu
    function isMenuKey(event) {
        return event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier) !== 0)
    }
    // index -1 is the show open in Details, else an Explore result
    function addToLibrary(index, type) {
        const done = App.addToLibrary(index, type)
        if (!done.link) return
        const rows = done.rows
        const list = libraryTypeNames[type]
        offerUndo(rows.length > 0 ? qsTr("Moved “%1” to %2.").arg(done.title).arg(list)
                                  : qsTr("Added “%1” to %2.").arg(done.title).arg(list),
                  () => rows.length > 0 ? App.library.restoreRows("shows", rows) : App.library.remove(done.link))
    }
    // one Undo brings every show back
    function removeFromLibrary(links) {
        let rows = []
        for (const link of links) rows = rows.concat(App.library.remove(link))
        if (rows.length > 0)
            offerUndo(rows.length === 1 ? qsTr("Removed “%1” from the library.").arg(rows[0].title)
                                        : qsTr("Removed %1 shows from the library.").arg(rows.length),
                      () => App.library.restoreRows("shows", rows))
    }
    // History's menu and Settings > System offer the same limits
    readonly property var historyLimits: [100, 500, 1000, 0]
    function historyLimitText(limit) {
        return limit === 0 ? qsTr("Every show") : qsTr("%1 shows").arg(Number(limit).toLocaleString(Qt.locale(), "f", 0))
    }
    // History and Settings both set the limit; the shows it drops come back with Undo
    function setHistoryLimit(limit) {
        const before = App.library.historyLimit
        const rows = App.library.setHistoryLimit(limit)
        if (rows.length === 0) return
        offerUndo(qsTr("Removed the %1 oldest shows from History.").arg(rows.length), () => {
            App.library.setHistoryLimit(before)
            App.library.restoreRows("history", rows)
        })
    }
    // plain text made safe to place in StyledText or rich text
    function escapeHtml(text) {
        return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }
    // text as StyledText with every match of query in bold accent, for search results
    function marked(text, query) {
        if (query === "") return escapeHtml(text)
        const lower = text.toLowerCase()
        let out = "", from = 0
        for (let at = lower.indexOf(query); at >= 0; at = lower.indexOf(query, from)) {
            out += escapeHtml(text.slice(from, at)) + "<b><font color=\"" + Theme.textAccent + "\">"
                 + escapeHtml(text.slice(at, at + query.length)) + "</font></b>"
            from = at + query.length
        }
        return out + escapeHtml(text.slice(from))
    }
    property real now: Date.now()
    property Timer clock: Timer { interval: 60000; repeat: true; running: true; onTriggered: Ui.now = Date.now() }
    // one 30 Hz sweep, 0 to 1 over 1.15 s, shared by every loading shimmer; it runs only while one shows
    property int shimmerUsers: 0
    property real shimmer: 0
    property Timer shimmerClock: Timer {
        interval: 33
        repeat: true
        running: Ui.shimmerUsers > 0 && !Theme.reduceMotion
        onTriggered: Ui.shimmer = (Ui.shimmer + interval / 1150) % 1
    }
    function ago(seconds) {
        const elapsed = Math.max(0, now / 1000 - seconds)
        if (elapsed < 60) return qsTr("Just now")
        if (elapsed < 3600) return qsTr("%1 min ago").arg(Math.floor(elapsed / 60))
        if (elapsed < 86400) return qsTr("%1 h ago").arg(Math.floor(elapsed / 3600))
        return dateText(new Date(seconds * 1000), "day")
    }
    // an air day, with its year when that is not this one
    function airDay(seconds) {
        const day = new Date(seconds * 1000)
        return dateText(day, day.getFullYear() === new Date(now).getFullYear() ? "day" : "dayYear")
    }
    // a date in the app's language, which names and orders its parts its own way; monthShort is "MMM yyyy"
    function dateText(date, form) {
        const pattern = form === "day" ? qsTr("d MMM")
                      : form === "dayYear" ? qsTr("d MMM yyyy")
                      : form === "dayLong" ? qsTr("d MMMM")
                      : form === "dayLongYear" ? qsTr("d MMMM yyyy")
                      : form === "weekday" ? qsTr("dddd d MMM")
                      : form === "weekdayTime" ? qsTr("ddd d MMM, HH:mm")
                      : form === "month" ? qsTr("MMMM yyyy")
                      : qsTr("MMM yyyy")
        return Qt.locale().toString(date, pattern)
    }
    // a span in hours and minutes: "45 min", "1 h 20 min"
    function spanText(seconds) {
        const minutes = Math.round(Math.max(0, seconds) / 60)
        const hours = Math.floor(minutes / 60)
        if (hours === 0) return qsTr("%1 min").arg(minutes)
        return minutes % 60 === 0 ? qsTr("%1 h").arg(hours.toLocaleString(Qt.locale(), "f", 0))
                                  : qsTr("%1 h %2 min").arg(hours.toLocaleString(Qt.locale(), "f", 0)).arg(minutes % 60)
    }
    // the Maximum quality choices; 0 is the best there is
    readonly property var qualityHeights: [0, 2160, 1440, 1080, 720, 480]
    function qualityName(height) { return height > 0 ? height + "p" : qsTr("Best quality") }
    // names for App.settings.danmakuSteps(kind), in its order
    function danmakuStepNames(kind) {
        switch (kind) {
        case "speed":  return [qsTr("Slowest"), qsTr("Slow"), qsTr("Normal"), qsTr("Fast"), qsTr("Fastest")]
        case "area":   return ["1/4", "1/2", "3/4", qsTr("Full")]
        case "filter": return [qsTr("Off"), qsTr("Light"), qsTr("Medium"), qsTr("Strict")]
        case "amount": return [qsTr("Few"), qsTr("Some"), qsTr("Many"), qsTr("All")]
        }
        return []
    }
    function timeText(seconds) {
        // a time not known yet reads as zero, not NaN
        const s = Math.max(0, Math.floor(seconds)) || 0
        const pad = n => n < 10 ? "0" + n : "" + n
        const h = Math.floor(s / 3600)
        return (h > 0 ? pad(h) + ":" : "") + pad(Math.floor(s % 3600 / 60)) + ":" + pad(s % 60)
    }
    // each part encoded: a "#" in a show's name would end the path
    // a path starting // is a network (UNC) folder, file://host/share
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
    // shared controls over video take the overlay look; the surface marks itself overlaySurface
    function inOverlay(item) {
        for (let p = item; p; p = p.parent)
            if (p.overlaySurface === true) return true
        return false
    }
    function labelOf(item) {
        let owner = item.parent
        for (let depth = 0; owner && depth < 4; ++depth, owner = owner.parent)
            if (typeof owner.label === "string" && owner.label !== "") return owner.label
        return ""
    }
    function clickOnEnter(event, button) {
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return
        event.accepted = true
        if (!event.isAutoRepeat) button.click()
    }
    function togglePip()        { if (root) root.togglePip() }
    function toggleFullscreen() { if (root) root.toggleFullscreen() }
}
