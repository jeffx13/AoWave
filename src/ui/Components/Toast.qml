import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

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
    // the entry on screen; its kind decides whether a newer one replaces it or waits
    property var current: null
    property real deadline: 0
    property int remaining: 0
    // an Undo confirms a change, so it looks done
    readonly property string kind: current === null ? "info" : current.undo ? "done" : current.kind
    readonly property string kindColor: kind === "warning" ? Theme.textWarning : kind === "done" ? Theme.textSuccess
                                                                                                 : Theme.textAccent

    // kind "done" confirms what the user did, "info" is news, "warning" a problem; key merges updates
    function offerUndo(message, undo, commit) {
        present({ message: message, header: "", kind: "done", undo: undo, commit: commit || null })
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

    // 1.5 s and 30 ms a character (a CJK one counts 2.5), within its kind's range
    function duration(entry) {
        if (entry.undo) return 5000
        let units = 0
        for (const ch of entry.message) units += /[ᄀ-ᇿ⺀-鿿가-힯豈-﫿＀-￯]/.test(ch) ? 2.5 : 1
        const range = entry.action ? [4000, 6000] : entry.kind === "warning" ? [3000, 6000]
                    : entry.kind === "done" ? [1800, 2500] : [1500, 4000]
        return Math.max(range[0], Math.min(range[1], 1500 + 30 * units))
    }
    function startTimer(ms) {
        remaining = ms
        if (hover.hovered) return
        deadline = Date.now() + ms
        hideTimer.interval = ms
        hideTimer.restart()
    }
    // a plain note gives way to a newer one; a warning, a button or an Undo gets its turn
    function yields(entry) { return !entry.undo && !entry.action && entry.kind !== "warning" }
    // one that never got its turn is kept in the bell, unless it only confirmed an action
    function drop(entry) {
        if (entry.kind === "done" || entry.undo) return
        const id = App.library.addMessage(entry.header || "", entry.message)
        if (entry.action && id >= 0) Ui.keepBellAction(id, entry.actionText, entry.action)
    }
    function wait(entry) {
        // a newer one with the same key takes the older one's place in the line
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
        startTimer(duration(entry))
        if (!shown) return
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
        // under the cover (Boss key) it goes straight to the bell
        if (Ui.covered && !entry.undo) {
            drop(entry)
            MainWindow.notificationClosed()
            return
        }
        // picture-in-picture has no room for a toast: the player's message pill says it instead,
        // and one with a button comes back when picture-in-picture ends
        if (Ui.pipMode && Ui.mpv && !entry.undo) {
            Ui.mpv.showText(entry.header ? entry.header + " · " + entry.message : entry.message, "info")
            MainWindow.notificationClosed()
            if (entry.action) wait(entry)
            // a warning outlasts the pill in the bell, as a dropped toast does
            else if (entry.kind === "warning") drop(entry)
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
            startTimer(duration(entry))
            if (visible) body.Accessible.announce(body.Accessible.name)
            else if (Ui.mpv) Ui.mpv.showText(qsTr("%1 · Ctrl+Z to undo").arg(entry.message), "info")
            return
        }
        if (live && !entry.undo && !yields(current)) { wait(entry); return }
        // one shown already gives way to the bell rather than push the line past three
        if (live && (yields(current) || waiting.length >= 3)) drop(current)
        else if (live) waiting.unshift(current)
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
    x: Math.round((parent.width - width) / 2)
    y: parent.height - height - Ui.sp(28) - Ui.toastLift
    // one showing as the cover comes hides under it, its time running on
    Binding { target: toast.background; property: "visible"; value: !Ui.covered }
    Binding { target: toast.contentItem; property: "visible"; value: !Ui.covered }
    // as wide as its text, up to a limit past which the text wraps
    width: Math.min(Ui.sp(560), parent.width - Ui.sp(48), Math.max(Ui.sp(280), Math.ceil(implicitContentWidth) + leftPadding + rightPadding))
    padding: Ui.sp(14)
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

    background: Rectangle {
        radius: 12
        color: Theme.surfaceAlt
        border.color: Qt.alpha(toast.kindColor, 0.4)
        border.width: 1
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
        toast.close()
        if (action) action()
    }

    contentItem: RowLayout {
        id: body
        spacing: Ui.sp(12)
        Accessible.role: Accessible.AlertMessage
        Accessible.name: (headerText.text === "" ? messageText.text : headerText.text + ". " + messageText.text)
                         + (toast.undoCount > 1 ? ". " + qsTr("%1 changes").arg(toast.undoCount) : "")
        AppIcon {
            // beside the first line once the text takes more than one
            Layout.alignment: headerText.visible || messageText.lineCount > 1 ? Qt.AlignTop : Qt.AlignVCenter
            name: toast.kind === "warning" ? "circle-alert" : toast.kind === "done" ? "check" : "info"
            color: toast.kindColor
            size: Ui.sp(18)
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Ui.sp(4)
            Text {
                id: headerText
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                color: toast.kindColor
                font.pixelSize: Ui.sp(Theme.bodySize)
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                id: messageText
                Layout.fillWidth: true
                textFormat: Text.PlainText
                color: Theme.textPrimary
                font.pixelSize: Ui.sp(Theme.bodySize)
                wrapMode: Text.Wrap
            }
        }
        // the earlier Undos of a stack, listed on hover
        Chip {
            id: moreChip
            visible: toast.undoCount > 1
            compact: true
            label: "+" + (toast.undoCount - 1)
            AppToolTip {
                visible: moreChip.hovered
                text: toast.undoMessages.slice(0, -1).reverse().join("\n")
            }
        }
        AppButton {
            // level with the header, as the icon is
            Layout.alignment: headerText.visible ? Qt.AlignTop : Qt.AlignVCenter
            visible: toast.undoAction !== null || toast.action !== null
            text: toast.undoAction === null ? toast.actionText : toast.undoCount > 1 ? qsTr("Undo all") : qsTr("Undo")
            compact: true
            onClicked: toast.undoAction !== null ? toast.undo() : toast.act()
        }
        IconButton {
            Layout.alignment: headerText.visible ? Qt.AlignTop : Qt.AlignVCenter
            iconName: "x"
            tip: qsTr("Close")
            onClicked: toast.close()
        }
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.dur(160) }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.dur(200) }
    }

    onClosed: {
        settle()
        current = null
        MainWindow.notificationClosed()
        if (waiting.length > 0) Qt.callLater(() => { if (!toast.visible && toast.waiting.length > 0) toast.present(toast.waiting.shift()) })
    }
}
