pragma Singleton
import QtQuick

QtObject {
    id: theme

    // in the order Settings shows them
    readonly property list<Measures> all: [WaveTheme {}, InkTheme {}, MangaTheme {}, ScrapbookTheme {}]
    // one of them, or "surprise" for another each day
    property string name: "wave"
    // day, night or clock, which is night from 19:00 to 07:00
    property string daylight: "clock"
    property date now: new Date()
    readonly property int today: Math.floor((now.getTime() / 60000 - now.getTimezoneOffset()) / 1440)
    readonly property bool night: daylight === "night" || (daylight === "clock" && (now.getHours() < 7 || now.getHours() >= 19))
    property Timer clock: Timer { interval: 60000; repeat: true; running: true; onTriggered: theme.now = new Date() }
    property bool reduceMotion: false
    // false while a video plays or another window is in front, so painted things hold still
    property bool alive: true

    readonly property Measures look: name === "surprise" ? all[today % all.length] : all.find(one => one.name === name) ?? all[0]
    readonly property Shades pal: night ? look.night : look.day
    // of what lies over a video, dark by day too
    readonly property Shades over: look.film
    readonly property Shades slip: night ? look.slipNight : look.slipDay
    readonly property bool isLight: !night

    // reads look directly, so a binding that drops a theme-only part hears of a change first
    function part(name) { return "qrc:/App/src/ui/Themes/" + look.label + "/" + name + "Look.qml" }
    function art(name) { return "qrc:/App/resources/themes/" + look.name + "/" + name }

    function dur(ms) { return reduceMotion ? 0 : ms }

    readonly property int bodySize: 17
    readonly property int buttonSize: 17
    readonly property int titleSize: 34
    readonly property int headingSize: 21
    readonly property int nameSize: 19
    readonly property int metadataSize: 15
    readonly property int captionSize: 15
    // the cover sheet is printed paper in every theme
    readonly property string mathFamily: "Cambria Math"
    readonly property string serifFamily: "Cambria"
    readonly property color sheetPaper: "#FCFCFA"
    readonly property color sheetInk: "#1A1A1E"
    readonly property color sheetMuted: "#585B63"
    readonly property color sheetRule: "#C9C6BF"
    readonly property color sheetAccent: "#7B2230"
    readonly property int scrollbarGutter: 16

    readonly property color accent:        pal.accent
    readonly property color textAccent:    pal.link
    readonly property color textSuccess:   pal.good
    readonly property color textDanger:    pal.bad
    readonly property color textWarning:   pal.warn

    readonly property color background:    pal.paper
    readonly property color surfaceAlt:    pal.tint
    readonly property color surfaceRaised: pal.raised
    readonly property color border:        pal.line

    readonly property color textPrimary:   pal.text
    readonly property color textSecondary: pal.soft
    readonly property color textMuted:     pal.sub
    readonly property color textDisabled:  Qt.alpha(textMuted, 0.55)

    readonly property color info:          pal.info
    readonly property color success:       pal.good
    readonly property color danger:        pal.bad

    readonly property color hoverFill:     Qt.alpha(pal.text, 0.07)

    // selected text keeps its own colour on this wash, at 4.5:1 or more on every surface
    readonly property color selection:     Qt.alpha(pal.accent, isLight ? 0.18 : 0.25)
    readonly property color overlaySelection: Qt.alpha(Qt.darker(over.accent, 1.8), 0.7)
    readonly property color accentSoft:    Qt.alpha(accent, 0.12)

    // levels as the log model numbers them, from debug 0 to error 3
    function logColor(level) {
        switch (level) {
        case 3:  return textDanger
        case 2:  return textWarning
        case 1:  return info
        default: return textMuted
        }
    }

    readonly property color overlayScrimMid:   Qt.alpha(over.paper, 0.72)
    readonly property color overlayLine:       over.line
    // in the order of Ui.danmakuSites, the first for the show's own site and any unlisted one
    readonly property var siteInks: ["#8fa3bf", "#fb7299", "#ff9a2e", "#35c75a", "#ffd23f", "#3aa6ff", "#ff5a4d", "#25d8d3", "#c08cff", "#b9855c", "#a9dc34"]
    readonly property color overlayFillSoft:   Qt.alpha(over.text, 0.04)
    readonly property color overlayFill:       Qt.alpha(over.text, 0.07)
    readonly property color overlayFillActive: Qt.alpha(over.text, 0.22)

    readonly property color onOverlay:         over.text
    readonly property color onOverlayMuted:    over.soft
    readonly property color onOverlayDim:      over.sub
    readonly property color onOverlayFaint:    Qt.darker(over.sub, 1.15)
    readonly property color onOverlayAccent:   over.lit
    readonly property color onOverlayWarning:  over.warn
    readonly property color onOverlaySuccess:  over.good
    readonly property color onOverlayDanger:   over.bad

    readonly property color ink: "#12141C"
    readonly property color inkLight: "#FFFFFF"

    function luminance(c: color): real {
        const lin = v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }
    function contrast(a: color, b: color): real {
        const x = luminance(a), y = luminance(b)
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
    }
    function inkOn(bg: color): color { return contrast(bg, ink) > contrast(bg, inkLight) ? ink : inkLight }
    // not onAccent, which QML never binds beside an accent property
    readonly property color accentInk: inkOn(accent)
}
