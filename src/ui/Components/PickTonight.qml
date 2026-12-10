pragma ComponentBehavior: Bound
import QtQuick
import App

FocusScope {
    id: pick
    property bool open: false
    // {link, title, provider, cover, planned, at}, in no order
    property var shows: []
    property var chosen: null
    // tells the part to finish without the user's hand
    signal hurried()
    signal began()

    function ask() {
        shows = App.keepsakes.picks(24)
        if (shows.length === 0) return Ui.showInfo(qsTr("Add shows to Planned first."))
        chosen = null
        // to a part still fading out; a new one begins by itself
        began()
        open = true
    }
    function choose(at) { chosen = shows[at % shows.length] }
    function again() {
        shows = App.keepsakes.picks(24)
        chosen = null
        forceActiveFocus()
        began()
    }
    function take() {
        const show = chosen
        close()
        App.openShowInfo(show.link, show.provider, show.title, show.cover)
    }
    function close() { open = false }

    visible: opacity > 0
    enabled: open
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
    // what cannot be seen yet takes no focus
    onVisibleChanged: if (visible && open) forceActiveFocus()
    onOpenChanged: if (!open) focus = false

    activeFocusOnTab: true
    Component.onCompleted: MainWindow.keepTabIn(pick)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) return
        event.accepted = true
        if (event.isAutoRepeat) return
        if (event.key === Qt.Key_Escape) close()
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) chosen ? take() : hurried()
    }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: {} }
    Place.pointer: Qt.ArrowCursor
    Loader {
        anchors.fill: parent
        active: pick.visible
        sourceComponent: Skinned { part: "Pick"; control: pick }
    }
    IconButton {
        anchors { top: parent.top; right: parent.right; topMargin: Ui.barHeight + Ui.sp(10); rightMargin: Ui.sp(18) }
        iconName: "x"
        size: "large"
        onPicture: true
        tip: Ui.withKey(qsTr("Close"), "Esc")
        onClicked: pick.close()
    }
}
