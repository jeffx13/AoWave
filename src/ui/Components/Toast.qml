import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

Popup {
    id: toast

    property var undoAction: null
    property var commitAction: null
    // Undos stacked into the pending one, and their messages, oldest first
    property int undoCount: 0
    property var undoMessages: []
    property bool closing: false
    property string actionText: ""
    property var action: null
    property var waiting: []
    // what lies at the window's foot: the small player, a corner note
    property real under: 0
    // the theme holds something open that a message would lie on; an Undo comes all the same
    readonly property var look: Theme.look
    readonly property bool held: look.crowded === true
    onHeldChanged: {
        if (!held) {
            if (!visible && waiting.length > 0) present(waiting.shift())
        } else if (current !== null && !current.undo && !closing) {
            waiting.unshift(current)
            hideTimer.stop()
            runOut.stop()
            // or closing would file its button in the bell and tell its caller, as if its time ran out
            current = null
            action = null
            commitAction = null
            close()
        }
    }
    property var current: null
    property real deadline: 0
    property int remaining: 0
    property int full: 1
    property string cover: ""
    NumberAnimation { id: runOut; target: toast; property: "life"; to: 0 } // uilint: ok a countdown, not motion
    // an Undo confirms a change, so it looks done
    readonly property string kind: current === null ? "info" : current.undo ? "done" : current.kind
    // what is left of its time, 1 to 0
    property real life: 1
    readonly property Measures.OfToast way: Theme.look.toast
    readonly property bool stacked: way.stacked === "cover" ? cover !== "" : way.stacked === "always"
    readonly property bool plain: way.plain && !!current?.undo

    // kind is done (the user's act), info (news) or warning; key merges; lasts is a time in ms
    function offerUndo(message, undo, commit, lasts, cover) {
        present({ message: message, header: "", kind: "done", undo: undo, commit: commit || null, lasts: lasts || 5000, cover: cover || "" })
    }
    // passed runs once the button was left alone
    function offer(message, text, action, passed, lasts) {
        present({ message: message, header: "", kind: "info", actionText: text, action: action, commit: passed, lasts: lasts })
    }
    function offerAction(message, header, text, action, key) {
        present({ message: message, header: header, kind: "info", actionText: text, action: action, key: key || "" })
    }
    function show(message, header, kind, key) {
        present({ message: message, header: header, kind: kind || "info", key: key || "" })
    }
    // waiting counts too, so a caller keeps adding up into a keyed toast that has not shown yet
    function showing(key) {
        return key !== "" && ((current !== null && current.key === key && !closing) || waiting.some(e => e.key === key))
    }
    function settle() {
        const commit = commitAction
        undoAction = null
        commitAction = null
        undoCount = 0
        undoMessages = []
        if (commit) commit()
    }

    function duration(entry) {
        if (entry.lasts) return entry.lasts
        let units = 0
        for (const ch of entry.message) units += /[ᄀ-ᇿ⺀-鿿가-힯豈-﫿＀-￯]/.test(ch) ? 2.5 : 1
        const range = entry.action ? [4000, 6000] : entry.kind === "warning" ? [3000, 6000]
                    : entry.kind === "done" ? [1800, 2500] : [1500, 4000]
        return Math.max(range[0], Math.min(range[1], 1500 + 30 * units))
    }
    function startTimer(ms) {
        remaining = ms
        runOut.stop()
        if (hover.hovered) return
        deadline = Date.now() + ms
        hideTimer.interval = ms
        hideTimer.restart()
        runOut.duration = ms
        runOut.from = Math.min(1, ms / Math.max(1, full))
        runOut.start()
    }
    function yields(entry) { return !entry.undo && !entry.action && entry.kind !== "warning" }
    // a warning, or news with a button, that never got its turn goes to the bell
    function drop(entry) {
        if (entry.undo || entry.kind !== "warning" && !(entry.header && entry.action)) return
        const id = App.library.addMessage(entry.header || "", entry.message)
        if (entry.action && id >= 0) Ui.keepBellAction(id, entry.actionText, entry.action)
    }
    function wait(entry) {
        const at = entry.key ? waiting.findIndex(e => e.key === entry.key) : -1
        if (at >= 0) { waiting[at] = entry; return }
        waiting.push(entry)
        while (waiting.length > 3) drop(waiting.shift())
    }
    function display(entry, shown) {
        current = entry
        headerText.text = entry.header || ""
        messageText.text = entry.message
        undoAction = entry.undo || null
        undoCount = undoAction !== null ? 1 : 0
        undoMessages = undoAction !== null ? [entry.message] : []
        commitAction = entry.commit || null
        actionText = entry.actionText || ""
        action = entry.action || null
        cover = entry.cover || ""
        full = duration(entry)
        startTimer(full)
        if (!shown) {
            // no opening says so here, and the next Undo stacks onto this one
            closing = false
            return
        }
        open()
        body.Accessible.announce(body.Accessible.name)
    }
    function finish() {
        hideTimer.stop()
        // a button the time ran out on stays in the bell
        if (current !== null && action !== null) drop(current)
        if (visible) { close(); return }
        // an Undo pending in picture-in-picture, which never opened
        settle()
        current = null
        MainWindow.notificationClosed()
    }

    function present(entry) {
        const live = current !== null && !closing
        if (!entry.undo) {
            const same = e => e.message === entry.message && (e.header || "") === (entry.header || "")
            if (waiting.some(same)) return
            if (live && !current.undo && (same(current) || (entry.key && entry.key === current.key))) {
                display(Object.assign(entry, { kind: current.kind === "warning" ? "warning" : entry.kind }), false)
                return
            }
        }
        if (Ui.covered && !entry.undo) {
            drop(entry)
            MainWindow.notificationClosed()
            return
        }
        // picture-in-picture has no room for toasts, so its message pill says it; buttons come back
        if (Ui.pipMode && Ui.mpv && !entry.undo) {
            Ui.mpv.showText(entry.header ? entry.header + " · " + entry.message : entry.message, "info")
            MainWindow.notificationClosed()
            if (entry.action) wait(entry)
            else if (entry.kind === "warning") drop(entry)
            return
        }
        if (held && !entry.undo) {
            wait(entry)
            MainWindow.notificationClosed()
            return
        }
        if (undoAction !== null && !closing) {
            if (!entry.undo) { wait(entry); return }
            // Undos in a row stack, so one Undo reverts them all, newest first
            const undoBefore = undoAction
            const commitBefore = commitAction
            undoAction = () => { entry.undo(); undoBefore() }
            commitAction = () => {
                if (commitBefore) commitBefore()
                if (entry.commit) entry.commit()
            }
            undoCount += 1
            undoMessages = undoMessages.concat([entry.message])
            messageText.text = entry.message
            cover = entry.cover || ""
            startTimer(Math.max(duration(entry), hover.hovered ? remaining : deadline - Date.now()))
            if (visible) body.Accessible.announce(body.Accessible.name)
            else if (Ui.mpv) Ui.mpv.showText(qsTr("%1 · Ctrl+Z to undo").arg(entry.message), "info")
            return
        }
        if (live && !entry.undo && !yields(current)) { wait(entry); return }
        if (live && (yields(current) || waiting.length >= 3)) drop(current)
        else if (live) waiting.unshift(current)
        // an offer moved aside was not left alone
        if (live) commitAction = null
        settle()
        if (Ui.pipMode && Ui.mpv) {
            display(entry, false)
            Ui.mpv.showText(qsTr("%1 · Ctrl+Z to undo").arg(entry.message), "info")
            return
        }
        display(entry, true)
    }

    modal: false
    focus: false
    closePolicy: Popup.NoAutoClose
    x: Math.max(Ui.sp(24), Math.round(parent.width - width - Ui.sp(way.right) - Ui.toastAside)) + (way.across ? off * 4.5 : 0)
    // how far it still is from its place as it comes and goes
    readonly property real away: Ui.sp(way.top ? -80 : 90)
    property real off: 0
    y: (way.top ? Ui.barHeight + Ui.sp(way.below) : Math.round(parent.height - height - Ui.sp(26) - Math.max(Ui.toastLift, under))) + (way.across ? 0 : off)
    readonly property real leans: current?.undo ? 0 : -way.lean
    // one showing as the cover comes hides under it, its time running on
    Binding { target: toast.background; property: "visible"; value: !Ui.covered }
    Binding { target: toast.contentItem; property: "visible"; value: !Ui.covered }
    width: Math.min(Ui.sp(560), parent.width - Ui.sp(48), Math.max(Ui.sp(240), Math.ceil(implicitContentWidth) + leftPadding + rightPadding))
    height: Math.max(Ui.sp(56), implicitContentHeight + topPadding + bottomPadding)
    padding: Ui.sp(stacked ? 14 : 11)
    leftPadding: Ui.sp(way.side || (stacked ? 16 : 12))
    rightPadding: Ui.sp(12)
    onAboutToShow: closing = false
    onAboutToHide: closing = true

    Connections {
        target: Qt.application
        function onAboutToQuit() { toast.settle() }
    }
    Connections {
        target: Ui
        function onPipModeChanged() {
            if (Ui.pipMode || toast.visible) return
            if (toast.undoAction !== null) toast.open()
            else if (toast.waiting.length > 0) toast.present(toast.waiting.shift())
        }
    }
    Timer {
        id: hideTimer
        onTriggered: toast.finish()
    }

    background: Item {
        Skinned {
            id: ground
            readonly property real life: toast.life
            readonly property string kind: toast.kind
            readonly property string cover: toast.cover
            Place.slip: toast.way.slip
            Place.over: Ui.film
            // where the buttons begin
            readonly property real clear: toast.leftPadding + (toast.stacked ? toast.availableWidth : buttons.x)
            anchors.fill: parent
            part: "Message"
            control: ground
        }
        MouseArea {
            anchors.fill: parent
            onClicked: if (toast.undoAction === null) toast.close()
        }
        // reading pauses the countdown, which then finishes the time that was left
        HoverHandler {
            id: hover
            onHoveredChanged: {
                if (hovered) {
                    toast.remaining = Math.max(0, toast.deadline - Date.now())
                    hideTimer.stop()
                    runOut.stop()
                } else if (toast.visible) {
                    toast.startTimer(Math.max(toast.remaining, 1000))
                }
            }
        }
    }

    function undo() {
        const undo = toast.undoAction
        if (undo === null) return
        toast.undoAction = null
        toast.commitAction = null
        toast.undoCount = 0
        toast.undoMessages = []
        undo()
        toast.finish()
    }

    function act() {
        const action = toast.action
        toast.action = null
        toast.commitAction = null
        toast.close()
        if (action) action()
    }

    contentItem: GridLayout {
        id: body
        Place.slip: toast.way.slip
        Place.over: Ui.film
        readonly property Shades pal: Ui.shadesOf(body)
        opacity: ground.skin?.told ?? 1
        columns: toast.stacked ? 2 : 3
        columnSpacing: Ui.sp(12)
        rowSpacing: Ui.sp(8)
        Accessible.role: Accessible.AlertMessage
        Accessible.name: (headerText.text === "" ? messageText.text : headerText.text + ". " + messageText.text)
                         + (toast.undoCount > 1 ? ". " + qsTr("%1 changes").arg(toast.undoCount) : "")

        Item {
            readonly property bool pictured: toast.cover !== ""
            readonly property var shape: !toast.stacked ? [30, 42] : [toast.way.coverWide, toast.way.coverHigh]
            visible: !toast.plain || toast.stacked
            Layout.row: 0
            Layout.column: 0
            Layout.rowSpan: toast.stacked ? 2 : 1
            Layout.alignment: toast.stacked ? Qt.AlignTop : Qt.AlignVCenter
            implicitWidth: Ui.sp(pictured ? shape[0] : 34)
            implicitHeight: Ui.sp(pictured ? shape[1] : 34)
            Skinned { id: seal; readonly property string kind: toast.kind; anchors.fill: parent; visible: !parent.pictured; part: "Seal"; control: seal }
            CoverImage { anchors.fill: parent; visible: parent.pictured; radius: 0; decodeWidth: 90; source: toast.cover }
        }
        ColumnLayout {
            Layout.row: 0
            Layout.column: 1
            Layout.fillWidth: true
            Layout.bottomMargin: toast.stacked ? 0 : Ui.sp(ground.skin?.foot ?? 0)
            spacing: Ui.sp(2)
            Text {
                id: headerText
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                color: body.pal.sub
                font.pixelSize: Ui.tp(Theme.captionSize)
                elide: Text.ElideRight
            }
            Text {
                id: messageText
                Layout.fillWidth: true
                textFormat: Text.PlainText
                color: body.pal.text
                font.pixelSize: Ui.tp(toast.way.size)
                wrapMode: Text.Wrap
            }
        }
        RowLayout {
            id: buttons
            Layout.row: toast.stacked ? 1 : 0
            Layout.column: toast.stacked ? 1 : 2
            spacing: Ui.sp(toast.way.apart)
            Chip {
                id: moreChip
                visible: toast.undoCount > 1
                compact: true
                label: "+" + (toast.undoCount - 1)
                Tip {
                    visible: moreChip.hovered
                    text: toast.undoMessages.slice(0, -1).reverse().join("\n")
                }
            }
            AppButton {
                visible: toast.undoAction !== null || toast.action !== null
                secondary: toast.plain
                implicitHeight: Ui.sp(32)
                iconName: toast.undoAction !== null ? "undo" : ""
                text: toast.undoAction === null ? toast.actionText : toast.undoCount > 1 ? qsTr("Undo all") : qsTr("Undo")
                onClicked: toast.undoAction !== null ? toast.undo() : toast.act()
            }
            IconButton {
                iconName: "x"
                tip: qsTr("Close")
                onClicked: toast.close()
            }
        }
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(140) }
        NumberAnimation { target: toast; property: "off"; from: toast.away; to: 0; duration: Theme.dur(420); easing { type: Easing.OutBack; overshoot: 1.3 } } // uilint: ok the slip swings in
        NumberAnimation { target: body.parent; property: "rotation"; from: -toast.way.tilt; to: toast.leans; duration: Theme.dur(420); easing { type: Easing.OutBack; overshoot: 1.6 } } // uilint: ok the slip swings in
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.dur(200) }
        NumberAnimation { target: toast; property: "off"; to: toast.away; duration: Theme.dur(220); easing.type: Easing.InQuad }
    }

    onClosed: {
        settle()
        current = null
        MainWindow.notificationClosed()
        if (waiting.length > 0 && !held) Qt.callLater(() => { if (!toast.visible && !toast.held && toast.waiting.length > 0) toast.present(toast.waiting.shift()) })
    }
}
