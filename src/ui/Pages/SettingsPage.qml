pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtQuick.Layouts
import App
import QtQuick.Dialogs

Page {
    id: settingsPage
    focus: true
    background: Rectangle { color: "transparent" }

    // / and Ctrl+F go to the search, as on the other pages
    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier
        if (event.key === Qt.Key_Slash && !ctrl || event.key === Qt.Key_F && ctrl) {
            searchField.forceActiveFocus()
            event.accepted = true
        }
    }

    readonly property string query: searchField.text.trim().toLowerCase()
    readonly property real controlWidth: Math.min(Ui.sp(280), width / 3)
    // a box as wide as its widest choice, within half the page
    function fit(needed) { return Math.min(Math.max(controlWidth, needed), width / 2) }

    // a row matches on its label, sublabel and option texts, never on what a field holds
    function matches(texts, q) {
        for (const text of texts) if (String(text).toLowerCase().includes(q)) return true
        return false
    }
    function cardOf(item: Item): SettingsCard {
        for (let p = item ? item.parent : null; p; p = p.parent)
            if (p.settingsCard === true) return p as SettingsCard
        return null
    }
    function hitsIn(item) {
        let hits = 0
        for (const child of item.children) hits += (child.searchHit === true ? 1 : 0) + hitsIn(child)
        return hits
    }
    function eachRow(visit) {
        const walk = item => {
            for (const child of item.children) {
                if (child.isSettingRow === true) visit(child)
                walk(child)
            }
        }
        walk(rootCol)
    }

    // the command palette's settings results
    function find(q) {
        const found = []
        eachRow(row => {
            if (!row.shown || !matches(row.searchTexts, q) || found.some(entry => entry.label === row.label)) return
            const card = cardOf(row)
            found.push({ label: row.label, card: card ? card.title : "" })
        })
        return found
    }
    function reveal(label) {
        let row = null
        eachRow(candidate => { if (!row && candidate.label === label) row = candidate })
        const card = cardOf(row)
        if (!card) return
        searchField.text = ""
        category = card.category
        if (card.part !== "") accountsPart = card.part
        showItem(row)
    }
    // a toast's Sign in opens the account it is about; key is a card title or part of one
    function open(which, key) {
        searchField.text = ""
        category = which
        settingsScroll.contentY = 0
        if (!key) return
        for (const child of rootCol.children)
            if (child.settingsCard === true && child.category === which && child.title.includes(key)) {
                if (child.part !== "") accountsPart = child.part
                showItem(child)
                return
            }
    }
    // layouts arrange only on a shown page (one leaving the player fades in), at a frame's polish
    property Item scrollTarget: null
    function showItem(item) {
        scrollTarget = item
        Window.window?.update()
    }
    function scrollTo(item) {
        const at = item.mapToItem(settingsScroll.contentItem, 0, 0)
        settingsScroll.contentY = Math.max(0, Math.min(at.y - Ui.sp(48), settingsScroll.contentHeight - settingsScroll.height))
    }
    Connections {
        target: settingsPage.Window.window
        enabled: settingsPage.visible && settingsPage.scrollTarget !== null
        // emitted on this thread after the frame's polish
        function onAfterAnimating() {
            const item = settingsPage.scrollTarget
            settingsPage.scrollTarget = null
            settingsPage.scrollTo(item)
            settingsPage.markSection(item)
            flash.cover(item)
        }
    }

    readonly property var trackLanguages: [
        ["en", "English"], ["ja", "日本語"], ["zh-Hans", "简体中文"], ["zh-Hant", "繁體中文"], ["ko", "한국어"],
        ["es", "Español"], ["pt", "Português"], ["fr", "Français"], ["de", "Deutsch"], ["it", "Italiano"],
        ["ru", "Русский"], ["ar", "العربية"], ["id", "Bahasa Indonesia"], ["th", "ไทย"], ["vi", "Tiếng Việt"]
    ]
    // a hint naming keys reads whole without them when none are bound
    function perPress(withKeys, without, actions) {
        const keys = keysOf(actions)
        return keys !== "" ? withKeys.arg(keys) : without
    }
    function keysOf(actions) {
        let keys = []
        for (const action of actions) keys = keys.concat(App.shortcuts.bindings[action] ?? [])
        return keys.map(keyLabel).join(", ")
    }
    readonly property var keyNames: ({
        ",": qsTr("Comma"), ".": qsTr("Period"), ";": qsTr("Semicolon"), "'": qsTr("Quote"), "-": qsTr("Minus"),
        "=": qsTr("Equals"), "+": qsTr("Plus"), "/": qsTr("Slash"), "\\": qsTr("Backslash"), "[": qsTr("Left bracket"), "]": qsTr("Right bracket")
    })
    // Qt names numpad 5 without Num Lock "Clear"; a bare punctuation mark is spelled out
    function keyLabel(key) {
        const text = String(key)
        return keyNames[text] ?? text.replace(/\bClear$/, "Num 5")
    }
    // the forms Settings::applyProxySettings reads: host:port, or a scheme with an optional user and port
    function proxyProblem(text) {
        const address = text.trim()
        if (address === "") return ""
        const match = /^(?:(?:https?|socks5h?):\/\/)?(?:[^\s@\/]+@)?(?:[\w.-]+|\[[0-9a-fA-F:.]+\])(?::(\d{1,5}))?\/?$/.exec(address)
        return match && (match[1] === undefined || Number(match[1]) <= 65535) ? "" : qsTr("Use an address like http://127.0.0.1:7890")
    }

    function matchCount(category) {
        let count = 0
        for (const child of rootCol.children)
            if (child.settingsCard === true && child.category === category && child.visible) count += Math.max(1, child.hits)
        return count
    }

    property string category: "appearance"
    // Accounts' two halves; the one picked last stays until AoWave restarts
    property string accountsPart: "sites"
    readonly property var accountsParts: [{ key: "sites", label: qsTr("Sites") }, { key: "tracking", label: qsTr("Trackers and sync") }]
    onAccountsPartChanged: {
        if (category !== "accounts") return
        settingsScroll.contentY = 0
        dropHiddenFocus(false)
    }
    onCategoryChanged: {
        settingsScroll.contentY = 0
        jumpedSection = -1
        dropHiddenFocus(true)
        // a hidden page arrives once it shows
        if (visible) arrive()
    }
    // Qt leaves keys with a control that hides, so the page takes them back
    function dropHiddenFocus(strip) {
        const chain = []
        for (let item = Window.activeFocusItem; item && item !== settingsPage; item = item.parent) chain.push(item)
        // the page is a focus scope, so forceActiveFocus on it would leave the keys where they are
        if (chain.some(item => item === rootCol || (strip && item === accountsTabs)))
            for (const item of chain) item.focus = false
    }
    onVisibleChanged: if (visible) arrive()
    function arrive() {
        if (category === "accounts") {
            for (const site of App.providers.accounts) site.refreshIfOld()
            App.trackers.checkIfOld()
        } else if (category === "system") {
            App.readToolVersions()
            App.measureCache()
        }
    }

    property var discardingOutbox: []
    function discardOutbox(service) {
        discardingOutbox = discardingOutbox.concat([service])
        const release = () => { discardingOutbox = discardingOutbox.filter(name => name !== service) }
        Ui.offerUndo(qsTr("Discarded the updates waiting for %1.").arg(service), release,
                     () => { App.library.clearSyncOutbox(service); release() })
    }
    readonly property var categories: [
        { id: "appearance", icon: "eye", name: qsTr("Appearance") },
        { id: "player", icon: "play", name: qsTr("Player") },
        { id: "accounts", icon: "user", name: qsTr("Accounts") },
        { id: "providers", icon: "server", name: qsTr("Providers") },
        { id: "shortcuts", icon: "layout-grid", name: qsTr("Keyboard shortcuts") },
        { id: "system", icon: "monitor", name: qsTr("System") }
    ]

    // the rail's jumps under the category shown: its cards, or the shortcuts' groups
    readonly property var sections: {
        if (query !== "" || category === "accounts") return []
        if (category === "shortcuts") return keysCard.sections
        const cards = []
        for (const child of rootCol.children)
            if (child.settingsCard === true && child.category === category) cards.push({ title: child.title, item: child })
        return cards.length > 1 ? cards : []
    }
    function sectionItem(index) {
        const section = sections[index]
        return !section ? null : section.item ?? keysRepeater.itemAt(section.index)
    }
    // a jump or a shown item marks its section until a scroll, since the last ones cannot reach the top
    property int jumpedSection: -1
    property real jumpedAt: -1
    function markSection(item) {
        const top = item.mapToItem(settingsScroll.contentItem, 0, 0).y
        let found = -1
        for (let i = 0; i < sections.length; ++i) {
            const section = sectionItem(i)
            if (section && section.mapToItem(settingsScroll.contentItem, 0, 0).y <= top) found = i
        }
        jumpedSection = found
        jumpedAt = settingsScroll.contentY
    }
    // at once, since the rail lists only the category shown, whose cards are laid out
    function jumpTo(index) {
        const item = sectionItem(index)
        if (!item) return
        scrollTo(item)
        markSection(item)
    }
    readonly property int sectionInView: {
        const y = settingsScroll.contentY
        void settingsScroll.contentHeight
        if (jumpedSection >= 0 && Math.abs(y - jumpedAt) < 1) return jumpedSection
        let found = sections.length > 0 ? 0 : -1
        for (let i = 1; i < sections.length; ++i) {
            const item = sectionItem(i)
            if (item && item.mapToItem(settingsScroll.contentItem, 0, 0).y <= y + Ui.sp(64)) found = i
        }
        return found
    }

    header: Item {
        implicitHeight: Ui.controlHeight + 16
        PageHeader {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16 }
            height: Ui.controlHeight
            title: qsTr("Settings")
        }
    }

    FileDialog {
        id: runtimeDialog
        title: qsTr("JavaScript runtime")
        nameFilters: [qsTr("Deno or Node (deno.exe node.exe)")]
        onAccepted: App.useJsRuntime(selectedFile)
    }

    FolderDialog {
        id: animeJaNaiDialog
        title: qsTr("AnimeJaNai")
        onAccepted: App.settings.animeJaNaiDir = Ui.localPath(selectedFolder)
    }

    ColorDialog {
        id: accentDialog
        onAccepted: App.settings.accentColor = selectedColor.toString()
    }

    Component {
        id: themeSwatch
        Rectangle {
            id: swatch
            required property var modelData
            readonly property var colours: Theme.palette(swatch.modelData.name)
            readonly property bool active: Theme.resolvedName === swatch.modelData.name

            // five to a row while they fit, then they wrap
            width: Math.max(Ui.sp(132), Math.min(Ui.sp(160), (parent.width - 40) / 5)); height: swatchCol.implicitHeight + 20; radius: 12
            activeFocusOnTab: true
            Keys.onSpacePressed: App.settings.themeName = swatch.modelData.name
            Keys.onReturnPressed: App.settings.themeName = swatch.modelData.name
            Keys.onEnterPressed: App.settings.themeName = swatch.modelData.name
            Accessible.role: Accessible.Button
            Accessible.name: swatch.modelData.label
            Accessible.onPressAction: App.settings.themeName = swatch.modelData.name
            gradient: Gradient {
                GradientStop { position: 0.0; color: swatch.colours.background }
                GradientStop { position: 1.0; color: swatch.colours.bgBottom }
            }
            border.color: swatch.active ? Theme.accent : swatchHover.hovered ? Theme.borderStrong : swatch.colours.border
            border.width: swatch.active ? 2 : 1
            scale: swatchHover.hovered ? 1.03 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }

            Column {
                id: swatchCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 8
                Row {
                    spacing: 5
                    Rectangle {
                        width: 24; height: 14; radius: 4
                        color: swatch.colours.surface
                        border.color: swatch.colours.border
                        border.width: 1
                    }
                    Rectangle {
                        width: 44; height: 14; radius: 4
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: swatch.colours.accent }
                            GradientStop { position: 1.0; color: swatch.colours.accent2 }
                        }
                    }
                    Rectangle { width: 14; height: 14; radius: 4; color: swatch.colours.success }
                    Rectangle { width: 14; height: 14; radius: 4; color: swatch.colours.danger }
                }
                Row {
                    width: parent.width
                    spacing: 6
                    Text {
                        width: parent.width - aaSample.width - parent.spacing
                        text: swatch.modelData.label
                        color: swatch.colours.textPrimary
                        font.pixelSize: Ui.sp(Theme.metadataSize)
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Text {
                        id: aaSample
                        text: "Aa"
                        color: swatch.colours.textMuted
                        font.pixelSize: Ui.sp(Theme.metadataSize)
                    }
                }
            }
            AppIcon {
                visible: swatch.active
                anchors { top: parent.top; right: parent.right; topMargin: 7; rightMargin: 8 }
                name: "check"; size: 16; color: Theme.accent
            }
            FocusRing { shown: swatch.activeFocus; radius: 15 }
            HoverHandler { id: swatchHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: App.settings.themeName = swatch.modelData.name }
        }
    }

    // a labelled row that hides while a search finds neither it nor its card, and marks the match
    component SettingRow: LabeledRow {
        id: settingRow
        readonly property bool isSettingRow: true
        property bool shown: true
        property var options: []
        readonly property var searchTexts: [label, sublabel].concat(options)
        readonly property SettingsCard card: settingsPage.cardOf(settingRow)
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        visible: shown && (settingsPage.query === "" || searchHit || (card !== null && card.titleHit))
        highlight: searchHit ? settingsPage.query : ""
    }

    component SettingSlider: LabeledSlider {
        id: settingSlider
        readonly property bool isSettingRow: true
        property bool shown: true
        readonly property var searchTexts: [label, sublabel]
        readonly property SettingsCard card: settingsPage.cardOf(settingSlider)
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        visible: shown && (settingsPage.query === "" || searchHit || (card !== null && card.titleHit))
        highlight: searchHit ? settingsPage.query : ""
    }

    // content other than a labelled row, found by the words given to it
    component SettingBlock: ColumnLayout {
        id: block
        readonly property bool isSettingRow: true
        property string label
        property bool shown: true
        property var options: []
        readonly property var searchTexts: [label].concat(options)
        readonly property SettingsCard card: settingsPage.cardOf(block)
        readonly property bool searchHit: shown && settingsPage.query !== "" && settingsPage.matches(searchTexts, settingsPage.query)
        Layout.fillWidth: true
        spacing: 10
        visible: shown && (settingsPage.query === "" || searchHit || (card !== null && card.titleHit))
    }

    component SettingsCard: Card {
        id: card
        readonly property bool settingsCard: true
        property string title
        property string category
        // the Accounts sub-tab it sits in
        property string part: ""
        readonly property bool titleHit: settingsPage.query !== "" && title.toLowerCase().includes(settingsPage.query)
        // what is not a row shows when nothing is searched or the search names the card
        readonly property bool whole: settingsPage.query === "" || titleHit
        readonly property int hits: settingsPage.query === "" ? 0 : settingsPage.hitsIn(cardCol)
        visible: settingsPage.query === "" ? category === settingsPage.category && (part === "" || part === settingsPage.accountsPart)
                                          : titleHit || hits > 0
        // data, not children: Connections cannot assign to a QQuickItem list
        default property alias content: cardCol.data
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 24

        ColumnLayout {
            id: cardCol
            anchors { fill: parent; margins: 12 }
            spacing: 10
            Text {
                text: card.title
                color: Theme.textAccent
                font { pixelSize: Ui.sp(Theme.labelSize); bold: true }
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
        }
    }

    // a small heading between a card's groups of rows
    component GroupLabel: Text {
        Layout.topMargin: 6
        color: Theme.textSecondary
        font { pixelSize: Ui.sp(Theme.compactSize); bold: true }
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }

    // a dim note under a card's title
    component CardHint: Text {
        Layout.fillWidth: true
        color: Theme.textMuted
        font.pixelSize: Ui.sp(Theme.compactSize)
        wrapMode: Text.Wrap
    }

    ColumnLayout {
        id: rail
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 16; topMargin: 12; rightMargin: 0 }
        // its longest name whole (Japanese's キーボードショートカット), within a third of the page
        width: Math.min(Math.max(Ui.sp(220), widest + 18 + 10 + 24 + Ui.sp(26)), settingsPage.width * 0.3)
        spacing: 4
        readonly property real widest: settingsPage.categories.reduce((most, category) =>
            Math.max(most, Math.max(railMetrics.advanceWidth(category.name), railBold.advanceWidth(category.name))), 0)
        FontMetrics { id: railMetrics; font.pixelSize: Ui.sp(Theme.bodySize) }
        FontMetrics { id: railBold; font.pixelSize: Ui.sp(Theme.bodySize); font.weight: Font.DemiBold }

        AppTextField {
            id: searchField
            Layout.fillWidth: true
            Layout.bottomMargin: 8
            placeholderText: qsTr("Search settings")
            showClearButton: true
        }

        // scrolls only when a small window cannot hold a long jump list
        Flickable {
            id: railFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: railList.implicitHeight
            interactive: contentHeight > height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: AppScrollBar {}
            // the entry marked in view, or the one Tab reaches, stays in sight
            function keepInView(item) {
                if (!interactive) return
                const y = item.mapToItem(railList, 0, 0).y
                if (y < contentY) contentY = y
                else if (y + item.height > contentY + height) contentY = y + item.height - height
            }

            ColumnLayout {
                id: railList
                // clear of the scroll bar while there is one
                width: railFlick.width - (railFlick.interactive ? Ui.sp(12) : 0)
                spacing: 4

                Repeater {
                    model: settingsPage.categories
                    delegate: ColumnLayout {
                        id: railEntry
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2

                        Rectangle {
                            id: railItem
                            readonly property var modelData: railEntry.modelData
                            readonly property bool current: settingsPage.query === "" && settingsPage.category === modelData.id
                            readonly property int matches: settingsPage.query === "" ? -1 : settingsPage.matchCount(modelData.id)
                            Layout.fillWidth: true
                            implicitHeight: Ui.sp(40)
                            radius: 10
                            opacity: matches === 0 ? 0.4 : 1
                            color: current ? Theme.accentSoft : railHover.hovered ? Theme.hoverFill : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
                            function activate() {
                                // while searching, a category with matches scrolls to its first one
                                if (matches > 0)
                                    for (const child of rootCol.children)
                                        if (child.settingsCard === true && child.category === modelData.id && child.visible) {
                                            settingsPage.showItem(child)
                                            return
                                        }
                                searchField.text = ""
                                settingsPage.category = modelData.id
                            }
                            activeFocusOnTab: true
                            onActiveFocusChanged: if (activeFocus) railFlick.keepInView(railItem)
                            Keys.onSpacePressed: activate()
                            Keys.onReturnPressed: activate()
                            Keys.onEnterPressed: activate()
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.name
                            Accessible.selected: current
                            Accessible.focusable: true
                            Accessible.onPressAction: activate()
                            HoverHandler { id: railHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: railItem.activate() }
                            FocusRing { shown: railItem.activeFocus; outset: 0; radius: 10 }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                spacing: 10
                                AppIcon {
                                    name: railItem.modelData.icon
                                    size: 18
                                    color: railItem.current ? Theme.accent : Theme.textMuted
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: railItem.modelData.name
                                    color: railItem.current ? Theme.textAccent : Theme.textSecondary
                                    font.pixelSize: Ui.sp(Theme.bodySize)
                                    font.weight: railItem.current ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }
                                CountBadge { count: Math.max(0, railItem.matches) }
                            }
                        }

                        // the shown category's parts, a jump to each; a bar marks the one in view
                        Repeater {
                            model: railItem.current ? settingsPage.sections : []
                            delegate: Rectangle {
                                id: jumpItem
                                required property var modelData
                                required property int index
                                readonly property bool inView: settingsPage.sectionInView === index
                                onInViewChanged: if (inView) railFlick.keepInView(jumpItem)
                                onActiveFocusChanged: if (activeFocus) railFlick.keepInView(jumpItem)
                                Layout.fillWidth: true
                                Layout.leftMargin: Ui.sp(30)
                                implicitHeight: Math.max(Ui.sp(30), jumpLabel.implicitHeight + Ui.sp(6))
                                radius: 8
                                color: jumpHover.hovered ? Theme.hoverFill : "transparent"
                                activeFocusOnTab: true
                                Keys.onSpacePressed: settingsPage.jumpTo(index)
                                Keys.onReturnPressed: settingsPage.jumpTo(index)
                                Keys.onEnterPressed: settingsPage.jumpTo(index)
                                Accessible.role: Accessible.Link
                                Accessible.name: modelData.title
                                Accessible.focusable: true
                                Accessible.onPressAction: settingsPage.jumpTo(index)
                                HoverHandler { id: jumpHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: settingsPage.jumpTo(jumpItem.index) }
                                FocusRing { shown: jumpItem.activeFocus; outset: 0; radius: 8 }
                                Rectangle {
                                    visible: jumpItem.inView
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    width: 2
                                    height: parent.height - Ui.sp(12)
                                    radius: 1
                                    color: Theme.accent
                                }
                                // a long name, or a longer language, takes a second line
                                Text {
                                    id: jumpLabel
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                              leftMargin: Ui.sp(10); rightMargin: Ui.sp(8) }
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    text: jumpItem.modelData.title
                                    color: jumpItem.inView ? Theme.textAccent : Theme.textSecondary
                                    font.pixelSize: Ui.sp(Theme.compactSize)
                                    font.weight: jumpItem.inView ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // pinned, so the other half is a click away however far the cards scroll
    Segmented {
        id: accountsTabs
        // what anchors read, since visible turns false whenever the page is hidden
        readonly property bool shown: settingsPage.category === "accounts" && settingsPage.query === ""
        visible: shown
        anchors { left: rail.right; top: parent.top; leftMargin: 16; topMargin: 12 }
        parts: settingsPage.accountsParts
        current: settingsPage.accountsPart
        onPicked: key => settingsPage.accountsPart = key
    }

    Flickable {
        id: settingsScroll
        anchors { left: rail.right; right: parent.right; top: accountsTabs.shown ? accountsTabs.bottom : parent.top; bottom: parent.bottom }
        contentHeight: rootCol.implicitHeight + 32
        clip: true; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: AppScrollBar { }

        // where a palette pick or a toast's action lands
        Rectangle {
            id: flash
            z: 2
            radius: 10
            color: Qt.alpha(Theme.accent, 0.14)
            border { width: 1; color: Theme.accent }
            opacity: 0
            visible: opacity > 0
            function cover(item) {
                const at = item.mapToItem(settingsScroll.contentItem, 0, 0)
                x = at.x - 6
                y = at.y - 4
                width = item.width + 12
                height = item.height + 8
                fade.restart()
            }
            SequentialAnimation {
                id: fade
                NumberAnimation { target: flash; property: "opacity"; to: 1; duration: Theme.dur(120) }
                PauseAnimation { duration: 900 } // uilint: ok a pause, not motion
                NumberAnimation { target: flash; property: "opacity"; to: 0; duration: Theme.dur(400) }
            }
        }

        ColumnLayout {
            id: rootCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16; topMargin: 12; rightMargin: 30 }
            spacing: 12

            EmptyState {
                visible: settingsPage.query !== "" && !rootCol.children.some(child => child.settingsCard === true && child.visible)
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 48
                icon: "search"
                title: qsTr("No settings match")
                hint: qsTr("Try another word.")
            }

            SettingsCard {
                id: appearanceCard
                title: qsTr("Appearance")
                category: "appearance"

                SettingRow {
                    label: qsTr("App font")
                    sublabel: App.settings.appFont === "" && App.simplifiesChinese
                              ? qsTr("Default shows Traditional Chinese in Simplified forms") : ""
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.controlWidth
                        model: [qsTr("Default")].concat(App.settings.fontFamilies)
                        previewFont: index => index === 0 ? "" : App.settings.fontFamilies[index - 1]
                        currentIndex: App.settings.appFont === "" ? 0 : App.settings.fontFamilies.indexOf(App.settings.appFont) + 1
                        onActivated: App.settings.appFont = currentIndex === 0 ? "" : App.settings.fontFamilies[currentIndex - 1]
                    }
                }

                SettingRow {
                    id: languageRow
                    readonly property var codes: ["en", "zh_CN", "zh_TW", "ja", "ko"]
                    label: qsTr("Interface language")
                    options: ["English", "简体中文", "繁體中文", "日本語", "한국어"]
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: languageRow.options
                        currentIndex: languageRow.codes.indexOf(App.settings.uiLanguage)
                        onActivated: App.settings.uiLanguage = languageRow.codes[currentIndex]
                    }
                }

                SettingRow {
                    label: qsTr("Reduce motion")
                    AppSwitch { checked: App.settings.reduceMotion; onToggled: App.settings.reduceMotion = checked }
                }

                SettingRow {
                    label: qsTr("High contrast")
                    sublabel: qsTr("Stronger text and borders, in every theme")
                    AppSwitch { checked: App.settings.highContrast; onToggled: App.settings.highContrast = checked }
                }

                SettingBlock {
                    label: qsTr("Theme")
                    options: [qsTr("Dark"), qsTr("Light")].concat(Theme.swatches(false).concat(Theme.swatches(true)).map(swatch => swatch.label))

                    Text { text: qsTr("Theme"); color: Theme.textSecondary; font.pixelSize: Ui.sp(Theme.labelSize) }
                    Text { text: qsTr("Dark"); color: Theme.textMuted; font.pixelSize: Ui.sp(Theme.compactSize) }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 10
                        Repeater { model: Theme.swatches(false); delegate: themeSwatch }
                    }
                    Text { text: qsTr("Light"); color: Theme.textMuted; font.pixelSize: Ui.sp(Theme.compactSize) }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 10
                        Repeater { model: Theme.swatches(true); delegate: themeSwatch }
                    }
                }

                SettingRow {
                    label: qsTr("Accent")
                    sublabel: App.settings.accentColor === "" ? qsTr("From the theme") : App.settings.accentColor
                    Rectangle {
                        Layout.preferredWidth: Ui.sp(28)
                        Layout.preferredHeight: Ui.sp(28)
                        radius: 6
                        color: Theme.accent
                        border { width: 1; color: Theme.border }
                    }
                    AppButton {
                        text: qsTr("Change")
                        secondary: true
                        onClicked: {
                            accentDialog.selectedColor = Theme.accent
                            accentDialog.open()
                        }
                    }
                    AppButton {
                        text: qsTr("Reset")
                        secondary: true
                        enabled: App.settings.accentColor !== ""
                        onClicked: App.settings.accentColor = ""
                    }
                }

                SettingRow {
                    label: qsTr("Window size")
                    sublabel: qsTr("Applies when not maximised")
                    AppComboBox {
                        placeholderText: qsTr("Custom (%1 × %2)").arg(App.settings.windowWidth).arg(App.settings.windowHeight)
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        readonly property rect area: {
                            void settingsPage.Window.window
                            return App.availableRect(settingsPage.Window.window)
                        }
                        readonly property var presets: Ui.sizePresets.filter((p) => p.w <= area.width && p.h <= area.height)
                        model: presets.map((p) => p.w + " × " + p.h)
                        currentIndex: {
                            for (let i = 0; i < presets.length; i++)
                                if (presets[i].w === App.settings.windowWidth
                                    && presets[i].h === App.settings.windowHeight) return i
                            return -1
                        }
                        onActivated: {
                            const preset = presets[currentIndex]
                            if (!preset) return
                            App.settings.windowWidth = preset.w
                            App.settings.windowHeight = preset.h
                        }
                    }
                }

                SettingSlider {
                    label: qsTr("UI scale")
                    sublabel: qsTr("Size of text and controls")
                    from: 0.8; to: 1.4; stepSize: 0.05
                    unitSuffix: "×"; decimals: 2
                    value: App.settings.uiScale
                    commitOnRelease: true
                    onMoved: (v) => App.settings.uiScale = v
                }

                SettingSlider {
                    label: qsTr("Card size")
                    sublabel: qsTr("Covers in Explore and the library")
                    from: 60; to: 200; stepSize: 10
                    unitSuffix: "%"
                    value: App.settings.cardSize
                    onMoved: (v) => App.settings.cardSize = v
                }
            }

            SettingsCard {
                title: qsTr("Player")
                category: "player"

                SettingRow {
                    id: maxQualityRow
                    label: qsTr("Maximum quality")
                    sublabel: qsTr("Videos play at or below this; downloads start here")
                    options: Ui.qualityHeights.map(Ui.qualityName)
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: maxQualityRow.options
                        currentIndex: Math.max(0, Ui.qualityHeights.indexOf(App.settings.maxHeight))
                        onActivated: index => App.settings.maxHeight = Ui.qualityHeights[index]
                    }
                }

                SettingRow {
                    label: qsTr("Prefer dubbed audio")
                    sublabel: qsTr("Tries dub servers first (off = subbed)")
                    AppSwitch { checked: App.settings.preferDub; onToggled: App.settings.preferDub = checked }
                }

                SettingRow {
                    label: qsTr("Audio language")
                    sublabel: qsTr("When a video has several; a show keeps what you picked for it")
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: [qsTr("Default")].concat(settingsPage.trackLanguages.map(language => language[1]))
                        currentIndex: 1 + settingsPage.trackLanguages.findIndex(language => language[0] === App.settings.audioLanguage)
                        onActivated: index => App.settings.audioLanguage = index === 0 ? "" : settingsPage.trackLanguages[index - 1][0]
                    }
                }

                SettingRow {
                    label: qsTr("Subtitle language")
                    sublabel: qsTr("When a video has several; a show keeps what you picked for it")
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: [qsTr("Default")].concat(settingsPage.trackLanguages.map(language => language[1]))
                        currentIndex: 1 + settingsPage.trackLanguages.findIndex(language => language[0] === App.settings.subtitleLanguage)
                        onActivated: index => App.settings.subtitleLanguage = index === 0 ? "" : settingsPage.trackLanguages[index - 1][0]
                    }
                }

                SettingRow {
                    label: qsTr("Subtitle search languages")
                    sublabel: qsTr("Languages SubDL searches for")
                    AppMultiSelect {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: App.subtitleSearch.languages
                        selected: App.settings.subdlLanguages.split(",").filter(code => code.length > 0)
                        onToggled: (code, on) => {
                            const next = selected.filter(c => c !== code)
                            if (on) next.push(code)
                            if (next.length > 0) App.settings.subdlLanguages = next.join(",")
                            else Ui.root.showWarning(qsTr("Keep at least one language for subtitle search."), qsTr("Subtitles"), "")
                        }
                    }
                }

                SettingRow {
                    id: subtitleModeRow
                    label: qsTr("Subtitles")
                    sublabel: qsTr("Forced subtitles are the signs and songs a file marks as such")
                    options: [qsTr("Always"), qsTr("When the audio is in another language"), qsTr("Forced only")]
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: subtitleModeRow.options
                        currentIndex: App.settings.subtitleMode
                        onActivated: index => App.settings.subtitleMode = index
                    }
                }

                SettingRow {
                    label: qsTr("In-app picture-in-picture")
                    sublabel: qsTr("Keeps the video in a corner of other pages; drag to move, pull the inner corner to resize")
                    AppSwitch { checked: App.settings.miniPlayer; onToggled: App.settings.miniPlayer = checked }
                }

                SettingRow {
                    label: qsTr("Picture-in-picture when hidden")
                    sublabel: qsTr("Moves a playing video to a small window on top when the app is minimised or covered")
                    AppSwitch { checked: App.settings.autoPip; onToggled: App.settings.autoPip = checked }
                }

                SettingRow {
                    label: qsTr("Picture adjustments")
                    sublabel: qsTr("Adds a Picture tab to the player panel for upscaling, brightness, contrast and "
                                   + "more. Off keeps the original picture, except for an upscaler picked by its key")
                    AppSwitch { checked: App.settings.pictureTab; onToggled: App.settings.pictureTab = checked }
                }

                SettingRow {
                    label: qsTr("Short seek")
                    sublabel: settingsPage.perPress(qsTr("Seconds per press of %1"), qsTr("Seconds per press"), ["seekBack", "seekForward"])
                    AppSpinBox {
                        from: 1; to: 600
                        value: App.settings.seekShort
                        onValueModified: App.settings.seekShort = value
                    }
                }

                SettingRow {
                    label: qsTr("Long seek")
                    sublabel: settingsPage.perPress(qsTr("Seconds per press of %1"), qsTr("Seconds per press"), ["skipBack", "skipForward"])
                    AppSpinBox {
                        from: 1; to: 600
                        value: App.settings.seekLong
                        onValueModified: App.settings.seekLong = value
                    }
                }

                SettingRow {
                    label: qsTr("Volume step")
                    sublabel: settingsPage.perPress(qsTr("Percent per press of %1 or turn of the wheel"),
                                                     qsTr("Percent per press or turn of the wheel"), ["volumeUp", "volumeDown"])
                    AppSpinBox {
                        from: 1; to: 50
                        value: App.settings.volumeStep
                        onValueModified: App.settings.volumeStep = value
                    }
                }

                SettingRow {
                    label: qsTr("Speed step")
                    sublabel: settingsPage.perPress(qsTr("Change per press of %1"), qsTr("Change per press"), ["faster", "slower"])
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        readonly property var steps: [5, 10, 25, 50]
                        model: steps.map(step => (step / 100) + "×")
                        currentIndex: Math.max(0, steps.indexOf(App.settings.speedStep))
                        onActivated: index => App.settings.speedStep = steps[index]
                    }
                }

                SettingRow {
                    id: afterEpisodeRow
                    label: qsTr("When an episode ends")
                    options: [qsTr("Play the next"), qsTr("Show the next and wait"), qsTr("Stop")]
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: afterEpisodeRow.options
                        currentIndex: App.settings.afterEpisode
                        onActivated: index => App.settings.afterEpisode = index
                    }
                }

                SettingSlider {
                    label: qsTr("Mark watched at")
                    sublabel: qsTr("Episode counts as watched past this much")
                    // 0% would mark an episode on its first frame
                    from: 5; to: 100; stepSize: 5
                    unitSuffix: "%"
                    value: App.settings.watchedPercent
                    onMoved: (v) => App.settings.watchedPercent = v
                }
            }

            SettingsCard {
                id: danmakuCard
                title: qsTr("Danmaku")
                category: "player"

                CardHint {
                    visible: danmakuCard.whole
                    text: Ui.keyFor("danmaku") !== ""
                          ? qsTr("Bullet comments, where the site has them; %1 turns them on or off for a show").arg(Ui.keyFor("danmaku"))
                          : qsTr("Bullet comments, where the site has them")
                }

                GroupLabel { visible: danmakuCard.whole; text: qsTr("Look") }

                SettingRow {
                    label: qsTr("Show danmaku")
                    sublabel: qsTr("For shows you have not turned it on or off for")
                    AppSwitch { checked: App.settings.danmakuEnabled; onToggled: App.settings.danmakuEnabled = checked }
                }

                SettingRow {
                    label: qsTr("Font")
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.controlWidth
                        model: App.settings.fontFamilies
                        previewFont: index => App.settings.fontFamilies[index]
                        currentIndex: App.settings.fontFamilies.indexOf(App.settings.danmakuFont)
                        displayText: App.settings.danmakuFont
                        onActivated: index => App.settings.danmakuFont = App.settings.fontFamilies[index]
                    }
                }

                SettingSlider {
                    label: qsTr("Size")
                    from: 50; to: 200; stepSize: 10
                    unitSuffix: "%"
                    commitOnRelease: true
                    value: App.settings.danmakuFontScale
                    onMoved: (v) => App.settings.danmakuFontScale = v
                }

                SettingSlider {
                    label: qsTr("Opacity")
                    from: 10; to: 100; stepSize: 5
                    unitSuffix: "%"
                    commitOnRelease: true
                    value: App.settings.danmakuOpacity
                    onMoved: (v) => App.settings.danmakuOpacity = v
                }

                SettingRow {
                    label: qsTr("Bold")
                    AppSwitch { checked: App.settings.danmakuBold; onToggled: App.settings.danmakuBold = checked }
                }

                SettingRow {
                    id: danmakuOutlineRow
                    label: qsTr("Outline")
                    options: [qsTr("None"), qsTr("Outline"), qsTr("Outline + shadow")]
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: danmakuOutlineRow.options
                        currentIndex: App.settings.danmakuOutline
                        onActivated: index => App.settings.danmakuOutline = index
                    }
                }

                GroupLabel { visible: danmakuCard.whole; text: qsTr("Where") }

                SettingRow {
                    label: qsTr("Area")
                    sublabel: qsTr("How much of the picture comments may cover")
                    options: Ui.danmakuStepNames("area")
                    DanmakuStepBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        kind: "area"
                        value: App.settings.danmakuArea
                        onPicked: step => App.settings.danmakuArea = step
                    }
                }

                SettingRow {
                    label: qsTr("Keep clear of subtitles")
                    sublabel: qsTr("Leaves the bottom of the picture to a subtitle while one shows")
                    AppSwitch { checked: App.settings.danmakuAvoidSubs; onToggled: App.settings.danmakuAvoidSubs = checked }
                }

                GroupLabel { visible: danmakuCard.whole; text: qsTr("What") }

                SettingBlock {
                    label: qsTr("Show")
                    options: [qsTr("Scrolling"), qsTr("Top"), qsTr("Bottom"), qsTr("Special")]
                    spacing: 4
                    Text {
                        text: qsTr("Show")
                        color: Theme.textSecondary
                        font.pixelSize: Ui.sp(Theme.bodySize)
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 18
                        AppCheckBox { text: qsTr("Scrolling"); checked: !App.settings.danmakuBlockScroll; onToggled: App.settings.danmakuBlockScroll = !checked }
                        AppCheckBox { text: qsTr("Top"); checked: !App.settings.danmakuBlockTop; onToggled: App.settings.danmakuBlockTop = !checked }
                        AppCheckBox { text: qsTr("Bottom"); checked: !App.settings.danmakuBlockBottom; onToggled: App.settings.danmakuBlockBottom = !checked }
                        AppCheckBox {
                            text: qsTr("Special")
                            checked: !App.settings.danmakuBlockSpecial
                            onToggled: App.settings.danmakuBlockSpecial = !checked
                            AppToolTip { text: qsTr("Comments placed at a spot on the picture"); visible: parent.hovered }
                        }
                    }
                }

                SettingRow {
                    label: qsTr("Colours")
                    sublabel: qsTr("Off shows every comment in white")
                    AppSwitch { checked: !App.settings.danmakuBlockColour; onToggled: App.settings.danmakuBlockColour = !checked }
                }

                SettingRow {
                    label: qsTr("Hide repeats within 5 s")
                    AppSwitch { checked: App.settings.danmakuBlockRepeat; onToggled: App.settings.danmakuBlockRepeat = checked }
                }

                SettingRow {
                    label: qsTr("Filter")
                    sublabel: qsTr("Hides low-rated comments; only Bilibili rates them")
                    options: Ui.danmakuStepNames("filter")
                    DanmakuStepBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        kind: "filter"
                        value: App.settings.danmakuMinWeight
                        onPicked: step => App.settings.danmakuMinWeight = step
                    }
                }

                SettingRow {
                    label: qsTr("Amount")
                    sublabel: qsTr("Most comments on screen at once")
                    options: Ui.danmakuStepNames("amount")
                    DanmakuStepBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        kind: "amount"
                        value: App.settings.danmakuMaxOnScreen
                        onPicked: step => App.settings.danmakuMaxOnScreen = step
                    }
                }

                SettingBlock {
                    id: blockWordsBlock
                    label: qsTr("Block words")
                    spacing: 6
                    // saved one a line, which the danmaku layout reads
                    readonly property var words: App.settings.danmakuBlockWords.split("\n").map(word => word.trim())
                                                                               .filter(word => word !== "")
                    function save(words) { App.settings.danmakuBlockWords = words.join("\n") }
                    function add(text) {
                        const word = text.trim()
                        blockWordField.text = ""
                        if (word !== "" && words.indexOf(word) < 0) save(words.concat([word]))
                    }
                    function remove(word) {
                        save(words.filter(kept => kept !== word))
                        // only the word comes back, so one added since stays
                        Ui.offerUndo(qsTr("Removed “%1”.").arg(word), () => { if (words.indexOf(word) < 0) save(words.concat([word])) })
                    }
                    Text {
                        text: qsTr("Block words")
                        color: Theme.textSecondary
                        font.pixelSize: Ui.sp(Theme.bodySize)
                    }
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Comments with any of these are hidden; a /pattern/ is a regular expression")
                        color: Theme.textMuted
                        font.pixelSize: Ui.sp(Theme.captionSize)
                        wrapMode: Text.Wrap
                    }
                    Flow {
                        Layout.fillWidth: true
                        visible: blockWordsBlock.words.length > 0
                        spacing: 6
                        Repeater {
                            model: blockWordsBlock.words
                            delegate: Chip {
                                id: wordChip
                                required property string modelData
                                // a pattern that does not compile is skipped, so it says why
                                readonly property string problem: App.settings.blockPatternError(modelData)
                                label: modelData
                                removable: true
                                tint: problem !== "" ? Theme.danger : "transparent"
                                Accessible.description: problem
                                onRemoved: blockWordsBlock.remove(modelData)
                                AppToolTip {
                                    visible: wordChip.hovered && wordChip.problem !== ""
                                    text: qsTr("Skipped: %1").arg(wordChip.problem)
                                }
                            }
                        }
                    }
                    AppTextField {
                        id: blockWordField
                        Layout.fillWidth: true
                        placeholderText: qsTr("Add a word or /pattern/")
                        Accessible.name: qsTr("Block words")
                        // stays in the field for the next word
                        keepsFocus: true
                        onAccepted: blockWordsBlock.add(text)
                    }
                }

                GroupLabel { visible: danmakuCard.whole; text: qsTr("Speed") }

                SettingRow {
                    label: qsTr("Scroll speed")
                    options: Ui.danmakuStepNames("speed")
                    DanmakuStepBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        kind: "speed"
                        value: App.settings.danmakuSpeed
                        onPicked: step => App.settings.danmakuSpeed = step
                    }
                }

                GroupLabel { visible: danmakuCard.whole; text: qsTr("Downloads") }

                SettingRow {
                    label: qsTr("Include in downloads")
                    sublabel: qsTr("Saved as a subtitle track in downloads that start next")
                    AppSwitch { checked: App.settings.downloadDanmaku; onToggled: App.settings.downloadDanmaku = checked }
                }

                AppButton {
                    visible: danmakuCard.whole
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("Reset")
                    secondary: true
                    compact: true
                    Accessible.description: qsTr("Puts the look and filters back; Show danmaku, Block words and Include in downloads stay")
                    onClicked: {
                        const before = App.settings.resetDanmakuAppearance()
                        Ui.offerUndo(qsTr("Danmaku settings reset."), () => App.settings.restoreDanmakuAppearance(before))
                    }
                }
            }

            Repeater {
                model: App.providers.accounts
                delegate: SettingsCard {
                    id: accountCard
                    required property var modelData
                    readonly property var site: modelData
                    title: site.label
                    category: "accounts"
                    part: "sites"

                    AccountSummary {
                        visible: accountCard.whole
                        account: accountCard.site
                    }

                    CardHint {
                        visible: accountCard.whole && !accountCard.site.signedIn && accountCard.site.loginStatus === ""
                        text: accountCard.site.hint
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        visible: accountCard.whole && accountCard.site.pastePrompt !== "" && accountCard.site.loginStatus === ""
                        spacing: 6
                        AppTextField {
                            id: sessionField
                            Layout.fillWidth: true
                            placeholderText: accountCard.site.pastePrompt
                            onAccepted: if (accountCard.site.signInWithText(text)) text = ""
                        }
                        AppButton {
                            text: qsTr("Sign in with session")
                            secondary: true
                            enabled: sessionField.text.trim() !== ""
                            onClicked: if (accountCard.site.signInWithText(sessionField.text)) sessionField.text = ""
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        visible: accountCard.whole && accountCard.site.loginStatus !== ""
                        spacing: 14

                        Rectangle {
                            Layout.preferredWidth: Ui.sp(148)
                            Layout.preferredHeight: Ui.sp(148)
                            radius: 8
                            color: "white"
                            visible: accountCard.site.loginQr !== ""
                            Image {
                                anchors.fill: parent
                                anchors.margins: 4
                                source: accountCard.site.loginQr
                                smooth: false
                                mipmap: false
                                fillMode: Image.PreserveAspectFit
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: accountCard.site.loginStatus
                                color: Theme.textPrimary
                                font.pixelSize: Ui.sp(Theme.bodySize)
                                font.weight: Font.Medium
                                wrapMode: Text.Wrap
                            }
                            CardHint {
                                text: qsTr("In the Bilibili app, tap the scanner in the top corner of the home screen "
                                           + "and scan this code. It expires in three minutes.")
                            }
                            RowLayout {
                                spacing: 6
                                AppButton {
                                    text: qsTr("Copy link for phone")
                                    secondary: true
                                    onClicked: accountCard.site.copyLoginLink()
                                }
                                AppButton {
                                    text: qsTr("Cancel")
                                    secondary: true
                                    onClicked: accountCard.site.cancelLogin()
                                }
                            }
                        }
                    }

                    SettingRow {
                        shown: accountCard.site.syncsProgress
                        enabled: accountCard.site.signedIn
                        reason: qsTr("Needs a signed-in account")
                        label: qsTr("Sync progress with Bilibili")
                        sublabel: qsTr("Sends your playback position to your account")
                        AppSwitch { checked: App.settings.bilibiliSync; onToggled: App.settings.bilibiliSync = checked }
                    }

                    Repeater {
                        model: accountCard.site.syncsProgress
                               ? Object.keys(App.library.syncOutboxCounts).filter(name => !settingsPage.discardingOutbox.includes(name))
                               : []
                        delegate: SettingRow {
                            id: pendingRow
                            required property string modelData
                            readonly property int pending: App.library.syncOutboxCounts[modelData] ?? 0
                            label: pending === 1 ? qsTr("1 update waiting for %1").arg(modelData)
                                                 : qsTr("%1 updates waiting for %2").arg(pending).arg(modelData)
                            sublabel: qsTr("Not accepted yet; sent with the next playback there")
                            AppButton {
                                text: qsTr("Discard")
                                secondary: true
                                compact: true
                                onClicked: settingsPage.discardOutbox(pendingRow.modelData)
                            }
                        }
                    }
                }
            }

            SettingsCard {
                id: watchListsCard
                title: qsTr("Watch lists")
                category: "accounts"
                part: "tracking"

                CardHint {
                    visible: watchListsCard.whole
                    text: qsTr("Sign in to add a tracking panel to each show's Details page.")
                }

                SettingRow {
                    enabled: App.trackers.authenticatedCount > 0
                    reason: qsTr("Needs a signed-in account")
                    label: qsTr("Update lists automatically")
                    sublabel: qsTr("Sends progress once an episode counts as watched")
                    AppSwitch { checked: App.settings.trackerAutoPush; onToggled: App.settings.trackerAutoPush = checked }
                }
            }

            Repeater {
                model: App.trackers
                delegate: SettingsCard {
                    id: trackerCard
                    required property string name
                    required property bool authenticated
                    required property string account
                    required property bool checking
                    required property bool refused
                    required property real checkedAt
                    required property string pendingCode
                    title: name
                    category: "accounts"
                    part: "tracking"

                    // the shape AccountSummary reads, from the tracker list's roles
                    QtObject {
                        id: trackerAccount
                        readonly property string label: trackerCard.name
                        readonly property bool signedIn: trackerCard.authenticated
                        readonly property string name: trackerCard.account
                        readonly property string offlineHint: {
                            void App.trackers.authenticatedCount
                            return App.trackers.canAuthenticate(trackerCard.name) ? ""
                                 : App.trackers.needsClientSecret(trackerCard.name) ? qsTr("Needs a client ID and secret below")
                                 : qsTr("Needs a client ID below")
                        }
                        readonly property bool canSignIn: idField.text.trim() !== ""
                            && (secretField.text.trim() !== "" || !App.trackers.needsClientSecret(trackerCard.name))
                        readonly property string tone: ""
                        readonly property string membership: ""
                        readonly property string caution: ""
                        readonly property string problem: trackerCard.refused
                            ? qsTr("%1 did not accept the saved sign-in.").arg(trackerCard.name) : ""
                        readonly property string expiry: ""
                        readonly property string checked: {
                            if (trackerCard.checkedAt <= 0) return qsTr("Not checked yet")
                            const at = new Date(trackerCard.checkedAt)
                            return at.toDateString() === new Date(Ui.now).toDateString() ? Qt.formatTime(at, "HH:mm")
                                                                                          : Qt.formatDateTime(at, "yyyy-MM-dd HH:mm")
                        }
                        readonly property var details: []
                        readonly property bool busy: trackerCard.checking
                        function signIn() {
                            // the button takes no focus, so a pasted id is still in its field
                            App.trackers.setClientId(trackerCard.name, idField.text)
                            App.trackers.setClientSecret(trackerCard.name, secretField.text)
                            if (App.trackers.canAuthenticate(trackerCard.name)) App.trackers.authenticate(trackerCard.name)
                            else idField.forceActiveFocus()
                        }
                        function signOut() { App.trackers.signOut(trackerCard.name) }
                        function refresh() { App.trackers.check(trackerCard.name) }
                    }

                    AccountSummary {
                        visible: trackerCard.whole
                        account: trackerAccount
                    }

                    // a device sign-in waits for this code on the site's page; it stays until the sign-in ends
                    RowLayout {
                        Layout.fillWidth: true
                        visible: trackerCard.whole && trackerCard.pendingCode !== ""
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Enter %1 on the %2 page that opened").arg(trackerCard.pendingCode).arg(trackerCard.name)
                            color: Theme.textPrimary
                            font.pixelSize: Ui.sp(Theme.bodySize)
                            wrapMode: Text.Wrap
                        }
                        AppButton {
                            text: qsTr("Copy")
                            secondary: true
                            compact: true
                            onClicked: App.copyToClipboard(trackerCard.pendingCode)
                        }
                        AppButton {
                            text: qsTr("Cancel")
                            secondary: true
                            compact: true
                            onClicked: App.trackers.cancelSignIn(trackerCard.name)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        visible: trackerCard.whole && !trackerCard.authenticated
                        spacing: 6
                        AppTextField {
                            id: idField
                            Layout.fillWidth: true
                            text: App.trackers.clientId(trackerCard.name)
                            placeholderText: qsTr("%1 client ID").arg(trackerCard.name)
                            onEditingFinished: App.trackers.setClientId(trackerCard.name, text)
                        }
                        AppTextField {
                            id: secretField
                            Layout.fillWidth: true
                            secret: true
                            text: App.trackers.clientSecret(trackerCard.name)
                            placeholderText: App.trackers.needsClientSecret(trackerCard.name)
                                             ? qsTr("%1 client secret").arg(trackerCard.name)
                                             : qsTr("%1 client secret (optional)").arg(trackerCard.name)
                            onEditingFinished: App.trackers.setClientSecret(trackerCard.name, text)
                        }
                        AppButton {
                            text: qsTr("Open app page")
                            secondary: true
                            onClicked: Qt.openUrlExternally(App.trackers.registrationUrl(trackerCard.name))
                        }
                    }

                    CardHint {
                        visible: trackerCard.whole && !trackerCard.authenticated
                        text: App.trackers.registrationHint(trackerCard.name)
                    }
                }
            }

            SettingsCard {
                title: "SubDL"
                category: "accounts"
                part: "sites"

                SettingRow {
                    label: qsTr("SubDL API key")
                    sublabel: qsTr("Needed for subtitle search, free at subdl.com")
                    AppButton {
                        visible: App.settings.subdlApiKey === ""
                        text: qsTr("Get key")
                        secondary: true
                        compact: true
                        onClicked: Qt.openUrlExternally("https://subdl.com")
                    }
                    AppTextField {
                        text: App.settings.subdlApiKey
                        secret: true
                        Layout.preferredWidth: settingsPage.controlWidth
                        onEditingFinished: App.settings.subdlApiKey = text
                    }
                }
            }

            SettingsCard {
                title: qsTr("Mangayomi sync")
                category: "accounts"
                part: "tracking"

                SettingRow {
                    id: mangayomiRow
                    // set while Unpair waits behind its Undo
                    property bool unpairing: false
                    // set while the hub waits for AoWave to be allowed there
                    property bool pairing: false
                    readonly property bool linked: App.mangayomi.paired && !unpairing
                    function pair() {
                        if (pairing || pairLink.text.trim() === "") return
                        pairing = true
                        App.mangayomi.pair(pairLink.text)
                    }
                    label: qsTr("Mangayomi sync")
                    sublabel: pairing ? qsTr("Waiting for the hub to allow AoWave…")
                              : !linked ? qsTr("Shares your lists, marks and History with Mangayomi")
                              : App.mangayomi.syncing ? qsTr("Syncing…")
                              : App.mangayomi.lastError !== "" ? App.mangayomi.lastError
                              : [App.mangayomi.hub.replace(/^https?:\/\/|:\d+\/?$/g, ""),
                                 App.mangayomi.shows === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(App.mangayomi.shows),
                                 App.mangayomi.lastSync > 0 ? Ui.ago(App.mangayomi.lastSync / 1000) : qsTr("Not synced yet")]
                                    .join(" · ")
                    RowLayout {
                        spacing: 8
                        Connections {
                            target: App.mangayomi
                            function onPairFinished(ok) {
                                mangayomiRow.pairing = false
                                if (ok) pairLink.text = ""
                            }
                        }
                        AppTextField {
                            id: pairLink
                            // still paired while Unpair waits behind its Undo
                            visible: !App.mangayomi.paired
                            placeholderText: qsTr("Pairing link")
                            Layout.preferredWidth: settingsPage.controlWidth
                            onAccepted: mangayomiRow.pair()
                        }
                        AppButton {
                            visible: !App.mangayomi.paired
                            compact: true
                            text: qsTr("Pair")
                            enabled: !mangayomiRow.pairing && pairLink.text.trim() !== ""
                            onClicked: mangayomiRow.pair()
                        }
                        AppButton {
                            visible: mangayomiRow.linked
                            compact: true
                            text: qsTr("Sync now")
                            enabled: !App.mangayomi.syncing
                            onClicked: App.mangayomi.syncNow()
                        }
                        AppButton {
                            visible: mangayomiRow.linked
                            compact: true
                            secondary: true
                            text: qsTr("Unpair")
                            onClicked: {
                                mangayomiRow.unpairing = true
                                Ui.offerUndo(qsTr("Unpaired from the Mangayomi hub."), () => { mangayomiRow.unpairing = false },
                                             () => { App.mangayomi.unpair(); mangayomiRow.unpairing = false })
                            }
                        }
                    }
                }
            }

            SettingsCard {
                title: "Discord"
                category: "accounts"
                part: "tracking"

                SettingRow {
                    label: qsTr("Discord Rich Presence")
                    sublabel: qsTr("Shows what you watch on Discord")
                    AppSwitch { checked: App.settings.discordEnabled; onToggled: App.settings.discordEnabled = checked }
                }

                SettingRow {
                    enabled: App.settings.discordEnabled
                    reason: qsTr("Needs Discord Rich Presence")
                    label: qsTr("Hide what you watch")
                    sublabel: qsTr("Discord shows only Watching anime, with no title")
                    AppSwitch { checked: App.settings.discordPrivate; onToggled: App.settings.discordPrivate = checked }
                }
            }

            SettingsCard {
                id: providersCard
                title: qsTr("Providers")
                category: "providers"
                property var testing: ({})
                property var tested: ({})

                RowLayout {
                    Layout.fillWidth: true
                    visible: providersCard.whole
                    spacing: 12
                    CardHint {
                        text: qsTr("Drag a grip to reorder. Explore, Migrate and Ctrl+PgDown follow this order; Explore "
                                   + "opens on the first enabled provider. The badge shows this session's success rate "
                                   + "and median response time.")
                    }
                    AppButton {
                        text: qsTr("Test all")
                        secondary: true
                        compact: true
                        onClicked: {
                            const running = Object.assign({}, providersCard.testing)
                            for (const provider of App.providers.ordered) {
                                if (!provider.enabled || running[provider.name]) continue
                                running[provider.name] = true
                                App.providers.testProvider(provider.name)
                            }
                            providersCard.testing = running
                        }
                    }
                }

                Connections {
                    target: App.providers
                    function onProviderTested(name, ok, results, elapsedMs, error) {
                        const running = Object.assign({}, providersCard.testing)
                        delete running[name]
                        providersCard.testing = running
                        const done = Object.assign({}, providersCard.tested)
                        done[name] = { ok: ok, results: results, elapsedMs: elapsedMs,
                                       error: error !== "" ? error : qsTr("No results") }
                        providersCard.tested = done
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    visible: providersCard.whole
                    spacing: 16
                    AppCheckBox {
                        text: qsTr("All")
                        tristate: true
                        checkState: App.providers.allCheckState
                        nextCheckState: function() { return checkState === Qt.Checked ? Qt.Unchecked : Qt.Checked }
                        onClicked: App.providers.setAllEnabled(checkState === Qt.Checked)
                    }
                    Repeater {
                        model: App.providers.languageGroups
                        delegate: AppCheckBox {
                            required property var modelData
                            text: modelData.label
                            tristate: true
                            checkState: modelData.checkState
                            nextCheckState: function() { return checkState === Qt.Checked ? Qt.Unchecked : Qt.Checked }
                            onClicked: App.providers.setLanguageEnabled(modelData.language, checkState === Qt.Checked)
                        }
                    }
                }
                CardHint {
                    visible: providersCard.whole && providerOrder.enabledCount === 1
                    text: qsTr("Explore needs a provider, so one always stays on.")
                }

                Column {
                    id: providerOrder
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    visible: providersCard.whole || settingsPage.hitsIn(providerOrder) > 0
                    spacing: 6
                    readonly property real rowHeight: Ui.sp(58)
                    readonly property real rowStep: rowHeight + spacing
                    readonly property int count: App.providers.ordered.length
                    readonly property int firstEnabled: App.providers.ordered.findIndex(p => p.enabled)
                    readonly property int enabledCount: App.providers.ordered.filter(p => p.enabled).length
                    property int dragFrom: -1
                    property int dropAt: -1
                    property var dragRow: null
                    property real startY: 0
                    // the pointer in scene coordinates, so a scroll under a still pointer moves the drop too
                    property point pointer

                    function follow() {
                        if (!dragRow) return
                        const y = mapFromItem(null, pointer.x, pointer.y).y
                        dragRow.dragOffset = y - startY
                        dropAt = Math.max(0, Math.min(count - 1, dragFrom + Math.round((y - startY) / rowStep)))
                    }
                    function finish(commit) {
                        const from = dragFrom, to = dropAt
                        if (dragRow) dragRow.dragOffset = 0
                        dragRow = null
                        dragFrom = -1
                        dropAt = -1
                        if (commit && from >= 0 && to >= 0 && from !== to) App.providers.moveProvider(from, to)
                    }
                    // a drag near the top or bottom of the page scrolls it, faster the nearer the edge
                    Timer {
                        interval: 16
                        repeat: true
                        running: providerOrder.dragFrom >= 0
                        onTriggered: {
                            const y = settingsScroll.mapFromItem(null, providerOrder.pointer.x, providerOrder.pointer.y).y
                            const edge = Ui.sp(48)
                            const step = y < edge ? -(edge - y) / 3
                                       : y > settingsScroll.height - edge ? (y - settingsScroll.height + edge) / 3 : 0
                            if (step === 0) return
                            settingsScroll.contentY = Math.max(0, Math.min(settingsScroll.contentHeight - settingsScroll.height,
                                                                           settingsScroll.contentY + step))
                            providerOrder.follow()
                        }
                    }

                    Repeater {
                        model: App.providers.ordered
                        // one provider: the grip drags it, the arrows move it a step, the switch turns it off
                        delegate: Rectangle {
                            id: providerRow
                            required property var modelData
                            required property int index
                            readonly property bool dragging: providerOrder.dragFrom === index
                            readonly property real shift: {
                                const from = providerOrder.dragFrom, to = providerOrder.dropAt
                                if (from < 0 || dragging) return 0
                                if (from < to && index > from && index <= to) return -providerOrder.rowStep
                                if (from > to && index >= to && index < from) return providerOrder.rowStep
                                return 0
                            }
                            // the place it would take if dropped now
                            readonly property int place: dragging ? providerOrder.dropAt : index + Math.round(shift / providerOrder.rowStep)
                            readonly property bool lastOn: modelData.enabled && providerOrder.enabledCount === 1
                            readonly property bool searchHit: settingsPage.query !== "" && modelData.name.toLowerCase().includes(settingsPage.query)
                            property real dragOffset: 0
                            property var stats: ({})

                            width: providerOrder.width
                            height: providerOrder.rowHeight
                            visible: providersCard.whole || searchHit
                            radius: 12
                            z: dragging ? 2 : 0
                            color: dragging || rowHover.hovered ? Theme.surfaceRaised : Theme.surfaceAlt
                            border.width: 1
                            border.color: dragging ? Theme.accent : Theme.border
                            Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
                            transform: Translate {
                                y: providerRow.dragging ? providerRow.dragOffset : providerRow.shift
                                Behavior on y {
                                    enabled: !providerRow.dragging
                                    NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic }
                                }
                            }

                            function refresh() { stats = App.providers.health(modelData.name) }
                            Component.onCompleted: refresh()
                            onVisibleChanged: if (visible) refresh()
                            Connections {
                                target: App.providers
                                function onHealthChanged() { providerRow.refresh() }
                            }

                            HoverHandler { id: rowHover }

                            Item {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: controls.left }
                                opacity: providerRow.modelData.enabled ? 1 : 0.5
                                Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }

                                Item {
                                    id: gripArea
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                    width: Ui.sp(36)
                                    Grid {
                                        anchors.centerIn: parent
                                        columns: 2
                                        spacing: 3
                                        Repeater {
                                            model: 6
                                            Rectangle {
                                                width: 4; height: 4; radius: 2
                                                color: gripMouse.containsMouse || providerRow.dragging ? Theme.textSecondary : Theme.textMuted
                                            }
                                        }
                                    }
                                    // preventStealing keeps the page's Flickable off a vertical drag
                                    MouseArea {
                                        id: gripMouse
                                        anchors.fill: parent
                                        // a search hides rows, so a move would pass ones out of sight
                                        enabled: providersCard.whole
                                        hoverEnabled: true
                                        preventStealing: true
                                        cursorShape: providerRow.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        onPressed: (mouse) => {
                                            providerOrder.pointer = mapToItem(null, mouse.x, mouse.y)
                                            providerOrder.startY = providerOrder.mapFromItem(null, providerOrder.pointer.x, providerOrder.pointer.y).y
                                            providerRow.dragOffset = 0
                                            providerOrder.dragRow = providerRow
                                            providerOrder.dropAt = providerRow.index
                                            providerOrder.dragFrom = providerRow.index
                                        }
                                        onPositionChanged: (mouse) => {
                                            if (!pressed) return
                                            providerOrder.pointer = mapToItem(null, mouse.x, mouse.y)
                                            providerOrder.follow()
                                        }
                                        onReleased: providerOrder.finish(true)
                                        onCanceled: providerOrder.finish(false)
                                    }
                                }

                                Rectangle {
                                    id: place
                                    readonly property bool first: providerRow.place === providerOrder.firstEnabled
                                    anchors { left: gripArea.right; leftMargin: 2; verticalCenter: parent.verticalCenter }
                                    width: Ui.sp(28); height: width; radius: width / 2
                                    color: first ? Theme.accent : Theme.surface
                                    border.width: 1
                                    border.color: first ? Theme.accent : Theme.border
                                    Text {
                                        anchors.centerIn: parent
                                        text: providerRow.place + 1
                                        color: place.first ? Theme.accentInk : Theme.textSecondary
                                        font.pixelSize: Ui.sp(Theme.compactSize)
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Column {
                                    anchors { left: place.right; leftMargin: 12; right: parent.right; rightMargin: 8
                                              verticalCenter: parent.verticalCenter }
                                    spacing: 2
                                    Row {
                                        spacing: 8
                                        Text {
                                            text: providerRow.searchHit ? Ui.marked(providerRow.modelData.name, settingsPage.query)
                                                                        : providerRow.modelData.name
                                            textFormat: providerRow.searchHit ? Text.StyledText : Text.PlainText
                                            color: Theme.textPrimary
                                            font.pixelSize: Ui.sp(Theme.bodySize)
                                            font.weight: Font.DemiBold
                                        }
                                        Chip {
                                            visible: providerRow.index === providerOrder.firstEnabled
                                            anchors.verticalCenter: parent.verticalCenter
                                            compact: true
                                            tint: Theme.accent
                                            label: qsTr("Explore opens here")
                                        }
                                    }
                                    Row {
                                        spacing: 8
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: providerRow.modelData.language
                                            color: Theme.textMuted
                                            font.pixelSize: Ui.sp(Theme.compactSize)
                                        }
                                        Chip {
                                            id: healthChip
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: providerRow.stats.requests > 0
                                            compact: true
                                            tint: providerRow.stats.healthy ? Theme.success : Theme.danger
                                            label: Math.round((providerRow.stats.successRate ?? 0) * 100) + "%"
                                                   + (providerRow.stats.medianMs > 0 ? " · " + qsTr("%1 ms").arg(providerRow.stats.medianMs) : "")
                                            AppToolTip {
                                                visible: healthChip.hovered
                                                text: qsTr("%1 of %2 requests failed this session")
                                                      .arg(providerRow.stats.failures ?? 0)
                                                      .arg(providerRow.stats.requests ?? 0)
                                            }
                                        }
                                    }
                                }
                            }

                            Row {
                                id: controls
                                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                spacing: 4

                                AppSpinner {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: providersCard.testing[providerRow.modelData.name] === true
                                    running: visible
                                    radius: 7
                                    width: Ui.sp(18)
                                    height: Ui.sp(18)
                                }
                                Text {
                                    id: testBadge
                                    readonly property var result: providersCard.tested[providerRow.modelData.name]
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: result !== undefined && providersCard.testing[providerRow.modelData.name] !== true
                                    rightPadding: 6
                                    text: !result ? "" : result.ok ? qsTr("%1 results · %2 ms").arg(result.results).arg(result.elapsedMs)
                                                                   : qsTr("Could not search")
                                    color: result && result.ok ? Theme.textSuccess : Theme.textDanger
                                    font.pixelSize: Ui.sp(Theme.compactSize)
                                    HoverHandler { id: badgeHover }
                                    AppToolTip { text: testBadge.result ? testBadge.result.error : ""; visible: badgeHover.hovered && testBadge.result && !testBadge.result.ok }
                                }

                                IconButton {
                                    size: "small"
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: "search-check"
                                    tip: qsTr("Run a test search")
                                    onClicked: {
                                        const name = providerRow.modelData.name
                                        if (providersCard.testing[name]) return
                                        providersCard.testing = Object.assign({}, providersCard.testing, { [name]: true })
                                        App.providers.testProvider(name)
                                    }
                                }
                                IconButton {
                                    size: "small"
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: "arrow-up"
                                    enabled: providersCard.whole && providerRow.index > 0
                                    opacity: enabled ? 1 : 0.5
                                    tip: qsTr("Move up")
                                    onClicked: App.providers.moveProvider(providerRow.index, providerRow.index - 1)
                                }
                                IconButton {
                                    size: "small"
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: "arrow-down"
                                    enabled: providersCard.whole && providerRow.index < providerOrder.count - 1
                                    opacity: enabled ? 1 : 0.5
                                    tip: qsTr("Move down")
                                    onClicked: App.providers.moveProvider(providerRow.index, providerRow.index + 1)
                                }
                                Item { width: 6; height: 1 }
                                AppSwitch {
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: providerRow.modelData.enabled
                                    // Explore needs one provider, so the last one on stays on
                                    enabled: !providerRow.lastOn
                                    onClicked: App.providers.setProviderEnabled(providerRow.modelData.name, checked)
                                    AppToolTip {
                                        visible: parent.hovered
                                        text: parent.checked ? qsTr("Turn off") : qsTr("Turn on")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            SettingsCard {
                id: keysCard
                title: qsTr("Keyboard shortcuts")
                category: "shortcuts"
                property string recording: ""
                property bool adding: false
                // read once: each read of App.shortcuts.actions builds the list anew
                readonly property var actions: App.shortcuts.actions
                function startsGroup(index) { return index === 0 || actions[index - 1].group !== actions[index].group }
                // the rail's jump list: each group's name and first row
                readonly property var sections: actions.reduce((found, action, index) =>
                    startsGroup(index) ? found.concat([{ title: groupName(action.group), index: index }]) : found, [])
                // groups say where keys work
                function groupName(group) {
                    return group === "player" ? qsTr("Player") : group === "explore" ? qsTr("Explore") : qsTr("Everywhere")
                }
                onRecordingChanged: {
                    Ui.recordingKey = recording !== ""
                    if (recording !== "") keyCatcher.forceActiveFocus()
                    else adding = false
                }
                function removeKey(action, key) {
                    const before = App.shortcuts.bindings[action] ?? []
                    App.shortcuts.restore({ [action]: before.filter(kept => kept !== key) })
                    Ui.offerUndo(qsTr("Removed %1 from “%2”.").arg(settingsPage.keyLabel(key)).arg(names[action] ?? action),
                                 () => App.shortcuts.restore({ [action]: before }))
                }
                function take(key) {
                    const action = recording, before = App.shortcuts.bindings
                    const owner = App.shortcuts.actionFor(key, App.shortcuts.groupOf(action))
                    if (adding) App.shortcuts.addKey(action, key)
                    else App.shortcuts.bind(action, key)
                    if (owner === "" || owner === action) return
                    // a key that works everywhere can leave the player and Explore both
                    const after = App.shortcuts.bindings, changed = {}
                    for (const id in before)
                        if (String(before[id]) !== String(after[id])) changed[id] = before[id]
                    Ui.offerUndo(qsTr("Moved %1 from “%2”.").arg(settingsPage.keyLabel(key)).arg(names[owner] ?? owner),
                                 () => App.shortcuts.restore(changed))
                }
                readonly property var names: ({
                    playPause: qsTr("Play or pause"),
                    seekBack: App.settings.seekShort === 1 ? qsTr("Back 1 second") : qsTr("Back %1 seconds").arg(App.settings.seekShort),
                    seekForward: App.settings.seekShort === 1 ? qsTr("Forward 1 second") : qsTr("Forward %1 seconds").arg(App.settings.seekShort),
                    skipBack: App.settings.seekLong === 1 ? qsTr("Back 1 second") : qsTr("Back %1 seconds").arg(App.settings.seekLong),
                    skipForward: App.settings.seekLong === 1 ? qsTr("Forward 1 second") : qsTr("Forward %1 seconds").arg(App.settings.seekLong),
                    previousEpisode: qsTr("Previous episode"),
                    nextEpisode: qsTr("Next episode"),
                    previousPlaylist: qsTr("Previous playlist"),
                    nextPlaylist: qsTr("Next playlist"),
                    previousChapter: qsTr("Previous chapter"),
                    nextChapter: qsTr("Next chapter"),
                    subtitlesEarlier: qsTr("Subtitles earlier"),
                    subtitlesLater: qsTr("Subtitles later"),
                    audioEarlier: qsTr("Audio earlier"),
                    audioLater: qsTr("Audio later"),
                    volumeUp: qsTr("Volume up"),
                    volumeDown: qsTr("Volume down"),
                    mute: qsTr("Mute"),
                    faster: qsTr("Faster"),
                    slower: qsTr("Slower"),
                    doubleSpeed: qsTr("Double speed"),
                    skipSegment: qsTr("Skip opening or ending"),
                    fullscreen: qsTr("Fullscreen"),
                    pip: qsTr("Picture-in-picture"),
                    leave: qsTr("Exit fullscreen or picture-in-picture"),
                    subtitles: qsTr("Show or hide subtitles"),
                    danmaku: qsTr("Show or hide danmaku"),
                    frameStep: qsTr("Next frame"),
                    frameBackStep: qsTr("Previous frame"),
                    deband: qsTr("Deband on or off"),
                    debandFull: qsTr("Deband at full strength"),
                    upscalerAnime4k: qsTr("Upscaler: %1").arg("Anime4K"),
                    upscalerAnimeJaNai: qsTr("Upscaler: %1").arg("AnimeJaNai"),
                    upscalerVsr: qsTr("Upscaler: %1").arg("VSR"),
                    upscalerArtCnn: qsTr("Upscaler: %1").arg("ArtCNN C4F32"),
                    upscalerArtCnnFast: qsTr("Upscaler: %1").arg("ArtCNN C4F16"),
                    upscalerOff: qsTr("Upscaler off"),
                    toggleWatched: qsTr("Mark watched or unwatched"),
                    abLoop: qsTr("A-B loop"),
                    panel: qsTr("Player settings"),
                    playlist: qsTr("Playlist"),
                    title: qsTr("Now-playing card"),
                    peek: qsTr("Show controls"),
                    screenshot: qsTr("Screenshot"),
                    copyFrame: qsTr("Copy frame"),
                    copyLink: qsTr("Copy video link"),
                    openFile: qsTr("Open file"),
                    openFolder: qsTr("Open folder"),
                    openDownloads: qsTr("Open download folder"),
                    openClipboard: qsTr("Open copied link"),
                    sortLatest: qsTr("Sort by latest"),
                    sortPopular: qsTr("Sort by popular"),
                    sortRated: qsTr("Sort by top rated"),
                    sortAdded: qsTr("Sort by newly added"),
                    sortMenu: qsTr("Sort menu"),
                    filters: qsTr("Go to the filters"),
                    resetFilters: qsTr("Reset filters"),
                    reload: qsTr("Reload"),
                    quickSearch: qsTr("Command palette"),
                    back: qsTr("Back"),
                    forward: qsTr("Forward"),
                    nextPage: qsTr("Next page"),
                    previousPage: qsTr("Previous page"),
                    pageSearch: qsTr("Go to Explore"),
                    pageInfo: qsTr("Go to Details"),
                    pageLibrary: qsTr("Go to Library"),
                    pagePlayer: qsTr("Go to Player"),
                    pageDownloads: qsTr("Go to Downloads"),
                    pageLogs: qsTr("Go to Logs"),
                    pageHistory: qsTr("Go to History"),
                    pageSettings: qsTr("Go to Settings"),
                    bossKey: qsTr("Boss key"),
                    bossScreen: qsTr("Cover screen"),
                    close: qsTr("Close window")
                })

                RowLayout {
                    Layout.fillWidth: true
                    visible: keysCard.whole
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Change replaces an action's keys and Add key gives it one more: click, then press the key. "
                                   + "A key another action has moves here, and Undo puts it back. Esc cancels.")
                        color: Theme.textMuted
                        font.pixelSize: Ui.sp(Theme.captionSize)
                    }
                    AppButton {
                        text: qsTr("Reset all")
                        secondary: true
                        compact: true
                        onClicked: {
                            const before = App.shortcuts.bindings
                            App.shortcuts.resetAll()
                            Ui.offerUndo(qsTr("Reset every shortcut."), () => App.shortcuts.restore(before))
                        }
                    }
                }

                Item {
                    id: keyCatcher
                    Keys.onPressed: (event) => {
                        event.accepted = true
                        if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(event.key)) return
                        if (event.key !== Qt.Key_Escape) keysCard.take(App.shortcuts.keyText(event.key, event.modifiers))
                        keysCard.recording = ""
                    }
                    onActiveFocusChanged: if (!activeFocus) keysCard.recording = ""
                }
                // while a key is being recorded, a click anywhere ends it and does nothing more
                MouseArea {
                    parent: Overlay.overlay
                    anchors.fill: parent
                    visible: keysCard.recording !== ""
                    acceptedButtons: Qt.AllButtons
                    onPressed: keysCard.recording = ""
                }

                Repeater {
                    id: keysRepeater
                    model: keysCard.actions
                    delegate: ColumnLayout {
                        id: keyRow
                        required property var modelData
                        required property int index
                        readonly property var keys: App.shortcuts.bindings[modelData.id] ?? []
                        readonly property string name: keysCard.names[modelData.id] ?? modelData.id
                        readonly property bool searchHit: settingsPage.query !== ""
                            && (name.toLowerCase().includes(settingsPage.query)
                                || keys.some(key => settingsPage.keyLabel(key).toLowerCase().includes(settingsPage.query)))
                        readonly property string groupName: keysCard.groupName(modelData.group)
                        visible: keysCard.whole || searchHit
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            // headings only on the whole list, since a search lists its matches alone
                            visible: keysCard.whole && keysCard.startsGroup(keyRow.index)
                            Layout.topMargin: keyRow.index === 0 ? 0 : 14
                            text: keyRow.groupName
                            color: Theme.textPrimary
                            font.pixelSize: Ui.sp(Theme.bodySize)
                            font.bold: true
                            Accessible.role: Accessible.Heading
                            Accessible.name: text
                        }
                        LabeledRow {
                            label: keyRow.name
                            highlight: keyRow.searchHit ? settingsPage.query : ""
                            Item {
                                // one column for the usual one or two keys, wider when an action has more
                                Layout.preferredWidth: Math.max(Ui.sp(190), chipRow.implicitWidth, keyContent.implicitWidth)
                                implicitHeight: Math.max(keyContent.implicitHeight, chipRow.implicitHeight)
                                Text {
                                    id: keyContent
                                    anchors.right: parent.right
                                    visible: keysCard.recording === keyRow.modelData.id || keyRow.keys.length === 0
                                    text: keysCard.recording === keyRow.modelData.id ? qsTr("Press a key…") : qsTr("None")
                                    color: keysCard.recording === keyRow.modelData.id ? Theme.textAccent : Theme.textMuted
                                    font.pixelSize: Ui.sp(Theme.bodySize)
                                }
                                Row {
                                    id: chipRow
                                    anchors.right: parent.right
                                    visible: keysCard.recording !== keyRow.modelData.id && keyRow.keys.length > 0
                                    spacing: 6
                                    Repeater {
                                        model: keyRow.keys
                                        delegate: Chip {
                                            required property string modelData
                                            label: settingsPage.keyLabel(modelData)
                                            compact: true
                                            removable: true
                                            onRemoved: keysCard.removeKey(keyRow.modelData.id, modelData)
                                        }
                                    }
                                }
                            }
                            Item {
                                implicitWidth: resetButton.implicitWidth
                                implicitHeight: resetButton.implicitHeight
                                IconButton {
                                    id: resetButton
                                    size: "small"
                                    visible: keyRow.modelData.custom
                                    iconName: "refresh-cw"
                                    tip: qsTr("Reset to default")
                                    onClicked: App.shortcuts.reset(keyRow.modelData.id)
                                }
                            }
                            IconButton {
                                readonly property bool cancelling: keysCard.recording === keyRow.modelData.id && keysCard.adding
                                size: "small"
                                iconName: cancelling ? "x" : "plus"
                                tip: cancelling ? qsTr("Cancel") : qsTr("Add key")
                                onClicked: {
                                    const id = keyRow.modelData.id
                                    keysCard.recording = keysCard.recording === id ? "" : id
                                    keysCard.adding = keysCard.recording === id
                                }
                            }
                            IconButton {
                                readonly property bool cancelling: keysCard.recording === keyRow.modelData.id && !keysCard.adding
                                size: "small"
                                iconName: cancelling ? "x" : "pencil"
                                tip: cancelling ? qsTr("Cancel") : qsTr("Change")
                                onClicked: {
                                    const id = keyRow.modelData.id
                                    keysCard.recording = keysCard.recording === id ? "" : id
                                    keysCard.adding = false
                                }
                            }
                        }
                    }
                }
            }

            SettingsCard {
                title: qsTr("About")
                category: "system"

                SettingRow {
                    label: qsTr("Version")
                    sublabel: App.version
                    AppButton {
                        text: App.updateChecking ? qsTr("Checking…") : qsTr("Check now")
                        secondary: true
                        compact: true
                        enabled: !App.updateChecking
                        onClicked: App.checkForUpdatesNow()
                    }
                }

                SettingRow {
                    shown: App.updateVersion !== ""
                    label: qsTr("Version %1 is available").arg(App.updateVersion)
                    AppButton {
                        text: qsTr("Release notes")
                        compact: true
                        onClicked: Qt.openUrlExternally(App.updateUrl)
                    }
                    AppButton {
                        text: qsTr("Skip this version")
                        secondary: true
                        compact: true
                        onClicked: App.dismissUpdate()
                    }
                }

                SettingRow {
                    label: qsTr("Check for updates at start-up")
                    sublabel: qsTr("Looks for a newer release on GitHub")
                    AppSwitch { checked: App.settings.updateCheck; onToggled: App.settings.updateCheck = checked }
                }

                SettingRow {
                    label: qsTr("Tool versions")
                    sublabel: App.toolVersions.split("\n").join(" · ")
                    AppButton {
                        text: qsTr("Copy")
                        secondary: true
                        compact: true
                        onClicked: App.copyToClipboard(App.diagnostics())
                    }
                }
            }

            SettingsCard {
                title: qsTr("Windows")
                category: "system"

                SettingRow {
                    label: qsTr("New episode notifications")
                    sublabel: qsTr("A Windows notification for new episodes; the bell lists them either way")
                    AppSwitch { checked: App.settings.episodeNotifications; onToggled: App.settings.episodeNotifications = checked }
                }

                SettingRow {
                    label: qsTr("Open with for video files")
                    sublabel: qsTr("Adds this app to Open with for MP4, MKV, AVI, WebM and MOV; Windows picks the default")
                    AppSwitch { checked: App.openWith; onToggled: App.openWith = checked }
                }
            }

            SettingsCard {
                title: qsTr("History")
                category: "system"

                SettingRow {
                    id: historyRow
                    label: qsTr("History keeps")
                    sublabel: qsTr("The oldest shows leave History past this")
                    options: Ui.historyLimits.map(limit => Ui.historyLimitText(limit))
                    AppComboBox {
                        Layout.preferredWidth: settingsPage.fit(implicitWidth)
                        model: historyRow.options
                        currentIndex: Ui.historyLimits.indexOf(App.library.historyLimit)
                        onActivated: index => {
                            Ui.setHistoryLimit(Ui.historyLimits[index])
                            // an Undo sets the limit back, which a broken binding would not show
                            currentIndex = Qt.binding(() => Ui.historyLimits.indexOf(App.library.historyLimit))
                        }
                    }
                }
            }

            SettingsCard {
                title: qsTr("Network")
                category: "system"

                SettingRow {
                    label: qsTr("Proxy")
                    sublabel: proxyField.problem !== "" ? proxyField.problem
                            : App.settings.proxy === "" ? qsTr("Applies to providers, the downloader and mpv")
                            : App.settings.proxyEnabled ? qsTr("On") : qsTr("Off (address kept)")
                    AppTextField {
                        id: proxyField
                        readonly property string problem: settingsPage.proxyProblem(text)
                        text: App.settings.proxy
                        placeholderText: qsTr("http://127.0.0.1:7890")
                        showClearButton: true
                        Layout.preferredWidth: settingsPage.controlWidth
                        onEditingFinished: if (problem === "") App.settings.proxy = text
                        onTextChanged: if (text === "" && App.settings.proxy !== "") App.settings.proxy = ""
                    }
                    AppSwitch {
                        enabled: App.settings.proxy !== ""
                        checked: App.settings.proxyEnabled && App.settings.proxy !== ""
                        onToggled: App.settings.proxyEnabled = checked
                    }
                }

                SettingRow {
                    label: qsTr("Accept untrusted certificates")
                    sublabel: qsTr("Connects to stream hosts whose certificates Windows does not trust; sign-ins are always checked")
                    AppSwitch { checked: App.settings.lenientTls; onToggled: App.settings.lenientTls = checked }
                }
            }

            SettingsCard {
                title: qsTr("Tools")
                category: "system"

                SettingRow {
                    label: qsTr("Use yt-dlp")
                    sublabel: App.ytdlpBusy ? qsTr("Working…") : App.ytdlpStatus
                    AppButton {
                        text: qsTr("Update")
                        secondary: true
                        compact: true
                        enabled: !App.ytdlpBusy
                        onClicked: App.updateYtdlp()
                    }
                    AppSwitch { checked: App.settings.mpvYtdlEnabled; onToggled: App.settings.mpvYtdlEnabled = checked }
                }

                // YouTube challenges need a JavaScript runtime; yt-dlp finds only Deno itself
                SettingRow {
                    enabled: App.settings.mpvYtdlEnabled
                    reason: qsTr("Needs Use yt-dlp")
                    label: qsTr("JavaScript runtime")
                    sublabel: App.jsRuntimeBusy ? qsTr("Looking…")
                            : App.jsRuntime !== "" ? Ui.nativePath(App.jsRuntime)
                            : qsTr("None found. yt-dlp needs Deno 2.3+ or Node 22+ for YouTube")
                    AppButton {
                        text: qsTr("Find")
                        secondary: true
                        compact: true
                        enabled: !App.jsRuntimeBusy
                        onClicked: App.findJsRuntime()
                    }
                    AppButton {
                        text: qsTr("Browse")
                        secondary: true
                        compact: true
                        enabled: !App.jsRuntimeBusy
                        onClicked: runtimeDialog.open()
                    }
                }

                SettingRow {
                    shown: App.settings.animeJaNaiBuilt
                    label: qsTr("AnimeJaNai")
                    sublabel: App.settings.animeJaNaiDir !== "" ? Ui.nativePath(App.settings.animeJaNaiDir)
                            : qsTr("Folder of the unpacked AnimeJaNai package, for AI upscaling. "
                                   + "Needs a libmpv built with its filter")
                    AppButton {
                        text: qsTr("Browse")
                        secondary: true
                        compact: true
                        onClicked: animeJaNaiDialog.open()
                    }
                }

                SettingRow {
                    label: qsTr("Verbose mpv log")
                    sublabel: qsTr("Logs all of mpv's output as Debug lines, not only its errors and warnings")
                    AppSwitch { checked: App.settings.mpvVerbose; onToggled: App.settings.mpvVerbose = checked }
                }
            }

            SettingsCard {
                id: storageCard
                title: qsTr("Storage")
                category: "system"

                SettingRow {
                    label: qsTr("Cached covers, danmaku and subtitles")
                    sublabel: App.cacheBytes < 0 ? qsTr("Measuring…") : Qt.locale().formattedDataSize(App.cacheBytes)
                    AppButton {
                        text: qsTr("Clear")
                        secondary: true
                        compact: true
                        enabled: App.cacheBytes > 0
                        onClicked: App.clearCache()
                    }
                }

                SettingBlock {
                    label: qsTr("Folders")
                    options: [qsTr("Data folder"), qsTr("mpv folder"), "mpv.conf", "settings.ini"]
                    CardHint { text: qsTr("The data folder holds your settings, library, logs and mpv's configuration.") }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        AppButton { text: qsTr("Data folder"); secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir)) }
                        AppButton { text: qsTr("mpv folder"); secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir + "/mpv")) }
                        AppButton { text: "mpv.conf"; secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.dataDir + "/mpv/mpv.conf")) }
                        AppButton { text: "settings.ini"; secondary: true; onClicked: Qt.openUrlExternally(Ui.fileUrl(App.settings.path)) }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
