pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

ColumnLayout {
    id: panel

    property string showLink: ""
    property string showTitle: ""
    readonly property string searchTitle: showTitle.replace(/[(\[【（][^)\]】）]*[)\]】）]/g, " ")
                                                   .replace(/\s+/g, " ").trim()
    property int watched: 0
    signal linksChanged()

    function titleKey(title) {
        return String(title ?? "").normalize("NFKC").toLowerCase()
            .replace(/(\d+)(?:st|nd|rd|th)\s+season/g, "season $1")
            .replace(/[\s\-_:;,.!?'"’‘“”・·()\[\]【】（）~～&]+/g, "")
    }

    property var services: App.trackers.authenticatedNames()

    visible: services.length > 0
    Layout.fillWidth: true
    spacing: 12

    Connections {
        target: App.trackers
        // a new list rebuilds every section, losing what was typed in one
        function onChanged() {
            const names = App.trackers.authenticatedNames()
            if (names.join("\n") !== panel.services.join("\n")) panel.services = names
        }
    }

    Repeater {
        model: panel.services
        delegate: Section {}
    }

    component Caption: Text {
        color: Theme.textMuted
        font.pixelSize: Ui.sp(Theme.metadataSize)
        elide: Text.ElideRight
        Layout.fillWidth: true
    }

    component Section: Card {
        id: sec
        required property string modelData
        readonly property string service: modelData
        readonly property var features: {
            // a tracker learns its score scale from the account it signs in to
            void App.trackers.authenticatedCount
            return App.trackers.features(service)
        }
        readonly property var scoreScale: features.scale ?? ({ max: 10, decimals: 0 })
        readonly property int mult: Math.pow(10, scoreScale.decimals ?? 0)
        readonly property color accent: features.accent ?? Theme.accent

        property bool linked: false
        property bool searching: false
        property bool busy: false
        property var results: []
        property string query: ""
        property bool autoLink: false
        property var entry: ({ valid: false })
        property var draft: ({})
        // the draft before any typing: what loaded or was saved, and what the panel filled in
        property var untyped: ({})
        property string note: ""
        property bool expanded: false
        readonly property string summary: {
            if (!entry.valid) return ""
            if (!entry.onList) return qsTr("Not on list")
            const at = (features.statuses ?? []).indexOf(entry.status ?? "")
            const parts = []
            if (at >= 0 && features.labels) parts.push(features.labels[at])
            parts.push((entry.total ?? 0) > 0 ? (entry.progress ?? 0) + "/" + entry.total : String(entry.progress ?? 0))
            if ((entry.score ?? 0) > 0) parts.push("\u2605 " + entry.score)
            return parts.join(" \u00b7 ")
        }
        readonly property int ahead: {
            if (!entry.valid || !entry.onList || entry.status === (features.statuses ?? [])[2]) return 0
            const local = (entry.total ?? 0) > 0 ? Math.min(panel.watched, entry.total) : panel.watched
            return local > (entry.progress ?? 0) ? local : 0
        }

        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + 28
        clip: true
        radius: 12
        border.color: Qt.alpha(accent, 0.45)

        function today() { return Qt.formatDate(new Date(), "yyyy-MM-dd") }

        function reload() {
            results = []; query = ""; note = ""; busy = false; expanded = false; autoLink = false
            entry = { valid: false }; draft = {}
            queryField.text = panel.searchTitle
            const local = App.library.trackerLink(panel.showLink, service)
            linked = local.valid
            searching = !linked
            if (panel.showLink === "") return
            const unlinked = App.library.trackerUnlinked(panel.showLink, service)
            if (linked) open(local.remoteId)
            else {
                search(panel.searchTitle)
                autoLink = !unlinked && (service !== "MyAnimeList" || !panel.services.includes("AniList"))
            }
        }
        function matches(results) {
            const wanted = panel.titleKey(panel.searchTitle)
            if (wanted === "") return []
            const main = results.filter(result => panel.titleKey(result.title) === wanted)
            return main.length > 0 ? main
                 : results.filter(result => (result.otherTitles ?? []).some(title => panel.titleKey(title) === wanted))
        }
        function open(remoteId) {
            busy = true
            note = qsTr("Loading…")
            App.trackers.link(service, panel.showLink, remoteId)
        }
        function search(text) {
            if (text.trim() === "") return
            query = text
            autoLink = false
            busy = true
            note = qsTr("Searching…")
            App.trackers.search(service, text)
        }
        function set(key, value) {
            const d = Object.assign({}, draft)
            d[key] = value
            const statuses = features.statuses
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
        // a show added without a status picked: completed, watching or planned by what was watched here
        function addedStatus() {
            const statuses = features.statuses
            const total = draft.total ?? 0
            return total > 0 && panel.watched >= total ? statuses[2] : statuses[panel.watched > 0 ? 0 : 1]
        }
        function save() {
            if (!entry.onList && !draft.status) set("status", addedStatus())
            const out = { remoteId: entry.remoteId, onList: true }
            for (const key in draft)
                if (draft[key] !== entry[key]) out[key] = draft[key]
            busy = true
            note = qsTr("Saving…")
            App.trackers.pushEntry(service, panel.showLink, out)
        }

        Component.onCompleted: reload()
        Connections {
            target: panel
            function onShowLinkChanged() { Qt.callLater(sec.reload) }
        }
        Connections {
            target: App.trackers
            function onSearchFinished(tracker, query, results, error) {
                if (tracker !== sec.service || query !== sec.query) return
                sec.busy = false
                sec.results = results
                sec.note = error !== "" ? error : results.length === 0 ? qsTr("No matches.") : ""
                if (!sec.autoLink) return
                sec.autoLink = false
                const found = sec.matches(results)
                if (found.length === 1) sec.open(found[0].remoteId)
            }
            function onEntryLoaded(tracker, link, loaded) {
                if (tracker !== sec.service || link !== panel.showLink) return
                sec.busy = false
                if (!loaded.valid) { sec.note = loaded.error || qsTr("%1 did not respond.").arg(tracker); return }
                sec.query = ""
                sec.autoLink = false
                sec.entry = loaded
                // a show not on the list gets no status until one is picked or it is added
                sec.draft = Object.assign({}, loaded, loaded.onList ? {}
                    : { status: "", progress: Math.min(panel.watched, loaded.total > 0 ? loaded.total : panel.watched) })
                sec.untyped = Object.assign({}, sec.draft)
                sec.linked = true
                sec.searching = false
                if (!loaded.onList) sec.expanded = true
                panel.linksChanged()
                sec.note = loaded.onList ? "" : qsTr("Not on your list yet.")
            }
            function onPushFinished(tracker, link, ok, error, saved, automatic) {
                if (tracker !== sec.service || link !== panel.showLink) return
                // not for an entry unlinked or changed since
                if (saved.remoteId !== App.library.trackerLink(link, tracker).remoteId) return
                sec.busy = false
                if (!ok) { sec.note = error !== "" ? error : qsTr("Could not save."); return }
                // an automatic push keeps what was typed and not saved yet
                const typed = automatic ? Object.keys(sec.draft).filter(key => sec.draft[key] !== sec.untyped[key]) : []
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
            anchors { fill: parent; margins: 14 }
            spacing: 10

            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                spacing: 8
                TapHandler {
                    enabled: sec.entry.valid && !sec.searching
                    onTapped: (point) => {
                        const hit = headerRow.childAt(point.position.x, point.position.y)
                        if (hit && "clicked" in hit) return
                        sec.expanded = !sec.expanded
                    }
                }
                HoverHandler { cursorShape: sec.entry.valid && !sec.searching ? Qt.PointingHandCursor : Qt.ArrowCursor }
                Rectangle { implicitWidth: 4; implicitHeight: Ui.sp(20); radius: 2; color: sec.accent }
                Text {
                    text: sec.service
                    color: sec.accent
                    font { pixelSize: Ui.sp(Theme.labelSize); bold: true }
                }
                Text {
                    Layout.fillWidth: true
                    text: sec.entry.valid ? sec.entry.title : (sec.linked ? "" : qsTr("Not linked"))
                    color: Theme.textSecondary
                    elide: Text.ElideRight
                    font.pixelSize: Ui.sp(Theme.metadataSize)
                }
                Text {
                    visible: !sec.expanded && !sec.searching && sec.summary !== ""
                    text: sec.summary
                    color: Theme.textPrimary
                    font.pixelSize: Ui.sp(Theme.metadataSize)
                }
                AppSpinner { visible: sec.busy; running: sec.busy; radius: 8; color: sec.accent }
                IconButton {
                    visible: sec.entry.valid && (sec.entry.siteUrl ?? "") !== ""
                    iconName: "external-link"
                    tip: qsTr("Open on %1").arg(sec.service)
                    onClicked: Qt.openUrlExternally(sec.entry.siteUrl)
                }
                AppButton {
                    visible: sec.linked && !sec.searching && (sec.expanded || (!sec.busy && !sec.entry.valid))
                    text: qsTr("Change")
                    secondary: true
                    onClicked: { sec.searching = true; if (sec.results.length === 0) sec.search(panel.searchTitle) }
                }
                AppButton {
                    visible: sec.linked && (sec.expanded || sec.searching || (!sec.busy && !sec.entry.valid))
                    text: qsTr("Unlink")
                    secondary: true
                    onClicked: {
                        const link = panel.showLink, service = sec.service
                        const saved = App.library.trackerLink(link, service)
                        App.library.clearTrackerLink(link, service)
                        panel.linksChanged()
                        Ui.offerUndo(qsTr("Unlinked %1.").arg(service), () => {
                            App.library.setTrackerLink(link, service, saved.remoteId, saved.status, saved.score, saved.progress,
                                                       saved.via ?? "")
                            panel.linksChanged()
                            if (panel.showLink === link) sec.reload()
                        })
                        sec.busy = false
                        sec.linked = false
                        sec.entry = { valid: false }
                        sec.draft = {}
                        sec.searching = true
                        if (sec.results.length === 0) sec.search(panel.searchTitle)
                    }
                }
                AppButton {
                    visible: sec.linked && sec.searching
                    text: qsTr("Cancel")
                    secondary: true
                    onClicked: {
                        sec.searching = false
                        sec.query = ""
                        sec.busy = false
                        sec.note = ""
                        if (!sec.entry.valid) sec.open(App.library.trackerLink(panel.showLink, sec.service).remoteId)
                    }
                }
                IconButton {
                    visible: sec.entry.valid && !sec.searching
                    size: "small"
                    iconName: "chevron-down"
                    tip: sec.expanded ? qsTr("Collapse") : qsTr("Expand")
                    rotation: sec.expanded ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.dur(120) } }
                    onClicked: sec.expanded = !sec.expanded
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: sec.ahead > 0 && !sec.searching && !sec.busy
                spacing: 8
                Caption { text: qsTr("Local %1 · %2 %3").arg(sec.ahead).arg(sec.service).arg(sec.entry.progress ?? 0) }
                AppButton {
                    text: qsTr("Sync")
                    secondary: true
                    onClicked: {
                        sec.busy = true
                        sec.note = qsTr("Saving…")
                        App.trackers.syncProgress(sec.service, panel.showLink, sec.entry.remoteId, sec.ahead)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: sec.searching
                spacing: 6
                AppTextField {
                    id: queryField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Search %1").arg(sec.service)
                    onAccepted: sec.search(text)
                }
                AppButton { text: qsTr("Search"); onClicked: sec.search(queryField.text) }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: sec.searching && sec.results.length > 0
                spacing: 6
                AppComboBox {
                    id: resultBox
                    Layout.fillWidth: true
                    model: sec.results.map(r => {
                        const meta = r.year && r.episodes > 0 ? qsTr("%1 · %2 ep").arg(r.year).arg(r.episodes)
                                   : r.episodes > 0 ? qsTr("%1 ep").arg(r.episodes) : (r.year ?? "")
                        return meta === "" ? r.title : r.title + "  (" + meta + ")"
                    })
                    onModelChanged: {
                        const found = sec.matches(sec.results)
                        currentIndex = found.length > 0 ? sec.results.indexOf(found[0]) : (sec.results.length > 0 ? 0 : -1)
                    }
                }
                AppButton {
                    text: qsTr("Link")
                    enabled: resultBox.currentIndex >= 0
                    onClicked: sec.open(sec.results[resultBox.currentIndex].remoteId)
                }
            }

            GridLayout {
                id: grid
                Layout.fillWidth: true
                visible: sec.entry.valid && !sec.searching && sec.expanded
                columns: Math.max(1, Math.min(3, Math.floor(width / Ui.sp(220))))
                uniformCellWidths: true
                columnSpacing: 12
                rowSpacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    Caption { text: qsTr("Status") }
                    AppComboBox {
                        Layout.fillWidth: true
                        model: sec.features.labels ?? []
                        placeholderText: qsTr("Not on list")
                        currentIndex: (sec.features.statuses ?? []).indexOf(sec.draft.status ?? "")
                        onActivated: (index) => sec.set("status", sec.features.statuses[index])
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Caption {
                        text: sec.scoreScale.decimals > 0 ? qsTr("Score (0 - %1, one decimal)").arg(sec.scoreScale.max)
                                                     : qsTr("Score (0 - %1)").arg(sec.scoreScale.max)
                    }
                    AppSpinBox {
                        Layout.fillWidth: true
                        from: 0
                        to: sec.scoreScale.max * sec.mult
                        value: Math.round((sec.draft.score ?? 0) * sec.mult)
                        textFromValue: (v) => (v / sec.mult).toFixed(sec.scoreScale.decimals ?? 0)
                        valueFromText: (t) => Math.round(parseFloat(t) * sec.mult)
                        // the style's IntValidator would refuse 7.5; scores are typed in their own units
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
                    IconButton {
                        iconName: sec.draft.favourite ? "heart-filled" : "heart"
                        iconColor: sec.draft.favourite ? Theme.danger : Theme.textMuted
                        iconHoverColor: Theme.danger
                        tip: sec.draft.favourite ? qsTr("Remove from favourites") : qsTr("Add to favourites")
                        onClicked: sec.set("favourite", !sec.draft.favourite)
                    }
                }
            }

            AppTextField {
                Layout.fillWidth: true
                visible: grid.visible && (sec.features.notes ?? false)
                placeholderText: qsTr("Notes on %1").arg(sec.service)
                text: sec.draft.notes ?? ""
                onTextEdited: sec.set("notes", text)
            }

            RowLayout {
                Layout.fillWidth: true
                visible: sec.expanded || sec.searching || sec.note !== ""
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    visible: sec.note !== ""
                    text: sec.note
                    color: Theme.textSecondary
                    wrapMode: Text.Wrap
                    font.pixelSize: Ui.sp(Theme.metadataSize)
                }
                Item { Layout.fillWidth: true; visible: sec.note === "" }
                AppButton {
                    visible: grid.visible
                    enabled: !sec.busy
                    text: sec.entry.onList ? qsTr("Save") : qsTr("Add to list")
                    onClicked: sec.save()
                }
            }
        }
    }
}
