pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

// time counts only while a video plays, so a pause, buffering or a seek adds nothing
FocusScope {
    id: statsView

    required property PageTop pageTop
    readonly property Flickable view: scroller
    // at is the button that opens the menu
    signal menuAsked(Item at)

    property int days: 7
    property var stats: ({})
    readonly property real watched: stats.seconds ?? 0
    // every day of the period since counting began, played or not
    readonly property int periodDays: Math.max(1, stats.periodDays ?? 1)
    readonly property bool empty: watched <= 0 && (stats.finished ?? 0) <= 0
    // no other period would show more
    readonly property bool never: days === 0 || (stats.since ?? "") === ""

    function refresh() { stats = App.library.watchStats(days) }
    // past midnight the new day gets its bar
    readonly property real today: new Date(Ui.now).setHours(0, 0, 0, 0)
    onTodayChanged: if (visible) refresh()
    function setDays(value) {
        days = value
        App.settings.setValue("stats/days", value)
        refresh()
    }
    // where each range was left, for the visit
    property var places: ({})
    function turnDays(value) {
        if (value === days) return
        fade.turn(() => {
            const at = scroller.contentY, head = pageTop.height - pageTop.kept
            places[days] = at
            setDays(value)
            const kept = places[value] ?? Math.min(at, head)
            // while the painted top is in sight the tabs stand still
            scroller.contentY = at < head && kept < head ? at : kept
            Qt.callLater(() => scroller.returnToBounds())
        })
    }
    function clearStats() {
        Ui.offerStored(qsTr("Stats cleared."), App.stored.drop("statistics"))
    }

    Component.onCompleted: {
        const saved = Number(App.settings.value("stats/days", 7))
        days = [7, 30, 365, 0].indexOf(saved) >= 0 ? saved : 7
    }
    onVisibleChanged: if (visible) refresh()
    Connections {
        target: App.library
        function onWatchTimeChanged() { if (statsView.visible) Qt.callLater(statsView.refresh) }
    }

    function count(n) { return Number(n).toLocaleString(Qt.locale(), "f", 0) }
    function isoDay(date) {
        const pad = n => n < 10 ? "0" + n : "" + n
        return date.getFullYear() + "-" + pad(date.getMonth() + 1) + "-" + pad(date.getDate())
    }
    function dayOf(iso) { return new Date(iso + "T00:00:00") }
    function byDay() {
        const found = {}
        for (const entry of stats.days ?? []) found[entry.day] = entry
        return found
    }
    function dayTip(date, entry) {
        const parts = [Ui.dateText(date, "weekday"), Ui.spanText(entry ? entry.seconds : 0)]
        if (entry && entry.finished > 0)
            parts.push(entry.finished === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(entry.finished))
        return parts.join(" · ")
    }
    function lastDays(n) {
        const found = byDay(), out = []
        const today = new Date(statsView.today)
        for (let back = n - 1; back >= 0; --back) {
            const date = new Date(today.getFullYear(), today.getMonth(), today.getDate() - back)
            const entry = found[isoDay(date)]
            out.push({ date: date, seconds: entry ? entry.seconds : 0, tip: dayTip(date, entry) })
        }
        return out
    }
    // from when time began counting, since episodes finished before then have no time
    function months() {
        const list = stats.days ?? []
        if (list.length === 0) return []
        const today = new Date(statsView.today), first = dayOf(stats.since || isoDay(today)), totals = {}
        for (const entry of list) {
            const key = entry.day.substring(0, 7)
            totals[key] = (totals[key] ?? 0) + entry.seconds
        }
        const out = []
        for (let at = new Date(first.getFullYear(), first.getMonth(), 1); at <= today;
             at = new Date(at.getFullYear(), at.getMonth() + 1, 1)) {
            const seconds = totals[isoDay(at).substring(0, 7)] ?? 0
            out.push({ date: at, seconds: seconds,
                       tip: Ui.dateText(at, "month") + " · " + Ui.spanText(seconds) })
        }
        return out
    }
    function typeName(type) {
        if (type === -1) return qsTr("Local files")
        return type >= 1 && type <= 6 ? Ui.showTypeNames[type] : qsTr("Other")
    }
    function lastPart(link) { return String(link).replace(/[\\/]+$/, "").split(/[\\/]/).pop() }
    // how often the period holds each weekday, 0 being Sunday, since 30 days hold two of them five times
    function weekdayCounts() {
        const counts = [0, 0, 0, 0, 0, 0, 0], today = new Date(statsView.today)
        // no earlier than the day counting began, as the totals are
        const since = dayOf(stats.since || isoDay(today))
        const start = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1 - days)
        let at = days > 0 && start > since ? start : since
        for (; at <= today; at = new Date(at.getFullYear(), at.getMonth(), at.getDate() + 1)) ++counts[at.getDay()]
        return counts
    }

    readonly property var series: days === 0 ? months() : days === 365 ? [] : lastDays(days)
    readonly property var heat: days === 365 ? lastDays(365) : []

    Item {
        id: tools
        anchors { left: parent.left; right: parent.right; leftMargin: Ui.pageMargin; rightMargin: Ui.pageMargin }
        // the tabs rule the figures, so they sit below an album until it scrolls away
        readonly property real pinned: statsView.pageTop.below + Ui.sp(14)
        y: album.visible && !statsView.empty ? Math.max(pinned, content.y + album.height + Ui.sp(20) - scroller.contentY) : pinned
        z: 4
        height: filterRow.height
        MouseArea { anchors { fill: parent; margins: -Ui.sp(14) } acceptedButtons: Qt.AllButtons; hoverEnabled: true }
        GridLayout {
            id: filterRow
            width: parent.width
            columnSpacing: Ui.sp(16)
            rowSpacing: Ui.sp(8)
            columns: periodPicker.implicitWidth + columnSpacing + sinceText.implicitWidth + more.width <= width ? 2 : 1

            Segmented {
                id: periodPicker
                Layout.preferredHeight: Ui.controlHeight
                parts: [{ key: "7", label: qsTr("7 days") }, { key: "30", label: qsTr("30 days") },
                        { key: "365", label: qsTr("12 months") }, { key: "0", label: qsTr("All time") }]
                current: String(statsView.days)
                onPicked: key => statsView.turnDays(Number(key))
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Ui.sp(8)
                Text {
                    id: sinceText
                    Layout.fillWidth: true
                    horizontalAlignment: filterRow.columns === 2 ? Text.AlignRight : Text.AlignLeft
                    wrapMode: Text.Wrap
                    text: (statsView.stats.since ?? "") !== ""
                          ? qsTr("Time counted since %1").arg(Ui.dateText(statsView.dayOf(statsView.stats.since), "dayLongYear"))
                          : statsView.empty ? "" : qsTr("Time counts while a video plays")
                    color: Theme.textMuted
                    font.pixelSize: Ui.tp(Theme.metadataSize)
                }
                IconButton {
                    id: more
                    size: "large"
                    iconName: "ellipsis"
                    tip: qsTr("More actions")
                    onClicked: statsView.menuAsked(more)
                }
            }
        }
    }

    EmptyState {
        parent: room.still
        visible: statsView.empty
        y: tools.y + tools.height + Ui.sp(14)
        width: statsView.width
        height: statsView.height - y
        scene: "downloads"
        title: statsView.never ? qsTr("Nothing watched yet") : qsTr("Nothing watched in this period")
        hint: statsView.never ? qsTr("Time counts while a video plays.") : ""
        actionText: statsView.never ? "" : qsTr("Show all time")
        onActionTriggered: statsView.turnDays(0)
    }

    Keys.onPressed: event => keys.take(event)

    PageRoom {
        id: room
        starts: tools.y > tools.pinned ? statsView.pageTop.below : tools.y + tools.height + Ui.sp(6)
        view: scroller
    }
    CrossFade { id: fade; of: room }
    PageKeys { id: keys; flick: scroller; covered: room.starts }

    Flickable {
        id: scroller
        parent: room.still
        visible: !statsView.empty
        width: statsView.width
        height: statsView.height
        contentHeight: content.y + content.implicitHeight + Ui.sp(30) + Ui.miniRoom
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: AppScrollBar {
            parent: statsView
            visible: scroller.visible
            x: statsView.width - width - Ui.sp(6)
            y: Ui.barHeight
            height: statsView.height - y
        }

        ColumnLayout {
            id: content
            x: Ui.pageMargin
            y: statsView.pageTop.height + (album.visible ? Ui.sp(20) : Ui.sp(34) + tools.height)
            width: scroller.width - 2 * Ui.pageMargin
            spacing: 0

            Skinned {
                id: album
                active: Theme.look.statistics.album
                visible: active
                Layout.fillWidth: true
                Layout.preferredHeight: skin?.tall ?? 0
                Layout.bottomMargin: Ui.sp(40) + tools.height
                part: "Album"
                control: statsView
            }

            GridLayout {
                id: tiles
                // a theme's slanted panels leave their words less room
                readonly property real least: Math.max(Ui.sp(180), Ui.sp(130) + 2 * finished.pad)
                readonly property int fit: Math.floor((width + columnSpacing) / (least + columnSpacing))
                Layout.fillWidth: true
                columns: fit >= 5 ? 5 : Math.max(1, Math.min(fit, 3))
                columnSpacing: Ui.sp(Theme.look.statistics.gap)
                rowSpacing: Ui.sp(16)
                Tile {
                    main: true
                    label: qsTr("Time watched")
                    value: Ui.spanText(statsView.watched)
                    detail: qsTr("Episode time %1").arg(Ui.spanText(statsView.stats.content ?? 0))
                    tip: qsTr("Real time while a video played; episode time grows faster at higher speeds")
                }
                Tile {
                    id: finished
                    label: qsTr("Episodes finished")
                    value: statsView.count(statsView.stats.finished ?? 0)
                    detail: [(statsView.stats.started ?? 0) === 0 ? ""
                             : statsView.stats.started === 1 ? qsTr("1 show started")
                             : qsTr("%1 shows started").arg(statsView.count(statsView.stats.started)),
                             (statsView.stats.completed ?? 0) === 0 ? ""
                             : qsTr("%1 completed").arg(statsView.count(statsView.stats.completed))]
                            .filter(part => part !== "").join(" · ")
                    tip: qsTr("Played past the watched mark")
                }
                Tile {
                    label: qsTr("Streak")
                    value: (statsView.stats.streak ?? 0) === 1 ? qsTr("1 day") : qsTr("%1 days").arg(statsView.stats.streak ?? 0)
                    detail: qsTr("Best ever %1").arg((statsView.stats.bestStreak ?? 0) === 1 ? qsTr("1 day")
                                                     : qsTr("%1 days").arg(statsView.stats.bestStreak ?? 0))
                    tip: qsTr("Days in a row with 10 minutes or more")
                }
                Tile {
                    label: qsTr("Daily average")
                    value: Ui.spanText(statsView.watched / statsView.periodDays)
                    tip: qsTr("Over every day of the period, played or not")
                    detail: statsView.periodDays === 1 ? qsTr("Played today")
                            : qsTr("Played on %1 of %2 days").arg(statsView.stats.activeDays ?? 0).arg(statsView.periodDays)
                }
                Tile {
                    readonly property real bySpeed: Math.max(0, (statsView.stats.content ?? 0) - statsView.watched)
                    function whole(seconds) { return Ui.spanText(seconds).replace(/ /g, "\u00a0") }
                    Layout.columnSpan: tiles.columns === 2 ? 2 : 1
                    label: qsTr("Time saved")
                    value: Ui.spanText(bySpeed + (statsView.stats.skipped ?? 0))
                    detail: qsTr("Speed %1 · skips %2").arg(whole(bySpeed)).arg(whole(statsView.stats.skipped ?? 0))
                    tip: qsTr("Watching faster than 1× and skipping openings and endings")
                }
            }

            Columns {
                visible: statsView.days !== 365
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(28)
                implicitHeight: Ui.sp(Theme.look.statistics.chart)
                name: statsView.days === 0 ? qsTr("Time watched per month") : qsTr("Time watched per day")
                values: statsView.series.map(entry => entry.seconds)
                tips: statsView.series.map(entry => entry.tip)
                labels: statsView.series.map((entry, i) => statsView.days === 0
                    ? (i === 0 && entry.date.getMonth() < 10 || entry.date.getMonth() === 0 ? Ui.dateText(entry.date, "monthShort")
                       : statsView.series.length <= 18 ? Qt.locale().toString(entry.date, "MMM") : "")
                    : statsView.days === 7 ? Qt.locale().dayName(entry.date.getDay(), Locale.ShortFormat)
                    : (i % 5 === 0 || i === statsView.series.length - 1) ? Ui.dateText(entry.date, "day") : "")
            }
            Heatmap {
                visible: statsView.days === 365
                Layout.fillWidth: true
                Layout.topMargin: Ui.sp(20)
                cells: statsView.heat
            }

            GridLayout {
                id: panels
                Layout.fillWidth: true
                columns: content.width >= Ui.sp(820) ? 2 : 1
                columnSpacing: Ui.sp(34)
                rowSpacing: 0

                Panel {
                    Layout.preferredWidth: Ui.sp(140)
                    title: qsTr("Top shows")
                    Meters {
                        Layout.fillWidth: true
                        covers: true
                        rows: (statsView.stats.shows ?? []).map(show => ({
                            cover: App.library.savedEntry(show.link).cover,
                            link: show.link, provider: show.provider,
                            name: show.title !== "" ? show.title
                                  : show.link === "videos" ? qsTr("Videos") : statsView.lastPart(show.link),
                            value: show.seconds,
                            figure: show.finished > 0 ? Ui.spanText(show.seconds) + " · "
                                    + (show.finished === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(show.finished))
                                    : Ui.spanText(show.seconds)
                        }))
                    }
                }
                Panel {
                    id: typePanel
                    title: qsTr("By type")
                    Meters {
                        Layout.fillWidth: true
                        rows: (statsView.stats.types ?? []).map(type => ({
                            name: statsView.typeName(type.type), value: type.seconds, figure: Ui.spanText(type.seconds)
                        }))
                    }
                }
                Panel {
                    id: hourPanel
                    title: qsTr("By hour")
                    readonly property var averages: (statsView.stats.hours ?? []).map(seconds => seconds / statsView.periodDays)
                    readonly property bool halves: /a/i.test(Settings.clockForm)
                    function clock(hour) { return Ui.clockText(new Date(2000, 0, 1, hour, 0)) }
                    Columns {
                        Layout.fillWidth: true
                        name: qsTr("By hour")
                        values: hourPanel.averages
                        labels: hourPanel.averages.map((seconds, hour) => hour % 6 !== 0 ? "" : hourPanel.halves ? Qt.locale().toString(new Date(2000, 0, 1, hour, 0), "h AP") : String(hour))
                        tips: hourPanel.averages.map((seconds, hour) => qsTr("%1 to %2").arg(hourPanel.clock(hour)).arg(hourPanel.clock(hour + 1)) + " · "
                                                                        + qsTr("%1 a day").arg(Ui.spanText(seconds)))
                    }
                }
                Panel {
                    id: weekdayPanel
                    title: qsTr("By weekday")
                    readonly property var order: [0, 1, 2, 3, 4, 5, 6].map(i => (i + Qt.locale().firstDayOfWeek) % 7)
                    readonly property var counts: statsView.weekdayCounts()
                    readonly property var averages: weekdayPanel.order.map(day => ((statsView.stats.weekdays ?? [])[day] ?? 0)
                                                                                  / Math.max(1, weekdayPanel.counts[day]))
                    Columns {
                        Layout.fillWidth: true
                        name: qsTr("By weekday")
                        values: weekdayPanel.averages
                        labels: weekdayPanel.order.map(day => Qt.locale().dayName(day, Locale.ShortFormat))
                        tips: weekdayPanel.order.map((day, i) => Qt.locale().dayName(day, Locale.LongFormat) + " · "
                                                               + qsTr("%1 a day").arg(Ui.spanText(weekdayPanel.averages[i])))
                    }
                }
                Panel {
                    title: qsTr("By source")
                    Meters {
                        Layout.fillWidth: true
                        rows: (statsView.stats.sources ?? []).map(source => ({
                            name: source.provider !== "" ? source.provider
                                  : source.local ? qsTr("Local files") : qsTr("Other"),
                            value: source.seconds, figure: Ui.spanText(source.seconds)
                        }))
                    }
                }
            }
        }
        Loader {
            x: content.x + panels.x + typePanel.x
            y: content.y + panels.y + typePanel.y + typePanel.height
            width: typePanel.width
            height: hourPanel.y - typePanel.y - typePanel.height
            active: Theme.look.statistics.paired && panels.columns === 2
            sourceComponent: Skinned { part: "Spare"; control: typePanel }
        }
    }

    component Tile: Item {
        id: tile
        // the first of them, which some themes set larger
        property bool main: false
        property string label
        property string value
        property string detail
        property string tip
        readonly property real pad: frame.skin?.inset ?? 0
        readonly property real head: frame.skin?.foot ?? 0
        readonly property int across: Theme.look.statistics.centred ? Text.AlignHCenter : Text.AlignLeft
        readonly property int figure: main ? Theme.look.statistics.mainFigure : Theme.look.statistics.figure
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: Ui.sp(180 * (main ? Theme.look.statistics.first : 1))
        implicitHeight: words.implicitHeight + 2 * head
        Accessible.role: Accessible.StaticText
        Accessible.name: Ui.labelled(label, value) + (detail !== "" ? ", " + detail : "")
        transform: Translate { y: -(frame.skin?.sink ?? 0) }
        Skinned { id: frame; anchors.fill: parent; part: "Figure"; control: tile }
        // from the top, so a row of them keeps its numbers in line when one detail wraps
        Column {
            id: words
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: tile.pad; rightMargin: tile.pad; topMargin: tile.head }
            spacing: Ui.sp(1)
            // a long duration in a wordy language shrinks rather than lose its minutes
            Text {
                width: parent.width
                text: tile.value
                horizontalAlignment: tile.across
                color: frame.skin?.ink ?? Theme.textPrimary
                font.pixelSize: Ui.tp(tile.figure)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Ui.tp(Theme.bodySize)
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: tile.label
                horizontalAlignment: tile.across
                color: frame.skin?.ink ?? Theme.textPrimary
                font.pixelSize: Ui.tp(Theme.captionSize)
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text !== ""
                text: tile.detail
                horizontalAlignment: tile.across
                color: frame.skin?.ink ?? Theme.textPrimary
                opacity: 0.75
                font.pixelSize: Ui.tp(Theme.captionSize)
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        HoverHandler { id: tileHover }
        Tip {
            visible: tileHover.hovered && tile.tip !== ""
            text: tile.tip
        }
    }

    component Panel: ColumnLayout {
        id: panel
        property string title
        default property alias content: panelColumn.data
        Layout.fillWidth: true
        Layout.preferredWidth: Ui.sp(100)
        Layout.alignment: Qt.AlignTop
        spacing: Ui.sp(10)
        Heading { Layout.fillWidth: true; Layout.topMargin: Ui.sp(24); text: panel.title }
        ColumnLayout { id: panelColumn; Layout.fillWidth: true; spacing: Ui.sp(10) }
    }

    component Meters: ColumnLayout {
        id: meters
        property var rows: []
        readonly property bool drawn: Theme.look.statistics.ranks
        readonly property Measures.OfStatistics cut: Theme.look.statistics
        property bool covers: false
        function opens(row): bool { return !!row?.link && Ui.hasDetails(row.provider) }
        function open(row) { if (opens(row)) App.openShowInfo(row.link, row.provider, row.name) }
        readonly property real peak: rows.reduce((most, row) => Math.max(most, row.value), 0)
        // one width for every figure, so all the bars share one scale
        readonly property real figureWidth: { void figureMetrics.font.pixelSize; return Math.ceil(rows.reduce(
            (widest, row) => Math.max(widest, figureMetrics.advanceWidth(row.figure)), 0)) + 2 }
        spacing: 0
        FontMetrics { id: figureMetrics; font.pixelSize: Ui.tp(Theme.captionSize) }
        Text {
            visible: meters.rows.length === 0
            text: qsTr("Nothing in this period")
            color: Theme.textMuted
            font.pixelSize: Ui.tp(Theme.metadataSize)
        }
        Loader {
            Layout.fillWidth: true
            active: meters.drawn && meters.rows.length > 0
            visible: active
            sourceComponent: Skinned { part: "Ranks"; control: meters }
        }
        Repeater {
            model: meters.drawn ? [] : meters.rows
            delegate: ListRow {
                id: meter
                required property int index
                required property var modelData
                Layout.fillWidth: true
                lined: !Theme.look.plainRows && !meters.cut.paired
                implicitHeight: Ui.sp(meters.covers ? meters.cut.row : meters.cut.bareRow)
                readonly property bool opens: meters.opens(modelData)
                hovered: opens && meterHand.hovered
                keyed: activeFocus
                activeFocusOnTab: opens
                Keys.onPressed: event => {
                    if (![Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key) || event.isAutoRepeat) return
                    meters.open(modelData)
                    event.accepted = true
                }
                HoverHandler { id: meterHand; enabled: meter.opens; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: meter.opens; onTapped: meters.open(meter.modelData) }
                Accessible.role: opens ? Accessible.Button : Accessible.StaticText
                Accessible.name: modelData.name + ", " + modelData.figure
                Accessible.onPressAction: meters.open(modelData)
                RowLayout {
                    anchors.fill: parent
                    spacing: Ui.sp(13)
                    ShowItem {
                        visible: meters.covers
                        enabled: false
                        Layout.preferredWidth: Ui.sp(meters.cut.coverWide)
                        Layout.preferredHeight: Ui.sp(meters.cut.coverHigh)
                        aspectRatio: meters.cut.coverHigh / meters.cut.coverWide
                        named: false
                        showPlayAction: false
                        showAddAction: false
                        image.decodeWidth: Math.ceil(Ui.sp(meters.cut.coverWide) * Screen.devicePixelRatio)
                        showTitle: meter.modelData.name
                        showCover: meter.modelData.cover ?? ""
                    }
                    Text {
                        id: meterName
                        Layout.preferredWidth: Ui.sp(meters.covers ? 190 : 130)
                        text: meter.modelData.name
                        color: Theme.textPrimary
                        font.pixelSize: Ui.tp(Theme.bodySize)
                        elide: Text.ElideRight
                        HoverHandler { id: meterHover }
                        Loader {
                            active: meterHover.hovered && meterName.truncated
                            sourceComponent: AppToolTip { parent: meterName; text: meter.modelData.name; visible: true }
                        }
                    }
                    ProgressLine {
                        Layout.fillWidth: true
                        turn: meter.index
                        progress: meters.peak > 0 ? meter.modelData.value / meters.peak : 0
                    }
                    Text {
                        Layout.preferredWidth: meters.figureWidth
                        text: meter.modelData.figure
                        color: Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }

    component Columns: Item {
        id: chart
        property var values: []
        property var labels: []
        property var tips: []
        property string name
        property int focusIndex: -1
        property int hoverIndex: -1
        readonly property int shown: Math.min(values.length - 1, hoverIndex >= 0 ? hoverIndex : activeFocus ? focusIndex : -1)
        readonly property real most: values.reduce((most, value) => Math.max(most, value), 0)
        readonly property int best: most > 0 && values.length > 2 && values.length < 60 ? values.indexOf(most) : -1
        readonly property string bestText: Ui.spanText(most)
        readonly property real peak: most > 0 ? most * 1.02 : 3600
        // round figures up the side, three at most
        readonly property real step: [900, 1800, 3600, 7200, 10800, 14400, 21600, 28800, 43200, 86400, 172800, 432000].find(step => peak / step < 4)
                                     ?? Math.ceil(peak / 4 / 86400) * 86400
        readonly property real slot: values.length > 0 ? plot.width / values.length : 0
        readonly property int figures: Math.floor(peak / step)
        readonly property real aside: {
            void figureSize.font.pixelSize
            let widest = 0
            for (let i = 1; i <= figures; ++i) widest = Math.max(widest, figureSize.advanceWidth(Ui.spanText(i * step)))
            return Math.ceil(widest) + Ui.sp(8)
        }
        FontMetrics { id: figureSize; font.pixelSize: Ui.tp(15) }
        readonly property Item plot: (look.skin?.room ?? null) || whole
        // the bars grow in once for each period, not with every minute watched
        property real grown: 1
        property int grownFor: -1
        NumberAnimation { id: growing; target: chart; property: "grown"; from: 0; to: 1; duration: Theme.dur(250); easing.type: Easing.OutCubic }
        onValuesChanged: {
            if (!visible || grownFor === statsView.days || values.length === 0) return
            grownFor = statsView.days
            growing.restart()
        }
        onVisibleChanged: if (visible) growing.restart()
        function share(index) { return Math.min(1, (values[index] ?? 0) / peak) * grown }

        implicitHeight: Ui.sp(Theme.look.statistics.chart * 0.72)
        activeFocusOnTab: values.length > 0
        Accessible.role: Accessible.List
        Accessible.name: shown >= 0 ? tips[shown] : name
        Keys.onLeftPressed: focusIndex = Math.max(0, focusIndex - 1)
        Keys.onRightPressed: focusIndex = Math.min(values.length - 1, focusIndex + 1)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Home) focusIndex = 0
            else if (event.key === Qt.Key_End) focusIndex = values.length - 1
            else return
            event.accepted = true
        }
        onActiveFocusChanged: if (activeFocus && (focusIndex < 0 || focusIndex >= values.length)) focusIndex = values.length - 1
        FocusRing { shown: chart.activeFocus }

        Item { id: whole; anchors { fill: parent; leftMargin: chart.aside; topMargin: Ui.sp(30); bottomMargin: Ui.sp(22) } }
        Skinned { id: look; anchors.fill: parent; part: "Chart"; control: chart }

        Repeater {
            model: chart.figures
            delegate: Text {
                required property int index
                x: chart.plot.x - width - Ui.sp(6)
                y: chart.plot.y + chart.plot.height * (1 - (index + 1) * chart.step / chart.peak) - height / 2
                text: Ui.spanText((index + 1) * chart.step)
                color: look.skin?.ink ?? Theme.textMuted
                font.pixelSize: Ui.tp(15)
            }
        }
        Repeater {
            model: chart.labels.length
            delegate: Text {
                required property int index
                visible: text !== ""
                text: chart.labels[index] ?? ""
                x: Math.max(0, Math.min(chart.width - width, chart.plot.x + (index + 0.5) * chart.slot - width / 2))
                y: chart.plot.y + chart.plot.height + (look.skin?.foot ?? Ui.sp(4))
                color: look.skin?.ink ?? Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
        }
        Repeater {
            model: chart.values.length
            delegate: Item {
                id: slotItem
                required property int index
                x: chart.plot.x + index * chart.slot
                y: chart.plot.y
                width: chart.slot
                height: chart.plot.height
                HoverHandler {
                    onHoveredChanged: {
                        if (hovered) chart.hoverIndex = slotItem.index
                        else if (chart.hoverIndex === slotItem.index) chart.hoverIndex = -1
                    }
                }
            }
        }
        AppToolTip {
            visible: chart.shown >= 0
            text: chart.tips[chart.shown] ?? ""
            x: Math.max(0, Math.min(chart.width - width, chart.plot.x + (chart.shown + 0.5) * chart.slot - width / 2))
            y: chart.plot.y + chart.plot.height * (1 - chart.share(Math.max(0, chart.shown))) - height - Ui.sp(18)
        }
    }

    component Heatmap: Item {
        id: heatmap
        property var cells: []
        property int focusIndex: -1
        property int hoverIndex: -1
        readonly property int shown: Math.min(cells.length - 1, hoverIndex >= 0 ? hoverIndex : activeFocus ? focusIndex : -1)
        // the first column starts on the locale's first day of the week
        readonly property int lead: cells.length > 0 ? (cells[0].date.getDay() - Qt.locale().firstDayOfWeek + 7) % 7 : 0
        readonly property int weeks: Math.ceil((lead + cells.length) / 7)
        readonly property real labelWidth: Ui.sp(34)
        readonly property real monthRow: Math.ceil(monthMetrics.height) + 2
        FontMetrics { id: monthMetrics; font.pixelSize: Ui.tp(Theme.captionSize) }
        readonly property real cell: weeks > 0 ? Math.max(4, Math.min(Ui.sp(14), (width - labelWidth) / weeks - 2)) : 0
        readonly property real inset: Math.max(0, (width - labelWidth - weeks * (cell + 2)) / 2)
        readonly property var bins: [0, 1, 900, 1800, 3600]
        function binOf(seconds) {
            let bin = 0
            for (let i = 1; i < bins.length; ++i) if (seconds >= bins[i]) bin = i
            return bin
        }
        function shade(bin) { return bin === 0 ? Theme.pal.raised : Qt.alpha(Theme.accent, [0, 0.3, 0.5, 0.75, 1][bin]) }
        implicitHeight: monthRow + 7 * (cell + 2) + Ui.sp(30)
        activeFocusOnTab: cells.length > 0
        Accessible.role: Accessible.List
        Accessible.name: shown >= 0 ? cells[shown].tip : qsTr("Time watched per day")
        Keys.onLeftPressed: focusIndex = Math.max(0, focusIndex - 7)
        Keys.onRightPressed: focusIndex = Math.min(cells.length - 1, focusIndex + 7)
        Keys.onUpPressed: focusIndex = Math.max(0, focusIndex - 1)
        Keys.onDownPressed: focusIndex = Math.min(cells.length - 1, focusIndex + 1)
        onActiveFocusChanged: if (activeFocus && (focusIndex < 0 || focusIndex >= cells.length)) focusIndex = cells.length - 1
        FocusRing { shown: heatmap.activeFocus; radius: 8 }

        Repeater {
            model: heatmap.weeks
            delegate: Text {
                required property int index
                readonly property int first: Math.max(0, index * 7 - heatmap.lead)
                visible: index > 0 && first < heatmap.cells.length && heatmap.cells[first].date.getDate() <= 7
                         && heatmap.cells[first].date.getDate() > 0
                text: visible ? Qt.locale().toString(heatmap.cells[first].date, "MMM") : ""
                x: heatmap.inset + heatmap.labelWidth + index * (heatmap.cell + 2)
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
        }
        Repeater {
            model: [1, 3, 5]
            delegate: Text {
                required property int modelData
                x: heatmap.inset
                y: heatmap.monthRow + modelData * (heatmap.cell + 2) + (heatmap.cell - height) / 2
                text: Qt.locale().dayName((modelData + Qt.locale().firstDayOfWeek) % 7, Locale.ShortFormat)
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
            }
        }
        Repeater {
            model: heatmap.cells.length
            delegate: Rectangle {
                id: day
                required property int index
                readonly property int place: heatmap.lead + index
                x: heatmap.inset + heatmap.labelWidth + Math.floor(place / 7) * (heatmap.cell + 2)
                y: heatmap.monthRow + place % 7 * (heatmap.cell + 2)
                width: heatmap.cell
                height: heatmap.cell
                color: heatmap.shade(heatmap.binOf(heatmap.cells[index].seconds))
                border.width: heatmap.shown === index ? 2 : 0
                border.color: Theme.textPrimary
                HoverHandler {
                    onHoveredChanged: {
                        if (hovered) heatmap.hoverIndex = day.index
                        else if (heatmap.hoverIndex === day.index) heatmap.hoverIndex = -1
                    }
                }
            }
        }
        Row {
            anchors { right: parent.right; bottom: parent.bottom }
            spacing: 4
            Text {
                text: Ui.spanText(0)
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
                anchors.verticalCenter: parent.verticalCenter
            }
            Repeater {
                model: 5
                delegate: Rectangle {
                    required property int index
                    width: Ui.sp(12)
                    height: Ui.sp(12)
                    color: heatmap.shade(index)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Text {
                text: qsTr("%1 or more").arg(Ui.spanText(3600))
                color: Theme.textMuted
                font.pixelSize: Ui.tp(Theme.captionSize)
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        AppToolTip {
            visible: heatmap.shown >= 0
            readonly property int place: heatmap.lead + Math.max(0, heatmap.shown)
            text: heatmap.shown >= 0 ? heatmap.cells[heatmap.shown].tip : ""
            x: Math.max(0, Math.min(heatmap.width - width, heatmap.inset + heatmap.labelWidth + Math.floor(place / 7) * (heatmap.cell + 2) - width / 2))
            y: heatmap.monthRow + place % 7 * (heatmap.cell + 2) - height - 6
        }
    }
}
