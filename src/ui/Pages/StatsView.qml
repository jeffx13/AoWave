pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

// time counts only while a video plays, so a pause, buffering or a seek adds nothing
FocusScope {
    id: statsView

    property int days: 7
    property var stats: ({})
    readonly property real watched: stats.seconds ?? 0
    // every day of the period since counting began, played or not
    readonly property int periodDays: Math.max(1, stats.periodDays ?? 1)
    readonly property bool empty: watched <= 0 && (stats.finished ?? 0) <= 0

    function refresh() { stats = App.library.watchStats(days) }
    // past midnight the new day gets its bar
    readonly property string today: new Date(Ui.now).toDateString()
    onTodayChanged: if (visible) refresh()
    function setDays(value) {
        days = value
        App.settings.setValue("stats/days", value)
        refresh()
    }
    function clearStats() {
        const rows = App.library.clearWatchTime()
        if (rows.length > 0) Ui.offerUndo(qsTr("Stats cleared."), () => App.library.restoreRows("watch_time", rows))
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
    // the last n days, oldest first, with the days nothing played
    function lastDays(n) {
        const found = byDay(), out = []
        const today = new Date(Ui.now)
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
        const today = new Date(Ui.now), first = dayOf(stats.since || isoDay(today)), totals = {}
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
        switch (type) {
        case -1: return qsTr("Local files")
        case 1: return qsTr("Anime")
        case 2: return qsTr("Movies")
        case 3: return qsTr("TV series")
        case 4: return qsTr("Variety shows")
        case 5: return qsTr("Documentaries")
        case 6: return qsTr("Videos")
        }
        return qsTr("Other")
    }
    function lastPart(link) { return String(link).replace(/[\\/]+$/, "").split(/[\\/]/).pop() }
    // how often the period holds each weekday, 0 being Sunday, since 30 days hold two of them five times
    function weekdayCounts() {
        const counts = [0, 0, 0, 0, 0, 0, 0], today = new Date(Ui.now)
        // no earlier than the day counting began, as the totals are
        const since = dayOf(stats.since || isoDay(today))
        const start = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1 - days)
        let at = days > 0 && start > since ? start : since
        for (; at <= today; at = new Date(at.getFullYear(), at.getMonth(), at.getDate() + 1)) ++counts[at.getDay()]
        return counts
    }

    readonly property var series: days === 0 ? months() : days === 365 ? [] : lastDays(days)
    readonly property var heat: days === 365 ? lastDays(365) : []

    ColumnLayout {
        id: filterRow
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Segmented {
                parts: [{ key: "7", label: qsTr("7 days") }, { key: "30", label: qsTr("30 days") },
                        { key: "365", label: qsTr("12 months") }, { key: "0", label: qsTr("All time") }]
                current: String(statsView.days)
                onPicked: key => statsView.setDays(Number(key))
            }
            Item { Layout.fillWidth: true }
            Text {
                text: (statsView.stats.since ?? "") !== ""
                      ? qsTr("Time counted since %1").arg(Ui.dateText(statsView.dayOf(statsView.stats.since), "dayLongYear"))
                      : qsTr("Time counts while a video plays")
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.captionSize)
            }
        }
    }

    EmptyState {
        visible: statsView.empty
        anchors { horizontalCenter: parent.horizontalCenter; top: filterRow.bottom; topMargin: 48 }
        icon: "chart-column"
        title: statsView.days === 0 ? qsTr("Nothing watched yet") : qsTr("Nothing watched in this period")
        hint: statsView.days === 0 ? qsTr("Time counts while a video plays.") : ""
        actionText: statsView.days === 0 ? "" : qsTr("Show all time")
        onActionTriggered: statsView.setDays(0)
    }

    Flickable {
        id: flick
        visible: !statsView.empty
        anchors { left: parent.left; right: parent.right; top: filterRow.bottom; bottom: parent.bottom; topMargin: 12 }
        contentHeight: content.implicitHeight + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: AppScrollBar {}

        ColumnLayout {
            id: content
            width: flick.width - Ui.sp(Theme.scrollbarGutter)
            spacing: 12

            GridLayout {
                // five in a row when they fit, else rows of three, so no tile sits alone
                readonly property int fit: Math.floor((width + columnSpacing) / (Ui.sp(180) + columnSpacing))
                Layout.fillWidth: true
                columns: fit >= 5 ? 5 : Math.max(1, Math.min(fit, 3))
                columnSpacing: 12
                rowSpacing: 12
                Tile {
                    label: qsTr("Time watched")
                    value: Ui.spanText(statsView.watched)
                    detail: qsTr("Episode time %1").arg(Ui.spanText(statsView.stats.content ?? 0))
                    tip: qsTr("Real time while a video played; episode time grows faster at higher speeds")
                }
                Tile {
                    label: qsTr("Episodes finished")
                    value: statsView.count(statsView.stats.finished ?? 0)
                    detail: ((statsView.stats.started ?? 0) === 1 ? qsTr("1 show started · %1 completed")
                             : qsTr("%1 shows started · %2 completed").arg(statsView.count(statsView.stats.started ?? 0)))
                            .arg(statsView.count(statsView.stats.completed ?? 0))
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
                    label: qsTr("Time saved")
                    value: Ui.spanText(bySpeed + (statsView.stats.skipped ?? 0))
                    detail: qsTr("Speed %1 · skips %2").arg(Ui.spanText(bySpeed)).arg(Ui.spanText(statsView.stats.skipped ?? 0))
                    tip: qsTr("Watching faster than 1× and skipping openings and endings")
                }
            }

            Card {
                Layout.fillWidth: true
                implicitHeight: dailyColumn.implicitHeight + 28
                ColumnLayout {
                    id: dailyColumn
                    anchors { fill: parent; margins: 14 }
                    spacing: 10
                    SectionTitle {
                        text: statsView.days === 0 ? qsTr("Time watched per month") : qsTr("Time watched per day")
                    }
                    Columns {
                        visible: statsView.days !== 365
                        Layout.fillWidth: true
                        name: statsView.days === 0 ? qsTr("Time watched per month") : qsTr("Time watched per day")
                        values: statsView.series.map(entry => entry.seconds)
                        tips: statsView.series.map(entry => entry.tip)
                        labels: statsView.series.map((entry, i) => statsView.days === 0
                            ? (i === 0 || entry.date.getMonth() === 0 ? Ui.dateText(entry.date, "monthShort")
                               : statsView.series.length <= 18 ? Qt.locale().toString(entry.date, "MMM") : "")
                            : statsView.days === 7 ? Qt.locale().dayName(entry.date.getDay(), Locale.ShortFormat)
                            : (i % 5 === 0 || i === statsView.series.length - 1) ? Ui.dateText(entry.date, "day") : "")
                    }
                    Heatmap {
                        visible: statsView.days === 365
                        Layout.fillWidth: true
                        cells: statsView.heat
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: content.width >= Ui.sp(820) ? 2 : 1
                columnSpacing: 12
                rowSpacing: 12

                Panel {
                    title: qsTr("Top shows")
                    Meters {
                        Layout.fillWidth: true
                        rows: (statsView.stats.shows ?? []).map(show => ({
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
                    title: qsTr("By type")
                    Meters {
                        Layout.fillWidth: true
                        rows: (statsView.stats.types ?? []).map(type => ({
                            name: statsView.typeName(type.type), value: type.seconds, figure: Ui.spanText(type.seconds)
                        }))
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
                Panel {
                    id: hourPanel
                    title: qsTr("By hour")
                    readonly property var averages: (statsView.stats.hours ?? []).map(seconds => seconds / statsView.periodDays)
                    Columns {
                        Layout.fillWidth: true
                        implicitHeight: Ui.sp(130)
                        name: qsTr("By hour")
                        values: hourPanel.averages
                        labels: hourPanel.averages.map((seconds, hour) => hour % 6 === 0 ? String(hour) : "")
                        tips: hourPanel.averages.map((seconds, hour) => qsTr("%1:00 to %2:00").arg(hour).arg(hour + 1) + " · "
                                                                        + qsTr("%1 a day").arg(Ui.spanText(seconds)))
                    }
                }
                Panel {
                    id: weekdayPanel
                    title: qsTr("By weekday")
                    // the locale's week, which starts on Monday or Sunday
                    readonly property var order: [0, 1, 2, 3, 4, 5, 6].map(i => (i + Qt.locale().firstDayOfWeek) % 7)
                    readonly property var counts: statsView.weekdayCounts()
                    readonly property var averages: weekdayPanel.order.map(day => ((statsView.stats.weekdays ?? [])[day] ?? 0)
                                                                                  / Math.max(1, weekdayPanel.counts[day]))
                    Columns {
                        Layout.fillWidth: true
                        implicitHeight: Ui.sp(130)
                        name: qsTr("By weekday")
                        values: weekdayPanel.averages
                        labels: weekdayPanel.order.map(day => Qt.locale().dayName(day, Locale.ShortFormat))
                        tips: weekdayPanel.order.map((day, i) => Qt.locale().dayName(day, Locale.LongFormat) + " · "
                                                               + qsTr("%1 a day").arg(Ui.spanText(weekdayPanel.averages[i])))
                    }
                }
            }
        }
    }

    component SectionTitle: Text {
        color: Theme.textPrimary
        font.pixelSize: Ui.sp(Theme.bodySize)
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }

    component Tile: Card {
        id: tile
        property string label
        property string value
        property string detail
        property string tip
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: Ui.sp(180)
        implicitHeight: tileColumn.implicitHeight + 28
        Accessible.role: Accessible.StaticText
        Accessible.name: Ui.labelled(label, value) + ", " + detail
        ColumnLayout {
            id: tileColumn
            anchors { fill: parent; margins: 14 }
            spacing: 4
            Text {
                text: tile.label
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.captionSize)
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            // a long duration in a wordy language shrinks rather than lose its minutes
            Text {
                text: tile.value
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.headingSize)
                font.weight: Font.DemiBold
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Ui.sp(Theme.bodySize)
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Text {
                text: tile.detail
                color: Theme.textSecondary
                font.pixelSize: Ui.sp(Theme.captionSize)
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        HoverHandler { id: tileHover }
        AppToolTip {
            visible: tileHover.hovered && tile.tip !== ""
            text: tile.tip
        }
    }

    component Panel: Card {
        id: panel
        property string title
        default property alias content: panelColumn.data
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        implicitHeight: panelColumn.implicitHeight + 28
        ColumnLayout {
            id: panelColumn
            anchors { fill: parent; margins: 14 }
            spacing: 10
            SectionTitle { text: panel.title }
        }
    }

    // ranked bars on one baseline, one hue; the figure beside each says its value
    component Meters: ColumnLayout {
        id: meters
        property var rows: []
        readonly property real peak: rows.reduce((most, row) => Math.max(most, row.value), 0)
        // one width for every figure, so all the bars share one scale
        readonly property real figureWidth: Math.ceil(rows.reduce(
            (widest, row) => Math.max(widest, figureMetrics.advanceWidth(row.figure)), 0)) + 2
        spacing: Ui.sp(8)
        FontMetrics {
            id: figureMetrics
            font.pixelSize: Ui.sp(Theme.compactSize)
            font.features: { "tnum": 1 }
        }
        Text {
            visible: meters.rows.length === 0
            text: qsTr("Nothing in this period")
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.compactSize)
        }
        Repeater {
            model: meters.rows
            delegate: RowLayout {
                id: meter
                required property var modelData
                Layout.fillWidth: true
                spacing: 10
                Accessible.role: Accessible.StaticText
                Accessible.name: modelData.name + ", " + modelData.figure
                Text {
                    id: meterName
                    text: meter.modelData.name
                    color: Theme.textPrimary
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    elide: Text.ElideRight
                    Layout.preferredWidth: Ui.sp(170)
                    HoverHandler { id: meterHover }
                    Loader {
                        active: meterHover.hovered && meterName.truncated
                        sourceComponent: AppToolTip { parent: meterName; text: meter.modelData.name; visible: true }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Ui.sp(10)
                    Rectangle {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        height: Ui.sp(10)
                        width: meters.peak > 0 ? Math.max(2, parent.width * meter.modelData.value / meters.peak) : 0
                        radius: 4
                        color: Theme.accent
                        Rectangle {
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                            width: Math.min(parent.width, 4)
                            color: Theme.accent
                        }
                    }
                }
                Text {
                    text: meter.modelData.figure
                    color: Theme.textSecondary
                    font.pixelSize: Ui.sp(Theme.compactSize)
                    font.features: { "tnum": 1 }
                    horizontalAlignment: Text.AlignRight
                    Layout.preferredWidth: meters.figureWidth
                }
            }
        }
    }

    // one bar per slot from a shared baseline; the hovered or focused bar's value shows above it
    component Columns: Item {
        id: chart
        property var values: []
        property var labels: []
        property var tips: []
        property string name
        property int focusIndex: -1
        property int hoverIndex: -1
        readonly property int shown: hoverIndex >= 0 ? hoverIndex : activeFocus ? focusIndex : -1
        readonly property real most: values.reduce((most, value) => Math.max(most, value), 0)
        // a round ceiling: 15 or 30 minutes, then whole hours
        readonly property real peak: most <= 0 ? 3600
            : [900, 1800, 3600, 7200, 10800, 14400, 21600, 28800, 43200, 86400].find(step => step >= most)
              ?? Math.ceil(most / 86400) * 86400
        readonly property real slot: values.length > 0 ? plot.width / values.length : 0
        implicitHeight: Ui.sp(180)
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
        FocusRing { shown: chart.activeFocus; radius: 8 }

        Text {
            id: topLabel
            text: Ui.spanText(chart.peak)
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.captionSize)
            font.features: { "tnum": 1 }
        }
        Item {
            id: plot
            anchors { left: parent.left; right: parent.right; top: topLabel.bottom; topMargin: 4; bottom: axis.top; bottomMargin: 4 }
            Rectangle { width: parent.width; height: 1; color: Theme.border }
            Rectangle { width: parent.width; height: 1; anchors.bottom: parent.bottom; color: Theme.borderStrong }
            Repeater {
                model: chart.values.length
                delegate: Item {
                    id: slotItem
                    required property int index
                    readonly property real value: chart.values[index] ?? 0
                    readonly property bool lit: chart.shown === index
                    x: index * chart.slot
                    width: chart.slot
                    height: plot.height
                    Rectangle {
                        id: bar
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                        width: Math.max(2, Math.min(Ui.sp(24), chart.slot * 0.7))
                        height: slotItem.value > 0 ? Math.max(2, (parent.height - 1) * slotItem.value / chart.peak) : 0
                        radius: Math.min(4, width / 2)
                        color: slotItem.lit ? Theme.accentLight : Theme.accent
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: Math.min(parent.height, 4)
                            color: bar.color
                        }
                    }
                    HoverHandler {
                        onHoveredChanged: {
                            if (hovered) chart.hoverIndex = slotItem.index
                            else if (chart.hoverIndex === slotItem.index) chart.hoverIndex = -1
                        }
                    }
                }
            }
        }
        Item {
            id: axis
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Ui.sp(18)
            Repeater {
                model: chart.labels.length
                delegate: Text {
                    required property int index
                    visible: (chart.labels[index] ?? "") !== ""
                    text: chart.labels[index] ?? ""
                    x: Math.max(0, Math.min(chart.width - width, (index + 0.5) * chart.slot - width / 2))
                    color: Theme.textMuted
                    font.pixelSize: Ui.sp(Theme.captionSize)
                }
            }
        }
        AppToolTip {
            visible: chart.shown >= 0
            text: chart.tips[chart.shown] ?? ""
            x: Math.max(0, Math.min(chart.width - width, (chart.shown + 0.5) * chart.slot - width / 2))
            y: -height - 6
        }
    }

    // a year of days, a column per week; the darker, the more was watched
    component Heatmap: Item {
        id: heatmap
        property var cells: []
        property int focusIndex: -1
        property int hoverIndex: -1
        readonly property int shown: hoverIndex >= 0 ? hoverIndex : activeFocus ? focusIndex : -1
        // the first column starts on the locale's first day of the week
        readonly property int lead: cells.length > 0 ? (cells[0].date.getDay() - Qt.locale().firstDayOfWeek + 7) % 7 : 0
        readonly property int weeks: Math.ceil((lead + cells.length) / 7)
        readonly property real labelWidth: Ui.sp(34)
        readonly property real cell: weeks > 0 ? Math.max(4, Math.min(Ui.sp(14), (width - labelWidth) / weeks - 2)) : 0
        // a few weeks at the largest cells sit in the middle rather than at the left
        readonly property real inset: Math.max(0, (width - labelWidth - weeks * (cell + 2)) / 2)
        readonly property var bins: [0, 1, 900, 1800, 3600]
        function binOf(seconds) {
            let bin = 0
            for (let i = 1; i < bins.length; ++i) if (seconds >= bins[i]) bin = i
            return bin
        }
        function shade(bin) { return bin === 0 ? Theme.surfaceAlt : Qt.alpha(Theme.accent, [0, 0.3, 0.5, 0.75, 1][bin]) }
        implicitHeight: Ui.sp(18) + 7 * (cell + 2) + Ui.sp(30)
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
                // a month's name over the week its first day falls in
                visible: index > 0 && first < heatmap.cells.length && heatmap.cells[first].date.getDate() <= 7
                         && heatmap.cells[first].date.getDate() > 0
                text: visible ? Qt.locale().toString(heatmap.cells[first].date, "MMM") : ""
                x: heatmap.inset + heatmap.labelWidth + index * (heatmap.cell + 2)
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.captionSize)
            }
        }
        Repeater {
            model: [1, 3, 5]
            delegate: Text {
                required property int modelData
                x: heatmap.inset
                y: Ui.sp(18) + modelData * (heatmap.cell + 2) + (heatmap.cell - height) / 2
                text: Qt.locale().dayName((modelData + Qt.locale().firstDayOfWeek) % 7, Locale.ShortFormat)
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.captionSize)
            }
        }
        Repeater {
            model: heatmap.cells.length
            delegate: Rectangle {
                id: day
                required property int index
                readonly property int place: heatmap.lead + index
                x: heatmap.inset + heatmap.labelWidth + Math.floor(place / 7) * (heatmap.cell + 2)
                y: Ui.sp(18) + place % 7 * (heatmap.cell + 2)
                width: heatmap.cell
                height: heatmap.cell
                radius: Math.min(3, heatmap.cell / 3)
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
                font.pixelSize: Ui.sp(Theme.captionSize)
                anchors.verticalCenter: parent.verticalCenter
            }
            Repeater {
                model: 5
                delegate: Rectangle {
                    required property int index
                    width: Ui.sp(12)
                    height: Ui.sp(12)
                    radius: 3
                    color: heatmap.shade(index)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Text {
                text: qsTr("%1 or more").arg(Ui.spanText(3600))
                color: Theme.textMuted
                font.pixelSize: Ui.sp(Theme.captionSize)
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        AppToolTip {
            visible: heatmap.shown >= 0
            readonly property int place: heatmap.lead + Math.max(0, heatmap.shown)
            text: heatmap.shown >= 0 ? heatmap.cells[heatmap.shown].tip : ""
            x: Math.max(0, Math.min(heatmap.width - width, heatmap.inset + heatmap.labelWidth + Math.floor(place / 7) * (heatmap.cell + 2) - width / 2))
            y: Ui.sp(18) + place % 7 * (heatmap.cell + 2) - height - 6
        }
    }
}
