pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import App

ColumnLayout {
    id: root
    property alias model: list.model
    property alias delegate: list.delegate
    readonly property alias count: list.count
    property alias query: field.text
    property string searchName: ""
    property string none: ""
    property string noneIcon: ""
    property string noneAction: ""
    property string summary: ""
    // beside the search, and beside the summary under the list
    property alias tools: toolRow.data
    property alias footTools: footRow.data
    // false while the rows stand in another order than the video's
    property bool inTime: true
    property int nowRow: -1
    property bool following: App.settings.listsFollow
    // a row's button or menu in use keeps the rows where they are
    property bool held: false
    property int heldRow: -1
    readonly property Shades pal: Ui.shadesOf(root)
    readonly property bool nowShown: {
        void list.contentY
        void list.height
        const line = root.nowRow >= 0 ? list.itemAtIndex(root.nowRow) : null
        return root.nowRow < 0 || line !== null && line.y + line.height > list.contentY && line.y < list.contentY + list.height
    }
    signal editorReleased()
    signal noneActed()
    signal timeOrderAsked()

    function focusSearch() {
        field.forceActiveFocus(Qt.ShortcutFocusReason)
        field.selectAll()
    }
    function toNow() {
        if (!root.visible || !root.inTime || root.nowRow < 0 || list.height <= 0) return
        glide.stop()
        const from = list.contentY
        list.positionViewAtIndex(root.nowRow, ListView.Center)
        // from far away the rows between would only fly past
        if (Math.abs(list.contentY - from) > list.height) return
        glide.to = list.contentY
        list.contentY = from
        glide.start()
    }
    function follow() {
        if (root.following && !root.held && !pointerRests.running && !list.moving && !bar.pressed) root.toNow()
    }
    // keeps the row in view once what opens under the list takes its room
    function hold(row) {
        root.heldRow = row
        Qt.callLater(root.showHeld)
    }
    function showHeld() { if (root.held && root.heldRow >= 0) list.positionViewAtIndex(root.heldRow, ListView.Contain) }

    onNowRowChanged: root.follow()
    onHeldChanged: root.follow()
    onVisibleChanged: if (visible && following) Qt.callLater(toNow)
    onFollowingChanged: if (following) toNow()
    onInTimeChanged: if (following) Qt.callLater(toNow)

    spacing: Ui.sp(8)

    NumberAnimation { id: glide; target: list; property: "contentY"; duration: Theme.dur(180); easing.type: Easing.OutCubic }
    // a pointer on its way to a row finds it where it was
    Timer { id: pointerRests; interval: 1200; onTriggered: root.follow() }

    RowLayout {
        Layout.fillWidth: true
        spacing: Ui.sp(6)

        AppTextField {
            id: field
            Layout.fillWidth: true
            iconName: "search"
            placeholderText: qsTr("Search")
            Accessible.name: root.searchName
            showClearButton: true
            onUnfocused: root.editorReleased()
        }
        Text {
            id: word
            // hidden where it would leave the search too narrow to read
            visible: root.width - implicitWidth - followSwitch.implicitWidth - toolRow.implicitWidth - Ui.sp(22) >= Ui.sp(150)
            Layout.leftMargin: Ui.sp(4)
            text: qsTr("Follow")
            color: root.pal.text
            font.pixelSize: Ui.tp(Theme.bodySize)
            Place.pointer: Qt.PointingHandCursor
            TapHandler { onTapped: followSwitch.click() }
        }
        AppSwitch {
            id: followSwitch
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Follow")
            checked: root.following && root.inTime
            onToggled: {
                App.settings.listsFollow = checked
                if (checked && !root.inTime) root.timeOrderAsked()
                checked = Qt.binding(() => root.following && root.inTime)
            }
            Tip { visible: !word.visible && followSwitch.hovered; text: word.text }
        }
        // the space beside it goes with its last shown tool
        RowLayout { id: toolRow; Layout.leftMargin: visibleChildren.length > 0 ? 0 : -Ui.sp(6) }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        ListView {
            id: list
            anchors.fill: parent
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onMovementStarted: { glide.stop(); pointerRests.restart() }
            onHeightChanged: Qt.callLater(root.showHeld)
            onCountChanged: if (root.following) Qt.callLater(root.toNow)
            ScrollBar.vertical: AppScrollBar {
                id: bar
                parent: list.parent
                anchors { top: list.top; bottom: list.bottom; left: list.right; leftMargin: Ui.sp(2) }
                onPressedChanged: if (pressed) glide.stop()
            }
            HoverHandler { onPointChanged: if (hovered) pointerRests.restart() }
        }

        EmptyState {
            readonly property bool searched: root.query.trim() !== ""
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            visible: list.count === 0
            icon: searched ? "search" : root.noneIcon
            title: searched ? qsTr("No matches") : root.none
            actionText: searched ? "" : root.noneAction
            titleColor: root.pal.soft
            hintColor: root.pal.sub
            onActionTriggered: root.noneActed()
        }

        // kept outside the list, since a ListView's children scroll with its rows
        AppButton {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Ui.sp(8) }
            visible: root.inTime && list.count > 0 && !root.nowShown && !root.held
            text: qsTr("Back to now")
            compact: true
            focusPolicy: Qt.NoFocus
            onClicked: root.toNow()
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.summary !== ""
        spacing: Ui.sp(8)
        Text {
            Layout.fillWidth: true
            text: root.query.trim() === "" ? root.summary : (list.count === 1 ? qsTr("%1 match") : qsTr("%1 matches")).arg(list.count.toLocaleString(Qt.locale(), "f", 0))
            color: root.pal.sub
            font.pixelSize: Ui.tp(Theme.metadataSize)
            elide: Text.ElideRight
        }
        RowLayout { id: footRow; visible: children.length > 0 }
    }
}
