pragma ComponentBehavior: Bound
import QtQuick

// the one segmented control, for tabs and toggles: the picked part on a tinted pill
Rectangle {
    id: segmented

    // each {key, label, icon, count}; a count (a number or the site's own text) shows unless 0 or empty
    property var parts: []
    property string current: ""
    signal picked(string key)

    readonly property bool overlay: Ui.inOverlay(segmented)
    readonly property int at: parts.findIndex(part => part.key === current)
    readonly property real inset: Ui.sp(3)
    readonly property real spacing: Ui.sp(5)
    readonly property real iconSize: Math.round(labelMetrics.font.pixelSize * 0.95)
    readonly property real inner: Math.max(0, width - inset * 2)
    readonly property real room: parts.length > 0 ? inner / parts.length : 0
    // short of room, the counts go first, then the icons, then the equal widths
    readonly property bool showCounts: room >= widest(true, true)
    readonly property bool showIcons: room >= widest(true, false)
    readonly property var widths: {
        if (room >= widest(false, false)) return parts.map(() => room)
        const own = parts.map(part => needs(part, false, false))
        const spare = Math.max(0, inner - own.reduce((sum, need) => sum + need, 0)) / Math.max(1, parts.length)
        return own.map(need => need + spare)
    }

    function offset(index) { return widths.slice(0, index).reduce((sum, part) => sum + part, 0) }
    function countText(part) {
        const count = part.count
        return count === undefined || count === null || count === 0 || count === "" || count === "0" ? "" : String(count)
    }
    // whole pixels and one to spare: a bold label lays out a touch wider than its measure
    function needs(part, icon, count) {
        const counted = count ? countText(part) : ""
        return Math.ceil(labelMetrics.advanceWidth(part.label)) + 1 + labelMetrics.height
             + (icon && part.icon ? iconSize + spacing : 0) + (counted !== "" ? Math.ceil(labelMetrics.advanceWidth(counted)) + spacing : 0)
    }
    function widest(icon, count) {
        return parts.reduce((most, part) => Math.max(most, needs(part, icon, count)), 0)
    }
    function step(by) {
        const next = at + by
        if (next >= 0 && next < parts.length) picked(parts[next].key)
    }

    implicitHeight: Ui.sp(30)
    implicitWidth: widest(true, true) * parts.length + inset * 2
    radius: height / 2
    color: overlay ? Theme.overlayFillSoft : Theme.surfaceAlt
    border.width: 1
    border.color: overlay ? Theme.overlayLine : Theme.border

    activeFocusOnTab: true
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Accessible.role: Accessible.PageTabList
    Accessible.name: at >= 0 ? parts[at].label : ""

    FontMetrics {
        id: labelMetrics
        font.pixelSize: Ui.sp(Theme.metadataSize)
        font.weight: Font.DemiBold
    }
    FocusRing { shown: segmented.activeFocus; radius: segmented.radius + 3 }

    Rectangle {
        visible: segmented.at >= 0
        x: segmented.inset + segmented.offset(Math.max(0, segmented.at))
        y: segmented.inset
        width: segmented.widths[Math.max(0, segmented.at)] ?? 0
        height: segmented.height - segmented.inset * 2
        radius: height / 2
        color: Qt.alpha(Theme.accent, segmented.overlay ? 0.3 : 0.2)
        border.width: 1
        border.color: Qt.alpha(Theme.accent, 0.6)
        Behavior on x { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
    }

    Row {
        x: segmented.inset
        y: segmented.inset
        Repeater {
            model: segmented.parts
            delegate: Item {
                id: part
                required property var modelData
                required property int index
                readonly property bool chosen: index === segmented.at
                readonly property color ink: segmented.overlay ? (chosen || hover.hovered ? Theme.onOverlay : Theme.onOverlayMuted)
                                                               : (chosen || hover.hovered ? Theme.textPrimary : Theme.textSecondary)
                width: segmented.widths[part.index] ?? 0
                height: segmented.height - segmented.inset * 2
                Accessible.role: Accessible.PageTab
                Accessible.name: label.text
                Accessible.selected: chosen

                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: segmented.picked(part.modelData.key) }

                Row {
                    anchors.centerIn: parent
                    spacing: segmented.spacing
                    AppIcon {
                        id: icon
                        visible: segmented.showIcons && !!part.modelData.icon
                        anchors.verticalCenter: parent.verticalCenter
                        name: part.modelData.icon || ""
                        size: segmented.iconSize
                        color: part.ink
                    }
                    Text {
                        id: label
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, part.width - labelMetrics.height
                                                       - (icon.visible ? icon.width + segmented.spacing : 0)
                                                       - (count.visible ? count.implicitWidth + segmented.spacing : 0))
                        text: part.modelData.label
                        elide: Text.ElideRight
                        color: part.ink
                        font.pixelSize: labelMetrics.font.pixelSize
                        font.weight: part.chosen ? Font.DemiBold : Font.Medium
                    }
                    Text {
                        id: count
                        visible: segmented.showCounts && text !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: segmented.countText(part.modelData)
                        color: part.chosen ? part.ink : segmented.overlay ? Theme.onOverlayDim : Theme.textMuted
                        font.pixelSize: labelMetrics.font.pixelSize
                    }
                }
            }
        }
    }
}
