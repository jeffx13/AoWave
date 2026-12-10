pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: segmented

    // {key, label, icon, count}; count is a number or a site's text, hidden when 0 or empty
    property var parts: []
    property string current: ""
    // room kept for a count as long as this, so the strip stays one size as its counts grow
    property string longestCount: ""
    property bool stacked: false
    property bool onPainting: false
    readonly property var cut: onPainting ? Theme.look.choice : stacked ? { size: Theme.captionSize, high: 54, pad: 20 } : { size: Theme.bodySize, high: overlay ? 34 : 38, pad: 26 }
    signal picked(string key)

    readonly property bool overlay: Ui.inOverlay(segmented)
    readonly property int at: parts.findIndex(part => part.key === current)
    readonly property real inset: look.skin?.inset ?? 0
    readonly property real spacing: Ui.sp(5)
    readonly property real iconSize: stacked ? Ui.sp(18) : Math.round(labelMetrics.font.pixelSize * 0.95)
    readonly property real inner: Math.max(0, width - inset * 2)
    // on both sides of a label together
    readonly property real pad: Ui.sp(cut.pad)
    readonly property bool showCounts: !stacked && inner >= whole(true, true)
    readonly property bool showIcons: stacked || inner >= whole(true, false)
    readonly property var own: parts.map(part => needs(part, showIcons, showCounts))
    readonly property real spare: (inner - own.reduce((sum, need) => sum + need, 0)) / Math.max(1, parts.length)
    // what each gives up of the space beside its label
    readonly property real tight: Math.min(pad * 0.7, Math.max(0, -spare))
    // and of the label itself, whose letters shrink, where that is not enough
    readonly property real short: Math.max(0, -spare - tight)
    readonly property var widths: stacked && inner >= Math.max(0, ...own) * parts.length ? own.map(() => inner / parts.length)
                                                                                         : own.map(need => need - tight - short + Math.max(0, spare))

    function offset(index) { return widths.slice(0, index).reduce((sum, part) => sum + part, 0) }
    function countText(part) {
        const count = part.count
        return count === undefined || count === null || count === 0 || count === "" || count === "0" ? "" : String(count)
    }
    function needs(part, icon, count) {
        void labelMetrics.font
        const counted = count ? longestCount || countText(part) : ""
        return Math.ceil(labelMetrics.advanceWidth(part.label)) + 1 + pad
             + (icon && part.icon && !stacked ? iconSize + spacing : 0) + (counted !== "" ? Math.ceil(labelMetrics.advanceWidth(counted)) + spacing : 0)
    }
    function whole(icon, count) {
        const all = parts.map(part => needs(part, icon, count))
        return stacked ? Math.max(0, ...all) * parts.length : all.reduce((sum, need) => sum + need, 0)
    }
    function step(by) {
        const next = at + by
        if (next >= 0 && next < parts.length) picked(parts[next].key)
    }

    implicitHeight: Ui.sp(cut.high)
    implicitWidth: whole(true, true) + inset * 2

    activeFocusOnTab: true
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Accessible.role: Accessible.PageTabList
    readonly property string rowLabel: Ui.labelOf(segmented)
    readonly property string chosenLabel: at >= 0 ? parts[at].label : ""
    Accessible.name: rowLabel || chosenLabel
    Accessible.description: rowLabel ? chosenLabel : ""

    FontMetrics {
        id: labelMetrics
        font { family: Ui.fontFamily; pixelSize: Ui.tp(segmented.cut.size) }
    }
    Skinned { id: look; anchors.fill: parent; part: "Segments"; control: segmented }
    FocusRing { shown: segmented.activeFocus }

    Row {
        x: segmented.inset
        y: segmented.inset
        Repeater {
            // by number, so a count that changes leaves the rest as it is
            model: segmented.parts.length
            delegate: Item {
                id: part
                required property int index
                readonly property var modelData: segmented.parts[index] ?? { key: "", label: "" }
                readonly property bool chosen: index === segmented.at
                readonly property color ink: chosen ? look.skin?.ink ?? Theme.textPrimary : (segmented.overlay ? Theme.over : Theme.pal).text
                width: segmented.widths[part.index] ?? 0
                height: segmented.height - segmented.inset * 2
                Accessible.role: Accessible.PageTab
                Accessible.name: label.text
                Accessible.selected: chosen
                Accessible.onPressAction: segmented.picked(modelData.key)

                Place.pointer: Qt.PointingHandCursor
                TapHandler { onTapped: segmented.picked(part.modelData.key) }

                Grid {
                    anchors.centerIn: parent
                    // a Grid keeps a gap for a column that holds nothing, which would push the label off the middle
                    columns: segmented.stacked ? 1 : 1 + Number(icon.visible) + Number(count.visible)
                    spacing: segmented.stacked ? Ui.sp(4) : segmented.spacing
                    horizontalItemAlignment: Grid.AlignHCenter
                    verticalItemAlignment: Grid.AlignVCenter
                    AppIcon {
                        id: icon
                        visible: segmented.showIcons && !!part.modelData.icon
                        name: part.modelData.icon || ""
                        filled: part.chosen
                        size: segmented.iconSize
                        color: part.ink
                    }
                    Text {
                        id: label
                        width: Math.min(implicitWidth, part.width - segmented.pad + segmented.tight
                                                       - (icon.visible && !segmented.stacked ? icon.width + segmented.spacing : 0)
                                                       - (count.visible ? count.implicitWidth + segmented.spacing : 0))
                        height: segmented.stacked ? Math.round(font.pixelSize * 1.15) : undefined
                        verticalAlignment: Text.AlignVCenter
                        text: part.modelData.label
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                        color: part.ink
                        font: labelMetrics.font
                    }
                    Text {
                        id: count
                        visible: segmented.showCounts && text !== ""
                        text: segmented.countText(part.modelData)
                        color: part.ink
                        opacity: 0.75
                        font: labelMetrics.font
                    }
                }
            }
        }
    }
}
