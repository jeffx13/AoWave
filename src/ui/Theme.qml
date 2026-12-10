pragma Singleton
import QtQuick

QtObject {
    id: theme

    property string name: "nightfall"
    property string customAccent: ""

    readonly property int bodySize: 21
    readonly property int labelSize: 21
    readonly property int buttonSize: 21
    readonly property int headingSize: 28
    readonly property int metadataSize: 17
    readonly property int compactSize: 18
    readonly property int captionSize: 14
    readonly property string monoFamily: "Consolas"
    // the cover sheet is printed paper in every theme
    readonly property string mathFamily: "Cambria Math"
    readonly property string serifFamily: "Cambria"
    readonly property color sheetPaper: "#FCFCFA"
    readonly property color sheetInk: "#1A1A1E"
    readonly property color sheetMuted: "#585B63"
    readonly property color sheetRule: "#C9C6BF"
    readonly property color sheetAccent: "#7B2230"
    readonly property int scrollbarGutter: 16
    property bool reduceMotion: false
    property bool highContrast: false

    function dur(ms) { return reduceMotion ? 0 : ms }

    readonly property var dark: ({
        "nightfall": {
            label: "Nightfall",
            accent: "#7C83FF", accent2: "#C084FC",
            background: "#0F1329", bgBottom: "#080B1B",
            surface: "#171C3A", surfaceAlt: "#202750", surfaceRaised: "#262E5C", surfaceDeep: "#0B0E22",
            border: "#2B3466", borderStrong: "#3D478A",
            textPrimary: "#ECEEFF", textSecondary: "#C3C8EC", textMuted: "#9298C2",
            info: "#60A5FA", success: "#34D399", warning: "#FBBF24", danger: "#FB7185"
        },
        "sakura": {
            label: "Sakura Night",
            accent: "#F472B6", accent2: "#FB923C",
            background: "#1C1224", bgBottom: "#110A18",
            surface: "#26182F", surfaceAlt: "#331F3D", surfaceRaised: "#3B2547", surfaceDeep: "#150C1B",
            border: "#45304F", borderStrong: "#5C4268",
            textPrimary: "#FBEFF6", textSecondary: "#DCC6D4", textMuted: "#A68EA3",
            info: "#93C5FD", success: "#6EE7B7", warning: "#FCD34D", danger: "#FB7185"
        },
        "tokyo": {
            label: "Tokyo",
            accent: "#7AA2F7", accent2: "#BB9AF7",
            background: "#1A1B26", bgBottom: "#13141C",
            surface: "#24283B", surfaceAlt: "#2F3450", surfaceRaised: "#333855", surfaceDeep: "#16161E",
            border: "#3B4261", borderStrong: "#545C7E",
            textPrimary: "#C0CAF5", textSecondary: "#A9B1D6", textMuted: "#9EA3BD",
            info: "#7DCFFF", success: "#9ECE6A", warning: "#E0AF68", danger: "#F7768E"
        },
        "aurora": {
            label: "Aurora",
            accent: "#2DD4BF", accent2: "#A3E635",
            background: "#0B1A1E", bgBottom: "#061114",
            surface: "#12262B", surfaceAlt: "#1A343A", surfaceRaised: "#214147", surfaceDeep: "#08171B",
            border: "#24444B", borderStrong: "#345B63",
            textPrimary: "#E3F6F4", textSecondary: "#B5D8D6", textMuted: "#89AEB0",
            info: "#38BDF8", success: "#4ADE80", warning: "#FACC15", danger: "#FB7185"
        },
        "ink": {
            label: "Ink",
            accent: "#5B8CFF", accent2: "#22D3EE",
            background: "#0A0A0C", bgBottom: "#000000",
            surface: "#121216", surfaceAlt: "#1B1B21", surfaceRaised: "#23232B", surfaceDeep: "#050507",
            border: "#26262E", borderStrong: "#3A3A45",
            textPrimary: "#F4F4F6", textSecondary: "#C2C2CA", textMuted: "#8A8A93",
            info: "#60A5FA", success: "#22C55E", warning: "#F59E0B", danger: "#EF4444"
        }
    })

    readonly property var light: ({
        "paper": {
            label: "Paper",
            accent: "#4F46E5", accent2: "#DB2777",
            background: "#F7F5F0", bgBottom: "#ECE8E0",
            surface: "#FFFFFF", surfaceAlt: "#F1EEE7", surfaceRaised: "#FBFAF7", surfaceDeep: "#E7E2D8",
            border: "#DDD7CB", borderStrong: "#C5BDAE",
            textPrimary: "#1E1B16", textSecondary: "#4A463E", textMuted: "#69645A",
            info: "#2563EB", success: "#15803D", warning: "#B45309", danger: "#DC2626"
        },
        "matcha": {
            label: "Matcha",
            accent: "#2F7A2C", accent2: "#AE7703",
            background: "#F2F7EF", bgBottom: "#E4EEDF",
            surface: "#FFFFFF", surfaceAlt: "#EAF2E4", surfaceRaised: "#FAFCF8", surfaceDeep: "#DDE9D6",
            border: "#CEDCC5", borderStrong: "#AFC4A3",
            textPrimary: "#1B2A1B", textSecondary: "#3E4D3B", textMuted: "#5C6959",
            info: "#0369A1", success: "#15803D", warning: "#B45309", danger: "#DC2626"
        },
        "lagoon": {
            label: "Lagoon",
            accent: "#0E7490", accent2: "#0284C7",
            background: "#EFF8F9", bgBottom: "#DFEEF1",
            surface: "#FFFFFF", surfaceAlt: "#E4F1F3", surfaceRaised: "#F8FCFC", surfaceDeep: "#D6E8EB",
            border: "#C7DDE1", borderStrong: "#A3C4CA",
            textPrimary: "#12292E", textSecondary: "#35494F", textMuted: "#56696E",
            info: "#0369A1", success: "#15803D", warning: "#B45309", danger: "#DC2626"
        },
        "peony": {
            label: "Peony",
            accent: "#7C3AED", accent2: "#E11D48",
            background: "#F8F4FB", bgBottom: "#EEE6F5",
            surface: "#FFFFFF", surfaceAlt: "#F2EAF8", surfaceRaised: "#FBF9FD", surfaceDeep: "#E9DFF1",
            border: "#DFD2EA", borderStrong: "#C4B1D5",
            textPrimary: "#26192F", textSecondary: "#493A55", textMuted: "#6C5C78",
            info: "#2563EB", success: "#15803D", warning: "#B45309", danger: "#DC2626"
        },
        "dawn": {
            label: "Dawn",
            accent: "#A54C66", accent2: "#B07425",
            background: "#FAF4ED", bgBottom: "#F2E9E1",
            surface: "#FFFAF3", surfaceAlt: "#F4EDE4", surfaceRaised: "#FFFDFA", surfaceDeep: "#EBE2D8",
            border: "#E2D7CB", borderStrong: "#CDBDAC",
            textPrimary: "#4D496B", textSecondary: "#5A5574", textMuted: "#66627B",
            info: "#286983", success: "#3A7D5C", warning: "#B45309", danger: "#C7304B"
        }
    })

    readonly property string resolvedName: dark[name] || light[name] ? name : "nightfall"
    readonly property bool isLight: light[resolvedName] !== undefined
    readonly property var pal: isLight ? light[resolvedName] : dark[resolvedName]

    function swatches(wantLight) {
        const set = wantLight ? light : dark
        return Object.keys(set).map(n => ({ name: n, label: set[n].label }))
    }
    function palette(n) { return dark[n] ? dark[n] : light[n] }

    readonly property string accent:       customAccent !== "" ? customAccent : pal.accent
    readonly property string accent2:      pal.accent2
    readonly property string accentLight:  isLight ? Qt.darker(accent, 1.15) : Qt.lighter(accent, 1.25)
    readonly property string textAccent:   isLight ? Qt.darker(accent, 1.25) : Qt.lighter(accent, 1.35)
    readonly property string textSuccess:  isLight ? Qt.darker(success, 1.15) : success
    readonly property string textDanger:   isLight ? Qt.darker(danger, 1.2) : Qt.lighter(danger, 1.15)
    readonly property string textWarning:  isLight ? Qt.darker(warning, 1.6) : warning

    readonly property string background:    pal.background
    readonly property string bgBottom:      pal.bgBottom
    readonly property string surface:       pal.surface
    readonly property string surfaceAlt:    pal.surfaceAlt
    readonly property string surfaceRaised: pal.surfaceRaised
    readonly property string surfaceDeep:   pal.surfaceDeep
    readonly property string borderStrong:  !highContrast ? pal.borderStrong
                                          : isLight ? Qt.darker(pal.borderStrong, 1.5) : Qt.lighter(pal.borderStrong, 1.9)
    readonly property string border:        highContrast ? borderStrong : pal.border

    readonly property string textPrimary:   pal.textPrimary
    readonly property string textSecondary: highContrast ? pal.textPrimary : pal.textSecondary
    readonly property string textMuted:     highContrast ? pal.textSecondary : pal.textMuted
    readonly property color  textDisabled:  Qt.alpha(textMuted, 0.55)

    readonly property string info:      pal.info
    readonly property string success:   pal.success
    readonly property string warning:   pal.warning
    readonly property string danger:    pal.danger

    readonly property color hoverFill:   isLight ? Qt.rgba(0, 0, 0, 0.05) : Qt.rgba(1, 1, 1, 0.06)
    readonly property color focusRing:   Qt.alpha(accent, 0.35)

    // selected text keeps its own colour on this wash, at 4.5:1 or more on every surface
    readonly property color selection:    isLight ? Qt.alpha(accent, 0.15) : overlaySelection
    readonly property color overlaySelection: Qt.alpha(Qt.darker(accent, 2.2), 0.7)
    readonly property color accentSoft:   Qt.alpha(accent, 0.12)
    readonly property color accentMuted:  Qt.alpha(accent, 0.19)
    readonly property color successSoft:  Qt.alpha(success, 0.12)
    readonly property color successMuted: Qt.alpha(success, 0.19)
    readonly property color dangerSoft:   Qt.alpha(danger, 0.14)

    // levels as the log model numbers them: debug, info, warning, error
    function logColor(level) {
        switch (level) {
        case 3:  return textDanger
        case 2:  return textWarning
        case 1:  return info
        default: return textMuted
        }
    }

    readonly property var libraryTypeColors: [info, accent2, warning, danger, success]
    function libraryTypeColor(type) {
        return (type >= 0 && type < libraryTypeColors.length) ? libraryTypeColors[type] : accent
    }

    readonly property color glossHi: isLight ? "#22000000" : "#70FFFFFF"
    readonly property color glossLo: isLight ? "#10000000" : "#12FFFFFF"

    readonly property color overlayScrim:      "#E2060A14"
    readonly property color overlayScrimMid:   "#B0080C18"
    readonly property color overlayScrimSoft:  "#40080C18"
    readonly property color overlayLine:       Qt.rgba(1, 1, 1, 0.06)
    readonly property color overlayFillSoft:   Qt.rgba(1, 1, 1, 0.04)
    readonly property color overlayFill:       Qt.rgba(1, 1, 1, 0.07)
    readonly property color overlayFillHover:  Qt.rgba(1, 1, 1, 0.12)
    readonly property color overlayFillActive: Qt.rgba(1, 1, 1, 0.21)

    readonly property color onOverlay:      "#F2F4F8"
    readonly property color onOverlayMuted: "#C7CEDB"
    readonly property color onOverlayDim:   "#9AA3B5"
    readonly property color onOverlayFaint: "#858DA0"
    readonly property color onOverlayAccent: Qt.lighter(accent, 1.6)
    readonly property color onOverlayWarning: Qt.lighter(warning, 1.35)
    readonly property color onOverlaySuccess: Qt.lighter(success, 1.35)
    readonly property color onOverlayDanger: Qt.lighter(danger, 1.35)

    readonly property color scrim: isLight ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.6)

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
