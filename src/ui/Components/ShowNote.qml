import QtQuick
import QtQuick.Controls
import App

Item {
    id: note
    required property var show
    property int revision: 0
    readonly property string link: show.link
    readonly property string kept: { void revision; return App.keepsakes.note(link) }
    // what is being written and about which show, which Details may leave meanwhile
    property var held: null
    readonly property bool writing: held !== null
    readonly property var drawn: paper.skin
    readonly property bool there: kept !== "" || writing
    property Item opener: null

    function begin() {
        if (held) return
        held = { link: link, title: show.title, site: show.provider?.name ?? "", cover: show.detailCover, before: kept, words: words.text }
    }
    function write() {
        opener = Window.activeFocusItem
        begin()
        words.forceActiveFocus()
        words.cursorPosition = words.length
    }
    function keep() {
        if (!held) return
        const own = held
        held = null
        App.keepsakes.setNote(own.link, own.title, own.site, own.cover, own.words)
        if (own.before !== "" && own.words.trim() === "")
            Ui.offerUndo(qsTr("Removed the note."), () => {
                // one written since stays
                if (App.keepsakes.note(own.link) === "") App.keepsakes.setNote(own.link, own.title, own.site, own.cover, own.before)
            })
        words.text = Qt.binding(() => note.kept)
    }
    function leave() {
        keep()
        words.focus = false
        if (opener?.visible) opener.forceActiveFocus(Qt.OtherFocusReason)
        opener = null
    }
    onLinkChanged: if (held) leave()
    Connections { target: App.keepsakes; function onNotesChanged() { note.revision++ } }

    visible: there
    implicitHeight: there ? words.implicitHeight + Ui.sp((paper.skin?.frame.top ?? 0) + (paper.skin?.frame.bottom ?? 0)) : 0

    Skinned { id: paper; anchors.fill: parent; part: "Note"; control: note }
    IconButton {
        z: 1
        anchors { right: parent.right; top: parent.top; rightMargin: Ui.sp(6); topMargin: note.drawn?.crossTop ?? Ui.sp(6) }
        visible: note.writing
        size: "small"
        focusPolicy: Qt.NoFocus
        iconName: "x"
        tint: paper.skin?.ink ?? "transparent"
        tip: qsTr("Close")
        onClicked: note.leave()
    }
    TextArea {
        id: words
        x: Ui.sp(paper.skin?.frame.left ?? 0)
        y: Ui.sp(paper.skin?.frame.top ?? 0)
        // room for the cross at all times, so the words never wrap anew as it comes
        width: note.width - x - Ui.sp(Math.max(40, paper.skin?.frame.right ?? 0))
        padding: 0
        text: note.kept
        placeholderText: qsTr("What is worth remembering?")
        placeholderTextColor: Qt.alpha(color, 0.5)
        wrapMode: TextArea.Wrap
        color: paper.skin?.ink ?? Theme.textPrimary
        selectionColor: Theme.selection
        selectedTextColor: color
        font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) }
        background: null
        activeFocusOnTab: true
        Accessible.name: qsTr("Note")
        onTextChanged: if (note.held && note.held.link === note.link) note.held.words = text
        onActiveFocusChanged: activeFocus ? note.begin() : note.keep()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape || ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier))) {
                event.accepted = true
                note.leave()
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                const on = event.key === Qt.Key_Tab
                event.accepted = true
                words.nextItemInFocusChain(on).forceActiveFocus(on ? Qt.TabFocusReason : Qt.BacktabFocusReason)
            } else {
                // the page's keys are letters too
                event.accepted = false
            }
        }
    }
}
