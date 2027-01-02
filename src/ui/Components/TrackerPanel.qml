pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

GridLayout {
    id: panel

    property string showLink: ""
    property string showTitle: ""
    readonly property string searchTitle: App.trackers.searchTitle(showTitle)
    // the number of the last episode watched, counted through all seasons
    property int place: 0

    property var services: App.trackers.authenticatedNames()
    property var others: App.trackers.names().filter(name => !services.includes(name))
    signal moved()
    // a hidden tab's note is read by nobody, so a failure is then told in a toast
    Binding { target: App.links; property: "inView"; value: panel.visible ? panel.showLink : "" }
    // a new order rebuilds every section, losing typed text; returns whether it did
    function arrange() {
        const names = App.trackers.authenticatedNames(), linked = name => App.links.entry(showLink, name).valid ? 0 : 1
        const order = names.map((name, at) => ({ name, at })).sort((a, b) => linked(a.name) - linked(b.name) || a.at - b.at).map(one => one.name)
        if (order.join("\n") === services.join("\n")) return false
        services = order
        return true
    }
    // later, once the show's name has changed as well
    onShowLinkChanged: Qt.callLater(follow)
    function follow() { if (!arrange()) moved() }

    readonly property Measures.OfTrackers cut: Theme.look.trackers
    columns: width >= Ui.sp(860) ? 2 : 1
    uniformCellWidths: true
    columnSpacing: Ui.sp(cut.gap)
    rowSpacing: Ui.sp(cut.gap)

    Connections {
        target: App.trackers
        function onChanged() { if ([...App.trackers.authenticatedNames()].sort().join("\n") !== [...panel.services].sort().join("\n")) panel.arrange() }
    }

    Repeater {
        model: panel.services
        delegate: Section {}
    }
    Repeater {
        model: panel.others
        delegate: Card {
            id: offer
            required property string modelData
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            off: true
            implicitHeight: offered.implicitHeight + Ui.sp(panel.cut.headed ? 46 : 2 * panel.cut.top)
            rule: offered.y + offered.height + Ui.sp(6)
            TrackerHead {
                id: offered
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Ui.sp(panel.cut.top); leftMargin: Ui.sp(panel.cut.side); rightMargin: Ui.sp(panel.cut.side) }
                service: offer.modelData
                off: true
                says: qsTr("Not signed in")
                AppButton { secondary: true; text: qsTr("Sign in"); onClicked: Ui.root.openSettings("trackers") }
            }
        }
    }

    component TrackerHead: RowLayout {
        id: headRow
        property string service: ""
        property string says: ""
        property bool off: false
        default property alias acts: buttons.data
        spacing: Ui.sp(11)
        Picture {
            Layout.preferredWidth: Ui.sp(32)
            Layout.preferredHeight: Ui.sp(32)
            source: Ui.trackerIcon(headRow.service)
            sourceSize: Qt.size(Ui.sp(64), Ui.sp(64))
            fillMode: Image.PreserveAspectFit
            mipmap: true
            opacity: headRow.off ? panel.cut.off : 1
            Loader {
                active: panel.cut.rim > 0
                anchors { fill: parent; margins: -panel.cut.rim }
                sourceComponent: Rectangle { color: "transparent"; border { width: panel.cut.rim; color: Theme.pal.key } }
            }
        }
        Column {
            Layout.fillWidth: true
            Text { width: parent.width; text: headRow.service; elide: Text.ElideRight; color: Theme.textPrimary; font.pixelSize: Ui.tp(Theme.nameSize) }
            Text { width: parent.width; visible: text !== ""; text: headRow.says; elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Ui.tp(Theme.captionSize) }
        }
        Row { id: buttons; spacing: Ui.sp(6) }
    }
    component Caption: Text {
        color: Theme.textMuted
        font.pixelSize: Ui.tp(Theme.captionSize)
        elide: Text.ElideRight
        Layout.fillWidth: true
    }

    component SeasonLine: AbstractButton {
        id: line
        property string name: ""
        property string range: ""
        property string says: ""
        property bool now: false
        // -1 for a season, else whether what it stands for is unfolded
        property int fold: -1
        implicitHeight: Ui.sp(34)
        focusPolicy: Qt.TabFocus
        Accessible.name: [name, range, says].filter(part => part).join(", ")
        Place.pointer: Qt.PointingHandCursor
        background: Rectangle {
            color: line.checked ? Qt.alpha(Theme.pal.key, 0.14) : line.hovered ? Qt.alpha(Theme.pal.key, 0.07) : "transparent"
            Rectangle { visible: line.checked; width: Ui.sp(3); height: parent.height; color: Theme.pal.gold }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Qt.alpha(Theme.pal.key, 0.25) }
        }
        contentItem: RowLayout {
            spacing: Ui.sp(8)
            Text {
                Layout.fillWidth: true
                leftPadding: Ui.sp(line.fold < 0 ? 12 : 28)
                AppIcon {
                    visible: line.fold >= 0
                    anchors { left: parent.left; leftMargin: Ui.sp(6); verticalCenter: parent.verticalCenter }
                    name: line.fold > 0 ? "chevron-down" : "chevron-right"
                    size: Ui.sp(14)
                    color: Theme.textMuted
                }
                text: line.name
                elide: Text.ElideRight
                color: line.now ? Theme.textPrimary : Theme.textMuted
                font.pixelSize: Ui.tp(Theme.bodySize)
            }
            Caption { Layout.fillWidth: false; Layout.preferredWidth: Ui.sp(140); text: line.range }
            Caption {
                Layout.fillWidth: false
                Layout.preferredWidth: Ui.sp(160)
                Layout.rightMargin: Ui.sp(12)
                horizontalAlignment: Text.AlignRight
                text: line.says
                color: line.now ? Theme.textPrimary : Theme.textMuted
            }
        }
        Keys.onPressed: event => Ui.clickOnEnter(event, line)
        FocusRing { shown: line.visualFocus; radius: 4 }
    }

    function rangeOf(first, last) {
        return last <= 0 ? qsTr("From episode %1").arg(first) : first === last ? qsTr("Episode %1").arg(first) : qsTr("Episodes %1 to %2").arg(first).arg(last)
    }
    component SeasonRow: SeasonLine {
        // by its number, so the line keeps the focus while its season is read anew
        required property int index
        required property var of
        property int skipped: 0
        readonly property var one: of?.seasons[skipped + index] ?? ({})
        name: one.name ?? ""
        range: panel.rangeOf(one.from ?? 1, one.to ?? 0)
        says: {
            const at = (of?.features.statuses ?? []).indexOf(one.status)
            return !of || !one.read ? "" : [at >= 0 ? of.features.labels[at] : qsTr("Not on list"),
                                     one.total > 0 && at >= 0 ? qsTr("%1 of %2").arg(one.progress).arg(one.total)
                                     : one.progress > 0 ? qsTr("Episode %1").arg(one.progress) : ""].filter(part => part).join(" · ")
        }
        now: one.now ?? false
        checked: !!of && one.remoteId === of.remoteId && of.seasons.length > 1
        onClicked: of.pick(one.remoteId)
    }
    component SeasonList: Column {
        id: seasonList
        required property var of
        property bool open: false
        property bool moving: false
        readonly property int now: of.seasons.findIndex(one => one.now)
        readonly property var before: of.seasons.slice(0, Math.max(0, now))
        spacing: 0
        SeasonLine {
            width: seasonList.width
            visible: seasonList.before.length > 0
            fold: seasonList.open ? 1 : 0
            name: (seasonList.before.every(one => one.status === (seasonList.of.features.statuses ?? [])[2]) ? qsTr("%1 before, completed") : qsTr("%1 before")).arg(seasonList.before.length)
            range: visible ? panel.rangeOf(seasonList.before[0].from, seasonList.before[seasonList.before.length - 1].to) : ""
            onClicked: seasonList.open = !seasonList.open
        }
        Repeater { model: seasonList.open ? seasonList.before.length : 0; delegate: SeasonRow { width: seasonList.width; of: seasonList.of } }
        Repeater { model: seasonList.of.seasons.length - seasonList.before.length; delegate: SeasonRow { width: seasonList.width; of: seasonList.of; skipped: seasonList.before.length } }
        Caption {
            visible: seasonList.of.missing > 0
            width: parent.width
            topPadding: Ui.sp(8)
            wrapMode: Text.Wrap
            text: seasonList.of.missing === 1 ? qsTr("1 episode after these is in no entry on %1.").arg(seasonList.of.service)
                                              : qsTr("%1 episodes after these are in no entry on %2.").arg(seasonList.of.missing).arg(seasonList.of.service)
        }
        Flow {
            width: parent.width
            visible: seasonList.of.unfinished > 0
            topPadding: Ui.sp(12)
            AppButton {
                secondary: true
                compact: true
                iconName: "check"
                text: seasonList.of.unfinished === 1 ? qsTr("Mark the one before as completed") : qsTr("Mark the %1 before as completed").arg(seasonList.of.unfinished)
                onClicked: {
                    const link = panel.showLink, service = seasonList.of.service
                    enabled = false
                    Ui.offerUndo(seasonList.of.unfinished === 1 ? qsTr("Marked 1 season as completed on %1.").arg(service)
                                                                : qsTr("Marked %1 seasons as completed on %2.").arg(seasonList.of.unfinished).arg(service),
                                 () => enabled = true, () => { enabled = true; App.links.complete(link, service) })
                }
            }
        }
        Flow {
            width: parent.width
            visible: !seasonList.of.whole
            topPadding: Ui.sp(12)
            spacing: Ui.sp(8)
            AppButton { visible: !seasonList.moving; secondary: true; compact: true; iconName: "plus"; text: qsTr("Add entry"); onClicked: seasonList.of.seek(true) }
            AppButton {
                visible: !seasonList.moving
                secondary: true
                compact: true
                iconName: "pencil"
                text: qsTr("Begins at episode %1").arg(seasonList.of.season?.from ?? 1)
                onClicked: { from.value = seasonList.of.season?.from ?? 1; seasonList.moving = true; from.forceActiveFocus() }
            }
            RowLayout {
                visible: seasonList.moving
                spacing: Ui.sp(8)
                Caption { Layout.fillWidth: false; text: qsTr("Begins at episode") }
                AppSpinBox { id: from; from: 1; to: 9999; Layout.preferredWidth: Ui.sp(130) }
                AppButton {
                    compact: true
                    text: qsTr("Save")
                    onClicked: { seasonList.moving = false; App.links.setBegins(seasonList.of.service, panel.showLink, seasonList.of.remoteId, from.value) }
                }
                AppButton { compact: true; flat: true; text: qsTr("Cancel"); onClicked: seasonList.moving = false }
            }
            AppButton {
                visible: !seasonList.moving && seasonList.of.seasons.length > 1
                secondary: true
                compact: true
                iconName: "x"
                text: qsTr("Take off")
                onClicked: { const id = seasonList.of.remoteId; seasonList.of.picked = ""; App.links.remove(seasonList.of.service, panel.showLink, id) }
            }
        }
    }

    component Section: Card {
        id: sec
        rule: col.y + top_.height + Ui.sp(6)
        required property string modelData
        readonly property string service: modelData
        readonly property var features: {
            // a tracker learns its score scale from the account it signs in to
            void App.trackers.authenticatedCount
            return App.trackers.features(service)
        }
        readonly property var scoreScale: features.scale ?? ({ max: 10, decimals: 0 })
        readonly property int mult: Math.pow(10, scoreScale.decimals ?? 0)
        readonly property var statuses: (entry.film ? features.filmStatuses : features.statuses) ?? []

        property var seasons: []
        property string picked: ""
        readonly property var season: seasons.find(one => one.remoteId === picked) ?? seasons.find(one => one.now) ?? null
        readonly property string remoteId: season?.remoteId ?? ""
        readonly property bool linked: seasons.length > 0
        // one entry for all seasons, as Trakt has it
        readonly property bool whole: (entry.seasons ?? []).length > 0
        readonly property int missing: { void seasons; return App.links.missing(panel.showLink, service) }
        readonly property int unfinished: { void seasons; void panel.place; return App.links.unfinished(panel.showLink, service) }
        property bool linking: false
        property bool searching: false
        property bool adding: false
        property bool typedSearch: false
        property bool busy: false
        property var results: []
        property string query: ""
        property string asked: ""
        property string wanted: ""
        property var entry: ({ valid: false })
        property var draft: ({})
        property var untyped: ({})
        property string note: ""
        readonly property bool shown: entry.valid && !searching
        readonly property bool roomy: shown || (linked && !searching && busy)
        off: !linked && !searching
        readonly property bool typed: shown && Object.keys(draft).some(key => draft[key] !== untyped[key])
        readonly property int reached: { void panel.place; void seasons; return entry.valid ? App.links.numberIn(panel.showLink, entry, service) : 0 }
        readonly property int ahead: !entry.valid || !entry.onList || entry.status === (features.statuses ?? [])[2] || reached <= (entry.progress ?? 0) ? 0 : reached
        readonly property bool beyond: (entry.total ?? 0) > 0 && reached > entry.total

        Layout.fillWidth: true
        Layout.fillHeight: panel.cut.even && !off
        Layout.alignment: Qt.AlignTop
        implicitHeight: col.implicitHeight + Ui.sp(panel.cut.headed && col.implicitHeight <= top_.height + 1 ? 46 : 2 * panel.cut.top)

        function today() { return Qt.formatDate(new Date(), "yyyy-MM-dd") }

        function clear() {
            entry = { valid: false }; draft = {}; asked = ""
            if (!searching) { note = ""; busy = false }
        }
        function reload() {
            results = []; query = ""; searching = false; adding = false; picked = ""; wanted = ""
            list.open = list.moving = false
            clear()
            queryField.text = panel.searchTitle
            read()
        }
        function read() {
            seasons = panel.showLink === "" ? [] : App.links.rows(panel.showLink, service)
            linking = App.links.busy(panel.showLink, service)
            if (wanted !== "") {
                if (seasons.some(one => one.remoteId === wanted)) picked = asked = wanted
                else if (!linking) { wanted = ""; busy = false; note = "" }
                if (wanted !== "") return
            }
            if (!linked) clear()
            else if (remoteId !== asked) open(remoteId)
        }
        function open(id) {
            clear()
            asked = id
            busy = true
            note = qsTr("Loading…")
            App.links.load(service, panel.showLink, id)
        }
        function pick(id) {
            picked = id
            list.moving = false
            if (id !== asked) open(id)
        }
        function link(id) {
            busy = true
            note = qsTr("Loading…")
            wanted = id
            if (adding) App.links.add(service, panel.showLink, id)
            else App.links.link(service, panel.showLink, id, remoteId)
        }
        function seek(more) {
            adding = more
            searching = true
            if (results.length === 0) search(panel.searchTitle)
            queryField.forceActiveFocus()
        }
        function search(text, typed) {
            if (text.trim() === "") return
            query = text
            typedSearch = typed ?? false
            busy = true
            note = qsTr("Searching…")
            App.trackers.search(service, text)
        }
        function set(key, value) {
            const d = Object.assign({}, draft)
            d[key] = value
            const statuses = features.statuses
            // a rewatch begins anew, or nothing of it would be sent
            if (key === "status" && statuses.length > 5 && value === statuses[5] && draft.status === statuses[2])
                d.progress = 0
            if (key === "status" && d.film) d.progress = value === statuses[2] ? 1 : 0
            if (key === "progress" && features.plays && d.status !== "") d.status = statuses[value <= 0 ? 1 : d.total > 0 && value >= d.total ? 2 : 0]
            if (key === "progress" && d.total > 0 && value >= d.total && d.status !== statuses[2])
                d.status = statuses[2]
            if (d.status === statuses[2] && draft.status !== statuses[2]) {
                if (!d.finished) d.finished = today()
                if (d.total > 0) d.progress = d.total
            }
            // a start date only with the change to Watching, never with an edit of something else
            if (key === "status" && d.status === statuses[0] && draft.status !== statuses[0] && !d.started) d.started = today()
            draft = d
        }
        function addedStatus() {
            const statuses = features.statuses
            return beyond ? statuses[0] : (draft.total ?? 0) > 0 && reached >= draft.total ? statuses[2] : statuses[reached > 0 ? 0 : 1]
        }
        function save() {
            if (!entry.onList && !draft.status) set("status", addedStatus())
            const out = { remoteId: entry.remoteId, onList: true }
            for (const key in draft)
                if (draft[key] !== entry[key]) out[key] = draft[key]
            if ((draft.progress ?? 0) > (entry.progress ?? 0)) out.atLeast = true
            else if ("progress" in out) out.seen = entry.progress ?? 0
            busy = true
            note = qsTr("Saving…")
            App.trackers.pushEntry(service, panel.showLink, out)
        }

        function takeOff() {
            const title = season?.title || entry.title, change = App.links.takeOff(service, entry.remoteId)
            Ui.offerUndo(qsTr("Removed “%1” from %2.").arg(title).arg(service),
                         () => App.links.undo(change), () => App.links.erase(change))
        }
        function described(result) {
            const meta = [result.film === true ? qsTr("Film") : result.film === false ? qsTr("Series") : "", result.year ?? "",
                          result.episodes > 0 ? qsTr("%1 ep").arg(result.episodes) : ""].filter(part => part).join(" · ")
            return meta === "" ? result.title : result.title + "  (" + meta + ")"
        }

        Component.onCompleted: reload()
        Connections {
            target: panel
            function onMoved() { sec.reload() }
        }
        Connections {
            target: App.trackers
            function onSearchFinished(tracker, query, results, error) {
                if (tracker !== sec.service || query !== sec.query) return
                sec.busy = false
                sec.results = results.filter(one => !sec.seasons.some(has => has.remoteId === one.remoteId && (sec.adding || has.remoteId !== sec.remoteId)))
                sec.note = error !== "" ? error : sec.results.length === 0 ? qsTr("No matches.") : ""
                // the only result that is surely it needs no choice, but Change starts with a search of its own
                const others = results.filter(one => !sec.seasons.some(has => has.remoteId === one.remoteId)), best = App.links.choose(panel.showLink, others)
                if (best.sure && !sec.adding && (!sec.linked || sec.typedSearch)) sec.link(others[best.at].remoteId)
            }
        }
        Connections {
            target: App.links
            function onChanged(show) { if (show === panel.showLink) sec.read() }
            function onBusyChanged(show) { if (show === panel.showLink) sec.linking = App.links.busy(show, sec.service) }
            function onEntryLoaded(tracker, link, loaded) {
                if (tracker !== sec.service || link !== panel.showLink || loaded.remoteId !== (sec.wanted || sec.asked)) return
                sec.busy = false
                sec.wanted = ""
                if (!loaded.valid) { sec.note = loaded.error || qsTr("%1 did not respond.").arg(tracker); return }
                if (sec.searching) {
                    sec.searching = sec.adding = false
                    sec.query = ""
                    sec.picked = sec.asked = loaded.remoteId
                }
                sec.entry = loaded
                // a show not on the list gets no status until one is picked or it is added
                sec.draft = Object.assign({}, loaded, loaded.onList ? {} : { status: "", progress: sec.beyond ? 0 : sec.reached })
                sec.untyped = Object.assign({}, sec.draft)
                sec.note = loaded.onList ? "" : qsTr("Not on your list yet.")
            }
            function onPushFinished(tracker, link, ok, error, saved, automatic) {
                if (tracker !== sec.service || link !== panel.showLink) return
                if (saved.remoteId !== sec.asked) {
                    if (!ok && !automatic) sec.note = error !== "" ? error : qsTr("Could not save.")
                    return
                }
                sec.busy = false
                if (!ok) { sec.note = error !== "" ? error : qsTr("Could not save."); return }
                // an automatic push keeps what was typed and not saved yet
                let typed = automatic ? Object.keys(sec.draft).filter(key => sec.draft[key] !== sec.untyped[key]) : []
                // but not a number the push has passed, which would take its episode off again
                if (typed.includes("progress") && sec.draft.progress <= saved.progress)
                    typed = typed.filter(key => key !== "progress" && (key !== "status" || !(sec.features.plays || sec.draft.film)))
                sec.entry = Object.assign({}, saved, { onList: true, remoteProgress: saved.progress, remoteScore: saved.score, remoteFavourite: saved.favourite })
                sec.untyped = Object.assign({}, sec.entry)
                const next = Object.assign({}, sec.entry)
                for (const key of typed) next[key] = sec.draft[key]
                sec.draft = next
                sec.note = automatic ? qsTr("Episode %1 synced.").arg(saved.progress) : qsTr("Saved.")
            }
        }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Ui.sp(panel.cut.top); leftMargin: Ui.sp(panel.cut.side); rightMargin: Ui.sp(panel.cut.side) }
            spacing: Ui.sp(12)

            TrackerHead {
                id: top_
                Layout.fillWidth: true
                service: sec.service
                off: !sec.linked
                says: sec.season?.title || (sec.entry.title ?? "") || (sec.linked ? "" : qsTr("Not linked"))
                AppSpinner { anchors.verticalCenter: parent.verticalCenter; visible: running; running: sec.busy || sec.linking; radius: Ui.sp(8) }
                IconButton {
                    visible: sec.entry.valid && (sec.entry.siteUrl ?? "") !== ""
                    iconName: "external-link"
                    tip: qsTr("Open on %1").arg(sec.service)
                    onClicked: Qt.openUrlExternally(sec.entry.siteUrl)
                }
                AppButton {
                    id: change
                    visible: sec.linked && !sec.searching
                    flat: true
                    text: qsTr("Change")
                    onClicked: sec.seek(false)
                }
                AppButton {
                    visible: sec.linked
                    flat: true
                    text: qsTr("Unlink")
                    tip: sec.entry.onList ? qsTr("Stays on your %1 list").arg(sec.service) : ""
                    onClicked: App.links.unlink(sec.service, panel.showLink)
                }
                AppButton {
                    id: add
                    visible: !sec.linked && !sec.searching
                    secondary: true
                    iconName: "plus"
                    text: qsTr("Add")
                    onClicked: sec.seek(false)
                }
                AppButton {
                    visible: sec.searching
                    flat: true
                    text: qsTr("Cancel")
                    onClicked: {
                        sec.searching = sec.adding = false
                        sec.query = ""
                        sec.busy = false
                        sec.note = ""
                        if (sec.linked && !sec.entry.valid) sec.open(sec.remoteId);
                        (sec.linked ? change : add).forceActiveFocus()
                    }
                }
            }

            SeasonList { id: list; Layout.fillWidth: true; visible: sec.roomy && (sec.seasons.length > 1 || sec.missing > 0 || (sec.season?.from ?? 1) > 1 || (sec.season?.total ?? 1) === 0 && !sec.whole); of: sec }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: Ui.controlHeight
                visible: sec.roomy
                enabled: sec.shown
                opacity: sec.shown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                spacing: Ui.sp(8)
                Caption {
                    text: sec.reached <= 0 && panel.place > 0 ? qsTr("Not begun yet")
                        : !sec.beyond && sec.season?.now && panel.place > 0 && sec.reached !== panel.place ? qsTr("Your episode %1 is episode %2 here").arg(panel.place).arg(sec.reached)
                        : qsTr("Local %1 · %2 %3").arg(panel.place > 0 && (sec.season?.now ?? true) ? panel.place : sec.reached).arg(sec.service).arg(sec.entry.progress ?? 0)
                }
                Caption { visible: sec.beyond; text: qsTr("%1 lists only %2 episodes.").arg(sec.service).arg(sec.entry.total) }
                Item {
                    visible: !sec.beyond
                    implicitWidth: syncButton.implicitWidth
                    implicitHeight: syncButton.implicitHeight
                    AppButton {
                        id: syncButton
                        enabled: sec.ahead > 0 && !sec.busy
                        opacity: enabled ? 1 : 0.42
                        text: qsTr("Sync")
                        secondary: true
                        onClicked: {
                            sec.busy = true
                            sec.note = qsTr("Saving…")
                            App.links.sync(sec.service, panel.showLink, sec.entry.remoteId)
                        }
                    }
                    HoverHandler { id: noSync; enabled: !syncButton.enabled }
                    Tip { visible: noSync.enabled && noSync.hovered && !sec.busy; text: qsTr("Nothing to sync") }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: sec.searching
                spacing: Ui.sp(8)
                AppTextField {
                    id: queryField
                    Layout.fillWidth: true
                    iconName: "search"
                    placeholderText: qsTr("Search %1").arg(sec.service)
                    onAccepted: sec.search(text, true)
                }
                AppButton { secondary: true; text: qsTr("Search"); onClicked: sec.search(queryField.text, true) }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: sec.searching && sec.results.length > 0
                spacing: Ui.sp(8)
                AppComboBox {
                    id: resultBox
                    Layout.fillWidth: true
                    model: sec.results.map(sec.described)
                    onModelChanged: currentIndex = App.links.choose(panel.showLink, sec.results).at
                }
                AppButton {
                    text: qsTr("Link")
                    enabled: resultBox.currentIndex >= 0
                    onClicked: sec.link(sec.results[resultBox.currentIndex].remoteId)
                }
            }

            GridLayout {
                id: grid
                Layout.fillWidth: true
                visible: sec.roomy
                enabled: sec.shown
                opacity: sec.shown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
                columns: Math.max(1, Math.min(3, Math.floor((width + columnSpacing) / Ui.sp(170))))
                uniformCellWidths: true
                columnSpacing: Ui.sp(12)
                rowSpacing: Ui.sp(12)

                ColumnLayout {
                    Layout.fillWidth: true
                    Caption { text: qsTr("Status") }
                    AppComboBox {
                        Layout.fillWidth: true
                        model: sec.statuses.map(one => sec.features.labels[sec.features.statuses.indexOf(one)])
                        placeholderText: qsTr("Not on list")
                        currentIndex: sec.statuses.indexOf(sec.draft.status ?? "")
                        onActivated: (index) => sec.set("status", sec.statuses[index])
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Caption {
                        text: sec.scoreScale.decimals > 0 ? qsTr("Score (0–%1, one decimal)").arg(sec.scoreScale.max)
                                                     : qsTr("Score (0–%1)").arg(sec.scoreScale.max)
                    }
                    AppSpinBox {
                        Layout.fillWidth: true
                        from: 0
                        to: sec.scoreScale.max * sec.mult
                        value: Math.round((sec.draft.score ?? 0) * sec.mult)
                        textFromValue: (v) => (v / sec.mult).toFixed(sec.scoreScale.decimals ?? 0)
                        valueFromText: (t) => Math.round(parseFloat(t) * sec.mult)
                        // an IntValidator would refuse 7.5, and scores are typed in their own units
                        validator: DoubleValidator {
                            locale: "C"
                            bottom: 0
                            top: sec.scoreScale.max
                            decimals: sec.scoreScale.decimals ?? 0
                            notation: DoubleValidator.StandardNotation
                        }
                        onValueModified: sec.set("score", value / sec.mult)
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !sec.entry.film
                    Caption {
                        text: (sec.draft.total ?? 0) > 0 ? qsTr("Episodes (of %1)").arg(sec.draft.total)
                                                         : qsTr("Episodes")
                    }
                    AppSpinBox {
                        Layout.fillWidth: true
                        from: 0
                        to: (sec.draft.total ?? 0) > 0 ? sec.draft.total : 9999
                        value: sec.draft.progress ?? 0
                        onValueModified: sec.set("progress", value)
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: sec.features.rewatches ?? false
                    Caption { text: qsTr("Rewatches") }
                    AppSpinBox {
                        Layout.fillWidth: true
                        from: 0; to: 999
                        value: sec.draft.repeat ?? 0
                        onValueModified: sec.set("repeat", value)
                    }
                }
                Repeater {
                    model: (sec.features.dates ?? false) ? [
                        { key: "started", label: qsTr("Started on") },
                        { key: "finished", label: qsTr("Finished on") }
                    ] : []
                    delegate: ColumnLayout {
                        id: dateCell
                        required property var modelData
                        Layout.fillWidth: true
                        Caption { text: dateCell.modelData.label }
                        DateField {
                            Layout.fillWidth: true
                            date: sec.draft[dateCell.modelData.key] ?? ""
                            onEdited: value => sec.set(dateCell.modelData.key, value)
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: sec.features.favourite ?? false
                    Caption { text: qsTr("Favourite") }
                    AppSwitch {
                        Layout.preferredHeight: Ui.controlHeight
                        Accessible.name: qsTr("Favourite")
                        checked: sec.draft.favourite ?? false
                        onToggled: sec.set("favourite", checked)
                    }
                }
            }

            AppTextField {
                Layout.fillWidth: true
                visible: grid.visible && (sec.features.notes ?? false)
                enabled: grid.enabled
                opacity: grid.opacity
                iconName: "pencil"
                placeholderText: qsTr("Notes on %1").arg(sec.service)
                text: sec.draft.notes ?? ""
                onTextEdited: sec.set("notes", text)
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: Ui.controlHeight
                visible: sec.note !== "" || sec.shown
                spacing: Ui.sp(8)
                Text {
                    Layout.fillWidth: true
                    visible: sec.note !== ""
                    text: sec.note
                    color: Theme.textMuted
                    wrapMode: Text.Wrap
                    font.pixelSize: Ui.tp(Theme.captionSize)
                }
                Item { Layout.fillWidth: true; visible: sec.note === "" }
                AppButton {
                    visible: sec.linked && !sec.entry.valid && !sec.busy && !sec.searching
                    secondary: true
                    text: qsTr("Try again")
                    onClicked: sec.open(sec.remoteId)
                }
                AppButton {
                    visible: sec.shown && sec.entry.onList && (sec.features.removable ?? false)
                    enabled: !sec.busy
                    secondary: true
                    iconName: "trash-2"
                    text: qsTr("Remove from %1").arg(sec.service)
                    onClicked: sec.takeOff()
                }
                Item {
                    visible: sec.roomy
                    opacity: grid.opacity
                    implicitWidth: save.implicitWidth
                    implicitHeight: save.implicitHeight
                    AppButton {
                        id: save
                        readonly property bool wanted: sec.typed || !sec.entry.onList
                        enabled: wanted && !sec.busy
                        opacity: enabled ? 1 : 0.42
                        text: sec.entry.onList || !sec.shown ? qsTr("Save") : qsTr("Add to list")
                        onClicked: sec.save()
                    }
                    HoverHandler { id: noSave; enabled: !save.enabled }
                    Tip { visible: noSave.enabled && noSave.hovered && !sec.busy; text: qsTr("Nothing to save") }
                }
            }
        }
    }
}
