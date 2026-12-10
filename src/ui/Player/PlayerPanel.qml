pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Popup {
    id: panel
    required property MpvPlayer player
    // what the control bar takes of the bottom
    property real footRoom: 0
    visible: false
    modal: false
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    signal editorReleased()
    // a key nothing in the panel wanted, for the player
    signal keyUnused(var event)
    signal keyLetGo(var event)
    function passOn(event) {
        const held = contentItem.Window.activeFocusItem
        return !(held instanceof TextInput || held instanceof TextEdit)
               && event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab && event.key !== Qt.Key_Escape
    }

    readonly property var groups: [
        { id: "quick", icon: "quick", label: qsTr("Quick"), pages: [{ id: "quick" }] },
        { id: "source", icon: "layers", label: qsTr("Source"), pages: [{ id: "servers" }] },
        { id: "audio", icon: "audio-lines", label: qsTr("Audio"), pages: [{ id: "audio" }] },
        { id: "subtitles", icon: "captions", label: qsTr("Subtitles"), pages: [
            { id: "subs",      label: qsTr("Tracks") },
            { id: "sublist",   label: qsTr("List") },
            { id: "subsearch", label: qsTr("Search") },
            { id: "substyle",  label: qsTr("Style") } ] },
        { id: "danmaku", icon: "danmaku", label: qsTr("Danmaku"), pages: [
            { id: "danmaku",     label: qsTr("Settings") },
            { id: "danmakulist", label: qsTr("List") },
            { id: "danmakufind", label: qsTr("Find") } ] },
        { id: "picture", icon: "image", label: qsTr("Picture"), pages: [
            { id: "picture", label: qsTr("Look") },
            { id: "frame",   label: qsTr("Frame") } ] },
        { id: "playback", icon: "play-circle", label: qsTr("Playback"), pages: [
            { id: "general", label: qsTr("General") },
            { id: "skip",    label: qsTr("Skip") } ] }
    ]

    property string activeTabId: "quick"
    readonly property int activeGroupIndex: groups.findIndex(group => group.pages.some(page => page.id === activeTabId))
    readonly property var activeGroup: groups[Math.max(0, activeGroupIndex)]
    property var lastPageOfGroup: ({})
    function openGroup(at) {
        const group = groups[at]
        if (group) activeTabId = lastPageOfGroup[group.id] ?? group.pages[0].id
    }
    function step(by) {
        // the engine has no flatMap
        const pages = [].concat(...groups.map(group => group.pages.map(page => page.id)))
        activeTabId = pages[(pages.indexOf(activeTabId) + by + pages.length) % pages.length]
    }
    // count beside the group's name; for danmaku, those left once filtered
    readonly property int count: activeGroup.id === "danmaku" ? player.danmakuDrawn : activeGroup.id === "subtitles" ? player.subtitles.count : 0
    onActiveTabIdChanged: {
        // by the page, since activeGroup is still the one before
        const group = groups.find(one => one.pages.some(page => page.id === activeTabId))
        if (group) lastPageOfGroup[group.id] = activeTabId
        if (activeTabId === "subsearch") refreshSearch()
    }

    // shares of the room beside and above it where dragged to, -1 for the middle
    property point spot: {
        const [x, y] = String(App.settings.value("player/panelSpot", "")).split(" ").map(Number)
        return x >= 0 && y >= 0 ? Qt.point(Math.min(1, x), Math.min(1, y)) : Qt.point(-1, -1)
    }
    readonly property bool centred: spot.x < 0
    readonly property real gap: Ui.sp(12)
    // a theme's title may stand out over its upper edge
    readonly property real above: gap + Ui.sp(Theme.look.player.over)
    // how large it is in each of the two places, before the scale, as its edges were pulled
    readonly property var usual: ({ middle: Qt.size(780, 560), corner: Qt.size(500, 560) })
    property var sizes: {
        const read = place => {
            const [across, down] = String(App.settings.value("player/panelSize/" + place, "")).split(" ").map(Number)
            return across > 0 && down > 0 ? Qt.size(across, down) : usual[place]
        }
        return { middle: read("middle"), corner: read("corner") }
    }
    readonly property bool moved: !centred || sizes.middle !== usual.middle || sizes.corner !== usual.corner
    readonly property size least: Qt.size(Ui.sp(400), Ui.sp(300))
    readonly property real roomAcross: Math.max(0, parent.width - gap * 2)
    readonly property real roomDown: Math.max(0, parent.height - footRoom - gap - above)
    function across(place) { return Math.min(roomAcross, Math.max(least.width, Ui.sp(sizes[place].width))) }
    readonly property real narrow: across("corner")
    // the middle of what the control bar leaves, so that subtitles have room below it
    readonly property real middleY: Math.max(above, (parent.height - footRoom - height) / 2)
    width: across(centred ? "middle" : "corner")
    height: Math.min(roomDown, Math.max(least.height, Ui.sp(sizes[centred ? "middle" : "corner"].height)))
    x: Math.round(centred ? (parent.width - width) / 2 : gap + spot.x * Math.max(0, parent.width - width - gap * 2))
    y: Math.round(centred ? middleY : above + spot.y * Math.max(0, parent.height - footRoom - height - gap - above))

    // grip as a share of its width and a distance from its top, and its place as it was picked up
    property point grip
    property point origin
    // it glides to its place, but follows the pointer and the window at once
    property bool settling: false
    Behavior on x { enabled: panel.settling; NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    Behavior on y { enabled: panel.settling; NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    Behavior on width { enabled: panel.settling; NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    Behavior on height { enabled: panel.settling; NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    Timer { id: settled; interval: 200; onTriggered: panel.settling = false }

    function hold(at) {
        settling = false
        origin = spot
        grip = Qt.point((at.x - x) / Math.max(1, width), at.y - y)
    }
    // a direction with no room to move in keeps the share it had
    function share(from, room, now, before = gap) {
        const free = room - gap - before
        return free < 1 && now >= 0 ? now : Math.max(0, Math.min(1, (from - before) / Math.max(1, free)))
    }
    function follow(at) {
        const left = at.x - grip.x * narrow, top = at.y - grip.y, near = Ui.sp(40)
        spot = Math.abs(left + narrow / 2 - parent.width / 2) < near && Math.abs(top - middleY) < near ? Qt.point(-1, -1)
             : Qt.point(share(left, parent.width - narrow, origin.x), share(top, parent.height - footRoom - height, origin.y, above))
    }
    function settle(at) {
        const snap = share => share < 0.06 ? 0 : share > 0.94 ? 1 : share
        settling = true
        settled.restart()
        spot = at.x < 0 ? Qt.point(-1, -1) : Qt.point(snap(at.x), snap(at.y))
        App.settings.setValue("player/panelSpot", centred ? "" : spot.x.toFixed(3) + " " + spot.y.toFixed(3))
    }
    function reset() {
        settle(Qt.point(-1, -1))
        sizes = usual
        for (const place of ["middle", "corner"]) App.settings.setValue("player/panelSize/" + place, "")
    }

    // dx, dy of -1 or 1 pick the pulled edge; centred, the far side moves too with the pointer
    function pull(from, by, dx, dy) {
        const twice = centred ? 2 : 1
        const wide = Math.max(least.width, Math.min(roomAcross, from.width + dx * by.x * twice))
        const tall = Math.max(least.height, Math.min(roomDown, from.height + dy * by.y * twice))
        const place = centred ? "middle" : "corner"
        const next = Object.assign({}, sizes)
        // the direction that is not pulled keeps its size, which a small window may show cut
        next[place] = Qt.size(dx !== 0 ? wide / Ui.uiScale : sizes[place].width, dy !== 0 ? tall / Ui.uiScale : sizes[place].height)
        sizes = next
        if (!centred)
            spot = Qt.point(share(dx < 0 ? from.x + from.width - wide : from.x, parent.width - wide, spot.x),
                            share(dy < 0 ? from.y + from.height - tall : from.y, parent.height - footRoom - tall, spot.y, above))
    }
    function pulled() {
        const place = centred ? "middle" : "corner", size = sizes[place]
        App.settings.setValue("player/panelSize/" + place, Math.round(size.width) + " " + Math.round(size.height))
        if (!centred) App.settings.setValue("player/panelSpot", spot.x.toFixed(3) + " " + spot.y.toFixed(3))
    }

    // faded while comparing, so the whole picture shows
    readonly property real clearOpacity: player.comparing && opened ? 0.25 : 1

    background: PopupBack {
        Place.over: true
        kind: "panel"
        rail: railBox.width
        page: Qt.rect(-panel.x, -panel.y, panel.parent.width, panel.parent.height)
        strength: App.settings.panelOpacity / 100
        opacity: panel.clearOpacity
        Behavior on opacity { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(160); easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.dur(120); easing.type: Easing.InCubic }
    }

    function takeKeys() { railBox.forceActiveFocus(Qt.TabFocusReason) }

    // whether the page shown has a list with a search
    function focusSearch() {
        if (activeTabId === "danmakulist") (danmakuListLoader.item as DanmakuListTab)?.focusSearch()
        else if (activeTabId === "sublist") (linesLoader.item as SubtitleListTab)?.focusSearch()
        else return false
        return true
    }

    function refreshSearch() {
        const search = subtitleSearchLoader.item as SubtitleSearchTab
        if (search) search.refresh()
    }
    onOpened: if (activeTabId === "subsearch") refreshSearch()
    Connections {
        target: App.playlist
        function onCurrentItemChanged() { if (panel.opened && panel.activeTabId === "subsearch") panel.refreshSearch() }
    }

    component HeadSwitch: AppSwitch {
        id: headSwitch
        required property string tip
        Accessible.name: tip
        Loader {
            active: headSwitch.hovered
            sourceComponent: AppToolTip { parent: headSwitch; text: headSwitch.tip; visible: true }
        }
    }

    contentItem: Item {
        Place.over: true
        Keys.onPressed: event => { if (panel.passOn(event)) panel.keyUnused(event) }
        Keys.onReleased: event => { if (panel.passOn(event)) panel.keyLetGo(event) }

        // window shortcuts are blocked behind this popup, so they are repeated here
        Shortcut { enabled: panel.opened; sequences: App.shortcuts.bindings.nextPage; onActivated: panel.step(1) }
        Shortcut { enabled: panel.opened; sequences: App.shortcuts.bindings.previousPage; onActivated: panel.step(-1) }
        opacity: panel.clearOpacity
        Behavior on opacity { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }

        Item {
            id: railBox
            readonly property real edge: Ui.sp(Theme.look.player.rail)
            readonly property real step: Math.min(Ui.sp(70), (height - edge * 2 + Ui.sp(6)) / panel.groups.length)
            readonly property bool named: step >= Ui.sp(56)
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: Ui.sp(named ? 98 : 66)
            Accessible.role: Accessible.PageTabList
            Accessible.name: qsTr("Player settings")
            activeFocusOnTab: true
            Keys.onUpPressed: panel.openGroup(panel.activeGroupIndex - 1)
            Keys.onDownPressed: panel.openGroup(panel.activeGroupIndex + 1)

            Repeater {
                model: panel.groups
                delegate: AbstractButton {
                    id: tab
                    required property var modelData
                    required property int index
                    readonly property bool chosen: index === panel.activeGroupIndex
                    readonly property bool overlay: true
                    width: railBox.named ? railBox.width - Ui.sp(14) : Math.min(Ui.sp(44), railBox.step - Ui.sp(2))
                    height: railBox.named ? railBox.step - Ui.sp(6) : width
                    x: Math.round((railBox.width - width) / 2)
                    y: railBox.edge + index * railBox.step
                    focusPolicy: Qt.NoFocus
                    hoverEnabled: true
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData.label
                    Accessible.selected: chosen
                    onClicked: panel.openGroup(index)
                    background: Skinned { id: tabLook; part: "PanelTab"; control: tab }
                    contentItem: Item {
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - Ui.sp(4)
                            spacing: Ui.sp(3)
                            AppIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                name: tab.modelData.icon
                                filled: tab.chosen
                                size: Ui.sp(railBox.named ? 23 : 20)
                                color: tabLook.skin?.ink ?? Theme.onOverlay
                            }
                            Text {
                                visible: railBox.named
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: tab.modelData.label
                                color: tabLook.skin?.ink ?? Theme.onOverlay
                                font.pixelSize: Ui.tp(Theme.captionSize)
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: Ui.tp(Theme.captionSize)
                            }
                        }
                    }
                    FocusRing { shown: tab.chosen && railBox.activeFocus }
                    Place.pointer: Qt.PointingHandCursor
                    Loader {
                        active: tab.hovered && !tab.down && !railBox.named
                        sourceComponent: AppToolTip {
                            parent: tab
                            x: -width - Ui.sp(12)
                            y: (tab.height - height) / 2
                            text: tab.modelData.label
                            visible: true
                        }
                    }
                }
            }
        }

        ColumnLayout {
            anchors { left: railBox.right; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: Ui.sp(22); rightMargin: Ui.sp(22) }
            spacing: 0

            // also what the panel is moved by
            Item {
                id: head
                Layout.fillWidth: true
                Layout.preferredHeight: Ui.sp(Theme.look.player.head)

                Place.pointer: mover.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                TapHandler { onDoubleTapped: panel.settle(Qt.point(-1, -1)) }
                DragHandler {
                    id: mover
                    target: null
                    readonly property point at: panel.parent.mapFromItem(null, centroid.scenePosition)
                    onActiveChanged: active ? panel.hold(panel.parent.mapFromItem(null, centroid.scenePressPosition)) : panel.settle(panel.spot)
                    onAtChanged: if (active) panel.follow(at)
                }

                RowLayout {
                    id: headRow
                    readonly property bool brief: head.width < Ui.sp(350)
                    anchors { fill: parent; topMargin: Ui.sp(6); rightMargin: -Ui.sp(8) }
                    spacing: Ui.sp(brief ? 6 : 10)
                    Skinned {
                        id: name
                        readonly property string text: panel.activeGroup.label
                        part: "PanelTitle"
                        control: name
                    }
                    Text {
                        Layout.fillWidth: true
                        text: panel.count > 0 ? "%L1".arg(panel.count) : ""
                        color: Theme.onOverlayDim
                        font.pixelSize: Ui.tp(Theme.metadataSize)
                    }
                    AppButton {
                        visible: panel.activeGroup.id === "picture"
                        compact: true
                        secondary: true
                        iconName: "contrast"
                        wordless: headRow.brief
                        text: qsTr("Hold to compare")
                        onPressedChanged: panel.player.comparing = pressed
                        onVisibleChanged: if (!visible && panel.player) panel.player.comparing = false
                    }
                    AppButton {
                        visible: panel.activeTabId === "substyle"
                        compact: true
                        secondary: true
                        iconName: "rotate-ccw"
                        wordless: headRow.brief
                        text: qsTr("Reset")
                        onClicked: {
                            const before = App.settings.resetSubStyle()
                            Ui.offerUndo(qsTr("Subtitle style reset."), () => App.settings.restoreSubStyle(before))
                        }
                    }
                    HeadSwitch {
                        visible: panel.activeGroup.id === "subtitles"
                        tip: qsTr("Show subtitles")
                        enabled: panel.player.subtitles.count > 0
                        checked: panel.player.subtitles.first.trackId !== 0 && panel.player.subtitles.visible
                        // with no track picked, turning on picks one by language
                        onToggled: panel.player.subtitles.toggle()
                    }
                    HeadSwitch {
                        visible: panel.activeGroup.id === "danmaku"
                        tip: qsTr("Show danmaku") + "\n" + qsTr("For this show")
                        enabled: panel.player.hasDanmaku
                        checked: enabled && panel.player.danmakuShown
                        onToggled: panel.player.danmakuShown = checked
                    }
                    IconButton {
                        variant: "overlay"
                        iconName: panel.centred ? "panel-corner" : "panel-middle"
                        tip: panel.centred ? qsTr("Move to the corner") : qsTr("Move to the middle")
                        onClicked: panel.settle(panel.centred ? Qt.point(1, 1) : Qt.point(-1, -1))
                    }
                    IconButton {
                        variant: "overlay"
                        iconName: "x"
                        tip: Ui.tipWithKey(qsTr("Close"), "panel")
                        onClicked: panel.close()
                    }
                }
            }

            Segmented {
                Layout.fillWidth: true
                Layout.bottomMargin: Ui.sp(12)
                visible: panel.activeGroup.pages.length > 1
                parts: panel.activeGroup.pages.length < 2 ? [] : panel.activeGroup.pages.map(page => ({ key: page.id, label: page.label }))
                current: panel.activeTabId
                onPicked: key => panel.activeTabId = key
            }

            Item {
                id: pages
                Layout.fillWidth: true
                Layout.fillHeight: true

                component Page: Loader {
                    required property list<string> ids
                    readonly property bool current: ids.includes(panel.activeTabId)
                    readonly property bool shown: panel.visible && current
                    anchors.fill: parent
                    active: false
                    visible: current
                    onShownChanged: if (shown) active = true
                }

                Page {
                    ids: ["quick"]
                    sourceComponent: QuickTab { player: panel.player; onEditorReleased: panel.editorReleased() }
                }
                Page { ids: ["servers"]; sourceComponent: SourceTab { player: panel.player } }
                Page { ids: ["audio"]; sourceComponent: AudioTab { player: panel.player } }
                Page {
                    ids: ["subs"]
                    sourceComponent: SubtitleTab {
                        player: panel.player
                        onEditorReleased: panel.editorReleased()
                        onSearchRequested: panel.activeTabId = "subsearch"
                    }
                }
                Page {
                    id: linesLoader
                    ids: ["sublist"]
                    sourceComponent: SubtitleListTab {
                        player: panel.player
                        onEditorReleased: panel.editorReleased()
                        onTracksRequested: panel.activeTabId = "subs"
                    }
                }
                Page {
                    id: subtitleSearchLoader
                    ids: ["subsearch"]
                    sourceComponent: SubtitleSearchTab { onEditorReleased: panel.editorReleased() }
                    onLoaded: panel.refreshSearch()
                }
                Page { ids: ["substyle"]; sourceComponent: SubStyleTab {} }
                Page { ids: ["danmaku"]; sourceComponent: DanmakuTab { player: panel.player; onFindRequested: panel.activeTabId = "danmakufind" } }
                Page {
                    id: danmakuListLoader
                    ids: ["danmakulist"]
                    sourceComponent: DanmakuListTab {
                        player: panel.player
                        onEditorReleased: panel.editorReleased()
                        onFindRequested: panel.activeTabId = "danmakufind"
                    }
                }
                Page {
                    ids: ["danmakufind"]
                    sourceComponent: DanmakuFindTab { player: panel.player; onEditorReleased: panel.editorReleased() }
                }
                Page {
                    ids: ["picture", "frame"]
                    sourceComponent: PictureTab { player: panel.player; page: panel.activeTabId }
                }
                Page { ids: ["general"]; sourceComponent: PlaybackTab { player: panel.player; moved: panel.moved; onUsualRequested: panel.reset() } }
                Page {
                    ids: ["skip"]
                    sourceComponent: SkipTab { player: panel.player; onEditorReleased: panel.editorReleased() }
                }
            }
        }

        Repeater {
            model: [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, 1], [1, -1], [-1, 1]]
            delegate: MouseArea {
                id: edge
                required property var modelData
                readonly property int dx: modelData[0]
                readonly property int dy: modelData[1]
                readonly property real thick: Ui.sp(dx !== 0 && dy !== 0 ? 14 : 7)
                property rect from
                property point pressedAt
                x: dx > 0 ? parent.width - width : 0
                y: dy > 0 ? parent.height - height : 0
                width: dx === 0 ? parent.width : thick
                height: dy === 0 ? parent.height : thick
                preventStealing: true
                hoverEnabled: true
                cursorShape: dx === 0 ? Qt.SizeVerCursor : dy === 0 ? Qt.SizeHorCursor : dx === dy ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                onPressed: mouse => {
                    panel.settling = false
                    from = Qt.rect(panel.x, panel.y, panel.width, panel.height)
                    pressedAt = mapToItem(panel.parent, mouse.x, mouse.y)
                }
                onPositionChanged: mouse => {
                    if (!pressed) return
                    const at = mapToItem(panel.parent, mouse.x, mouse.y)
                    panel.pull(from, Qt.point(at.x - pressedAt.x, at.y - pressedAt.y), dx, dy)
                }
                onReleased: panel.pulled()
            }
        }
    }
}
