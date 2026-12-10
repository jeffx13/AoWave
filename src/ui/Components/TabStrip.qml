pragma ComponentBehavior: Bound
import QtQuick

// tabs as {key, label, icon, count, longest, fresh}: longest is the count room is kept for
Item {
    id: strip
    property var parts: []
    property string current: ""
    FontMetrics { id: figures; font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.captionSize) } }
    property bool stacked: false
    // they stand on a page's painting, the first of them so far in
    property bool raised: false
    property real lead: 0
    readonly property int at: parts.findIndex(part => part.key === current)
    readonly property var cells: tabs
    function lengthAt(room) {
        let long = 2 * row.x + row.spacing * (parts.length - 1)
        for (let i = 0; i < tabs.count; ++i) long += cells.itemAt(i)?.lengths[room] ?? 0
        return long
    }
    readonly property int room: stacked || lengthAt(2) <= width ? 2 : lengthAt(1) <= width ? 1 : 0
    // what each stacked tab has beside its label
    readonly property real spare: {
        let named = 0
        for (let i = 0; stacked && i < tabs.count; ++i) named += cells.itemAt(i)?.named ?? 0
        return Math.max(0, (width - 2 * row.x - row.spacing * (parts.length - 1) - named) / Math.max(1, parts.length))
    }
    readonly property bool unnamed: stacked && spare < Ui.sp(8) && parts.every(part => !!part.icon)
    signal picked(string key)
    function step(by) {
        const next = at + by
        if (next >= 0 && next < parts.length) picked(parts[next].key)
    }

    implicitHeight: Ui.sp(stacked ? 58 : 50)
    implicitWidth: lengthAt(2)
    activeFocusOnTab: true
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Accessible.role: Accessible.PageTabList
    Accessible.name: at >= 0 ? parts[at].label : ""

    Skinned { id: ground; anchors.fill: parent; part: "Tabs"; control: strip }
    FocusRing { shown: strip.activeFocus }

    Row {
        id: row
        x: Math.max(strip.lead, ground.skin?.inset ?? 0)
        spacing: ground.skin?.foot ?? 0
        Repeater {
            id: tabs
            // by number, so a count that changes leaves the rest as it is
            model: strip.parts.length
            delegate: Item {
                id: tab
                required property int index
                readonly property var modelData: strip.parts[index] ?? { key: "", label: "" }
                // with its name alone, with its icon, with its count too
                readonly property var lengths: {
                    const name = label.implicitWidth, icon = modelData.icon ? Ui.sp(26) : 0
                    return [name + Ui.sp(22), name + icon + Ui.sp(22), name + icon + (count.kept > count.leftPadding ? Ui.sp(8) + count.kept : 0) + Ui.sp(32)]
                }
                readonly property real named: label.implicitWidth
                readonly property bool chosen: index === strip.at
                readonly property bool stacked: strip.stacked
                // where the count stands and how much of it shows, for a theme that puts something under it
                readonly property var tally: ({ x: words.x + count.x + count.leftPadding, width: count.implicitWidth - count.leftPadding, shown: count.visible ? count.opacity / count.full : 0 })
                readonly property bool raised: strip.raised
                readonly property bool hovered: hover.hovered
                width: strip.unnamed ? (strip.width - 2 * row.x - row.spacing * (strip.parts.length - 1)) / strip.parts.length
                       : strip.stacked ? named + strip.spare : lengths[strip.room]
                height: Ui.sp(strip.stacked ? 54 : 42)
                z: chosen ? 1 : 0
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.label + (fresh.count > 0 ? ", " + fresh.text : "")
                Accessible.selected: chosen
                Accessible.onPressAction: strip.picked(modelData.key)
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: strip.picked(tab.modelData.key) }
                Tip { visible: hover.hovered && strip.unnamed; text: tab.modelData.label }
                Skinned { id: look; anchors { left: parent.left; right: parent.right; top: parent.top } height: parent.height + (skin?.foot ?? 0); part: "Tab"; control: tab }
                CountBadge {
                    id: fresh
                    anchors { right: parent.right; rightMargin: Ui.sp(3); top: parent.top; topMargin: -Ui.sp(9) }
                    z: 1
                    count: tab.modelData.fresh ?? 0
                    sign: "+"
                    news: true
                    key: tab.modelData.key
                }
                Grid {
                    id: words
                    anchors { horizontalCenter: parent.horizontalCenter; horizontalCenterOffset: -(look.skin?.inset ?? 0); verticalCenter: look.verticalCenter }
                    // counts only what shows, or the Grid keeps a gap for what does not
                    columns: strip.stacked ? 1 : 1 + Number(icon.visible) + Number(count.visible)
                    spacing: Ui.sp(strip.stacked ? 3 : 8)
                    horizontalItemAlignment: Grid.AlignHCenter
                    verticalItemAlignment: Grid.AlignVCenter
                    AppIcon {
                        id: icon
                        visible: !!tab.modelData.icon && strip.room > 0
                        name: tab.modelData.icon ?? ""
                        filled: tab.chosen
                        size: Ui.sp(18)
                        color: look.skin?.ink ?? Theme.textPrimary
                    }
                    Text {
                        id: label
                        visible: !strip.unnamed
                        text: tab.modelData.label
                        color: look.skin?.ink ?? Theme.textPrimary
                        font.pixelSize: Ui.tp(strip.stacked ? Theme.captionSize : Theme.bodySize)
                    }
                    Text {
                        id: count
                        readonly property real full: 0.75
                        readonly property real kept: { void figures.font; return Math.max(implicitWidth, leftPadding + Math.ceil(figures.advanceWidth(tab.modelData.longest ?? ""))) }
                        visible: !strip.stacked && strip.room > 1 && kept > leftPadding
                        leftPadding: Ui.sp(3)
                        width: kept
                        text: tab.modelData.count ? String(tab.modelData.count) : ""
                        color: look.skin?.ink ?? Theme.textMuted
                        opacity: text !== "" ? full : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                }
            }
        }
    }
}
