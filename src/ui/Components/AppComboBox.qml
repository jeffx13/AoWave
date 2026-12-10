pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

ComboBox {
    id: comboBox

    property int fontSize: Theme.bodySize
    readonly property bool overlay: Ui.inOverlay(comboBox)

    property string placeholderText: ""
    // the placeholder names an action, so the box looks like the button it then is
    property bool placeholderActs: false
    property bool framed: false
    // stands out as one that is not at its usual choice
    property bool set: false
    property string iconName: ""
    // as ChipBack's
    property string use: ""
    // names from other lists it may be handed, so it keeps room and never changes size
    property var alsoFits: []
    // index to font family, so a font list shows each in its own, "" for the app's
    property var previewFont: null
    // index to the picture before its name, such as a site's logo
    property var pictureOf: null
    readonly property real pictured: pictureOf ? Ui.sp(26) : 0
    // an entry's index to the key that picks it, which its row ends with
    property var keyHint: null
    // the values picked when the box holds several, each change told by toggled
    property var chosen: null
    signal toggled(var value, bool on)

    // a new list sends the box to its first entry; one as long is the same list in another language
    property int lastCount: 0
    property var kept: null
    onCountChanged: {
        kept = count > 0 && count === lastCount ? currentIndex : null
        lastCount = count
    }
    onModelChanged: if (kept !== null) MainWindow.setEntry(comboBox, kept)

    readonly property bool searchable: count > 12
    // one entry is no choice, so a press picks it without opening a list
    readonly property bool lone: count === 1 && !chosen
    readonly property bool settled: lone && currentIndex === 0
    function show() {
        if (!lone) list.open()
        else if (!settled) MainWindow.pickEntry(comboBox, 0)
    }
    function focusedItem() { return Window.activeFocusItem }
    readonly property var chosenNames: {
        const names = []
        for (let i = 0; chosen && i < count; ++i)
            if (chosen.includes(valueAt(i))) names.push(textAt(i))
        return names
    }
    readonly property bool namesFit: { void entryMetrics.font; return entryMetrics.advanceWidth(chosenNames.join(", ")) <= availableWidth }
    readonly property bool blank: placeholderText !== "" && (chosen ? chosenNames.length === 0 : currentIndex < 0)
    readonly property string shownText: blank ? placeholderText
                                      : chosen ? (namesFit ? chosenNames.join(", ") : qsTr("%1 selected").arg(chosenNames.length))
                                      : displayText
    readonly property string rowLabel: Ui.labelOf(comboBox)
    Accessible.name: rowLabel || shownText
    Accessible.description: rowLabel ? shownText : ""

    readonly property int sidePadding: Ui.sp(12)
    // the chevron, its margin and a gap before the text
    readonly property int indicatorSpace: Ui.sp(15) + sidePadding + Ui.sp(7)
    readonly property color ink: (background as ChipBack)?.ink ?? Theme.textPrimary

    readonly property real longestEntry: {
        void entryMetrics.font.pixelSize;
        void comboBox.model;
        let widest = Math.max(entryMetrics.advanceWidth(comboBox.placeholderText), chosen ? 0 : entryMetrics.advanceWidth(comboBox.shownText));
        for (let i = 0; i < comboBox.count; ++i)
            widest = Math.max(widest, entryMetrics.advanceWidth(comboBox.textAt(i)));
        for (const name of comboBox.alsoFits) widest = Math.max(widest, entryMetrics.advanceWidth(name));
        return widest;
    }
    FontMetrics {
        id: entryMetrics
        font.family: Ui.fontFamily
        font.pixelSize: Ui.tp(comboBox.fontSize)
    }

    implicitWidth: widthFor(longestEntry)
    function widthFor(words) { return Math.ceil(words) + sidePadding + leftPadding + rightPadding }
    // the least that shows its present entry whole
    readonly property real leastWidth: Math.min(implicitWidth, widthFor(entryMetrics.advanceWidth(shownText)))
    implicitHeight: Ui.controlHeight
    // set here rather than on the text, so the style's own padding is not added on top
    leftPadding: sidePadding + pictured
    rightPadding: indicatorSpace
    focusPolicy: settled ? Qt.NoFocus : Qt.TabFocus
    Layout.minimumWidth: Math.min(implicitWidth, Ui.sp(100))
    font.family: Ui.fontFamily
    font.pixelSize: Ui.tp(fontSize)
    enabled: count > 0
    opacity: enabled ? 1 : 0.55

    // the list acts on a press, and the box would pick again or reopen as that key is let go
    property int taken: 0
    Keys.onReleased: event => {
        event.accepted = event.key === taken
        taken = 0
    }
    // a letter or an arrow on a long list opens it, where the box itself would pick an entry at once
    Keys.onPressed: event => {
        taken = 0
        if (popup.visible) return list.take(event)
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || (lone && event.key === Qt.Key_Space)) {
            taken = event.key
            event.accepted = true
            // a held Enter has just picked, and would open the list again
            if (!event.isAutoRepeat) show()
            return
        }
        if (!searchable) return
        const letter = list.isLetter(event)
        if (!letter && event.key !== Qt.Key_Down && event.key !== Qt.Key_Up) return
        event.accepted = true
        list.open()
        if (letter) {
            typed.text = event.text
            list.find()
        }
    }

    HoverHandler { enabled: !comboBox.settled; cursorShape: Qt.PointingHandCursor }
    MouseArea {
        anchors.fill: parent
        enabled: comboBox.lone
        cursorShape: undefined
        onClicked: comboBox.show()
    }

    Picture {
        x: comboBox.sidePadding
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(19)
        height: width
        source: {
            // another list can have another entry at the same place
            void comboBox.displayText
            return comboBox.pictureOf && comboBox.currentIndex >= 0 ? comboBox.pictureOf(comboBox.currentIndex) : ""
        }
        sourceSize: Qt.size(64, 64)
        mipmap: true
    }
    indicator: AppIcon {
        visible: !comboBox.lone
        x: comboBox.width - width - comboBox.sidePadding
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron-down"
        size: Ui.sp(15)
        color: comboBox.ink
        opacity: 0.7
        rotation: comboBox.down ? 180 : 0
        Behavior on rotation {
            NumberAnimation {
                duration: Theme.dur(150)
                easing.type: Easing.OutCubic
            }
        }
    }

    // the box closes its list when focus goes anywhere but its contentItem, so the typed text is that
    contentItem: TextInput {
        id: typed
        // disabled until typed into, so a press goes to the box
        enabled: false
        clip: true
        verticalAlignment: TextInput.AlignVCenter
        font: fieldText.font
        color: comboBox.ink
        selectionColor: comboBox.overlay ? Theme.overlaySelection : Theme.selection
        selectedTextColor: color
        Accessible.name: comboBox.rowLabel
        onTextEdited: list.find()
        Keys.onPressed: event => list.take(event)
        // the box opens and closes its list as Space is let go
        Keys.onReleased: event => event.accepted = true

        Text {
            id: fieldText
            anchors.fill: parent
            visible: typed.text === "" && typed.preeditText === ""
            text: comboBox.shownText
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            font.family: Ui.fontFamily
            font.pixelSize: Ui.tp(comboBox.fontSize)
            color: comboBox.ink
            opacity: comboBox.blank && !comboBox.placeholderActs || typed.enabled ? 0.75 : 1
        }
        HoverHandler { enabled: typed.enabled; cursorShape: Qt.IBeamCursor }
    }

    background: ChipBack {
        held: comboBox.popup.visible
        picked: comboBox.set
        use: comboBox.use
        hovered: comboBox.hovered && !comboBox.settled
        FocusRing { shown: comboBox.visualFocus }
    }

    Tip {
        visible: comboBox.hovered && !comboBox.down && (fieldText.truncated || (!!comboBox.chosen && !comboBox.namesFit))
        text: comboBox.chosen && !comboBox.namesFit ? comboBox.chosenNames.join(", ") : comboBox.shownText
    }

    popup: AppPopup {
        id: list

        // rows are the matches, closest first; at is the one Enter picks
        property var rows: []
        property int at: -1
        property var names: []
        readonly property int rowHeight: Ui.sp(34)
        property bool above: false
        property int fits: 9
        property bool fromRight: false
        property Item before: null
        property bool byKey: false

        function isLetter(event) {
            return /^[^\s\x00-\x1f\x7f]/.test(event.text)
                   && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        }
        function plain(text) {
            return String(text).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
        }
        // 0 the whole name, 1 its start, 2 a word's start, 3 anywhere, 4 each word somewhere; else nothing
        function fit(name, text) {
            const found = name.indexOf(text)
            if (found > 0) return /[\s(_-]/.test(name[found - 1]) ? 2 : 3
            if (found === 0) return name === text ? 0 : 1
            return text.split(/\s+/).every(word => name.includes(word)) ? 4 : undefined
        }
        function find() {
            const text = plain(typed.text.trim())
            const ticked = row => !!comboBox.chosen && comboBox.chosen.includes(comboBox.valueAt(row))
            const all = names.map((name, row) => row).sort((a, b) => ticked(b) - ticked(a) || a - b)
            let found = []
            // a typo drops trailing letters until something fits, so there is always a closest
            for (let length = text.length; length > 0 && found.length === 0; --length) {
                const head = text.slice(0, length)
                found = all.map(row => ({ row: row, fit: fit(names[row], head) })).filter(entry => entry.fit !== undefined)
            }
            found.sort((a, b) => a.fit - b.fit || a.row - b.row)
            rows = text === "" ? all : found.map(entry => entry.row)
            at = text === "" ? Math.max(0, comboBox.chosen ? 0 : comboBox.currentIndex) : 0
            view.positionViewAtIndex(at, text === "" ? ListView.Center : ListView.Beginning)
        }
        function step(by) {
            at = Math.max(0, Math.min(rows.length - 1, at + by))
            view.positionViewAtIndex(at, ListView.Contain)
        }
        function pick(row) {
            if (row === undefined) return
            if (comboBox.chosen) {
                comboBox.toggled(comboBox.valueAt(row), !comboBox.chosen.includes(comboBox.valueAt(row)))
                typed.selectAll()
                return
            }
            close()
            MainWindow.pickEntry(comboBox, row)
        }
        function take(event) {
            const moves = { [Qt.Key_Down]: 1, [Qt.Key_Up]: -1, [Qt.Key_PageDown]: fits - 1, [Qt.Key_PageUp]: 1 - fits }
            if (typed.text === "") Object.assign(moves, { [Qt.Key_Home]: -rows.length, [Qt.Key_End]: rows.length })
            if (event.key in moves) {
                step(moves[event.key])
            } else if (event.key === Qt.Key_Escape || (event.key === Qt.Key_Tab && typed.text === "")) {
                close()
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab
                       || (event.key === Qt.Key_Space && !comboBox.searchable)) {
                if (!event.isAutoRepeat) pick(rows[at])
            } else if (!comboBox.searchable && isLetter(event)) {
                // a short list has hint keys; any other letter goes to the next entry starting with it
                const letter = event.text.toLowerCase()
                const keyed = comboBox.keyHint ? rows.find(row => comboBox.keyHint(row).toLowerCase() === letter) : undefined
                const next = rows.map((row, i) => (at + 1 + i) % rows.length).find(i => names[rows[i]].startsWith(letter))
                if (keyed !== undefined) pick(keyed)
                else if (next !== undefined) step(next - at)
            } else {
                return
            }
            comboBox.taken = event.key
            event.accepted = true
        }

        readonly property real lower: overlay ? 0 : Ui.hang
        x: fromRight ? comboBox.width - width : 0
        y: above ? -height - 4 : comboBox.height + 4 + lower
        // wide enough for the longest entry; names in their own fonts run wider, hence 1.1
        width: Math.max(comboBox.width, Math.min(Math.ceil(comboBox.longestEntry * (comboBox.previewFont ? 1.1 : 1))
                                                 + 24 + padding * 2 + Ui.sp(Theme.scrollbarGutter)
                                                 + (comboBox.chosen || comboBox.keyHint ? Ui.sp(32) : 0) + comboBox.pictured,
                                                 Ui.appWidth > 0 ? Ui.appWidth - margins * 2 : comboBox.width))
        margins: 12
        padding: 6
        toggledByParent: true

        onAboutToShow: {
            const place = comboBox.mapToItem(null, 0, 0)
            const edges = margins + 4 + lower + padding * 2
            const below = Ui.appHeight - place.y - comboBox.height - edges
            above = below < Math.min(comboBox.count, 9) * rowHeight && place.y - edges > below
            fits = Math.max(1, Math.min(9, Math.floor((above ? place.y - edges : below) / rowHeight)))
            fromRight = place.x + width > Ui.appWidth - margins
            names = Array.from({ length: comboBox.count }, (entry, row) => plain(comboBox.textAt(row)))
            typed.clear()
            find()
            before = comboBox.focusedItem()
            byKey = comboBox.visualFocus
            typed.enabled = comboBox.searchable;
            // focus stays off the list, whose first row would take the keys
            (comboBox.searchable ? typed : comboBox).forceActiveFocus(Qt.PopupFocusReason)
        }
        // after the box has put its current entry at the top
        onVisibleChanged: if (visible) Qt.callLater(() => view.positionViewAtIndex(at, ListView.Center))
        onAboutToHide: {
            const held = comboBox.activeFocus
            typed.clear()
            typed.focus = false
            typed.enabled = false
            if (held && before) before.forceActiveFocus(byKey ? Qt.TabFocusReason : Qt.PopupFocusReason)
            before = null
        }

        contentItem: ListView {
            id: view
            Place.over: list.overlay
            implicitHeight: Math.min(list.rows.length, list.fits) * list.rowHeight
            model: list.visible ? list.rows : []
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: AppScrollBar { id: bar }

            // the mouse, not rows that move under it, changes what Enter picks
            HoverHandler {
                property point last: Qt.point(-1, -1)
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: last = Qt.point(-1, -1)
                onPointChanged: {
                    const now = point.scenePosition
                    const moved = last.x >= 0 && (now.x !== last.x || now.y !== last.y)
                    last = now
                    const under = moved ? view.indexAt(view.width / 2, point.position.y + view.contentY) : -1
                    if (under >= 0) list.at = under
                }
            }

            delegate: ItemDelegate {
                id: entry
                required property int modelData
                required property int index
                readonly property bool lit: index === list.at
                readonly property bool on: comboBox.chosen ? comboBox.chosen.includes(comboBox.valueAt(modelData))
                                                           : modelData === comboBox.currentIndex

                width: view.width - (bar.size < 1 ? Ui.sp(Theme.scrollbarGutter) : 0)
                height: list.rowHeight
                padding: 0
                hoverEnabled: false
                focusPolicy: Qt.NoFocus
                text: comboBox.textAt(modelData)
                onClicked: list.pick(modelData)

                contentItem: RowLayout {
                    spacing: 10
                    Loader {
                        active: !!comboBox.chosen
                        visible: active
                        Layout.leftMargin: 12
                        sourceComponent: AppCheckBox {
                            focusPolicy: Qt.NoFocus
                            // a click ticks the box by itself, and the owner may refuse the change
                            onClicked: { list.pick(entry.modelData); checked = entry.on }
                            Binding on checked { value: entry.on }
                        }
                    }
                    Picture {
                        visible: !!comboBox.pictureOf
                        Layout.leftMargin: 12
                        Layout.preferredWidth: Ui.sp(19)
                        Layout.preferredHeight: Ui.sp(19)
                        source: comboBox.pictureOf ? comboBox.pictureOf(entry.modelData) : ""
                        sourceSize: Qt.size(64, 64)
                        mipmap: true
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.leftMargin: comboBox.chosen || comboBox.pictureOf ? 0 : 12
                        Layout.rightMargin: hintText.visible ? 0 : 12
                        text: entry.text
                        elide: Text.ElideRight
                        color: ground.ink
                        font.family: (comboBox.previewFont && comboBox.previewFont(entry.modelData)) || Ui.fontFamily // uilint: ok a font list shows each font
                        font.pixelSize: Ui.tp(comboBox.fontSize)
                        verticalAlignment: Text.AlignVCenter
                    }
                    Text {
                        id: hintText
                        Layout.rightMargin: 12
                        visible: text !== ""
                        text: comboBox.keyHint ? comboBox.keyHint(entry.modelData) : ""
                        color: ground.ink
                        opacity: 0.75
                        font.family: Ui.fontFamily
                        font.pixelSize: Ui.tp(Theme.metadataSize)
                    }
                }

                background: MenuRow { id: ground; hot: entry.lit; on: entry.on && !comboBox.chosen }
            }
        }
    }
}
