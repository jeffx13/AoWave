pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Playground control
    property bool open: false
    property bool sliding: false
    readonly property bool there: control.page !== "player" && !control.covered
    // the drawer had the keys
    onOpenChanged: if (!open) Qt.callLater(Ui.root.focusCurrentPage)
    property ScrapStickerBoard board: null

    // nothing lies over a video, so the episode's ticket waits on the next page's top
    Connections {
        target: App.playlist
        // a turn later, when what plays is what started
        function onEpisodeStarted(link, index, title) { Qt.callLater(look.issue, link, index, title) }
    }
    function issue(link, index, title) {
        const now = App.playlist.nowPlaying()
        Scenes.kept.stub = { title: now.title || title, episode: now.number > -1 ? qsTr("Episode %1").arg(now.number) : title,
                             seat: qsTr("Seat %1").arg("ABCDEFGH"[Scenes.pick(link, 8)] + (index % 24 + 1)), link: link }
    }
    // most stickers are earned in the player, where there is no board
    Connections {
        target: App.keepsakes
        function onStickerEarned(sticker) {
            if (Scenes.kept.waiting.some(one => one.id === sticker.id)) return
            Scenes.kept.waiting = Scenes.kept.waiting.concat([sticker]).slice(-6)
            if (look.board) look.board.waiting = Scenes.kept.waiting.slice()
        }
    }
    ScrapInstant { anchors.fill: parent; z: 2; video: look.control.page === "player" }

    Loader {
        anchors.fill: parent
        active: look.there
        sourceComponent: Item {
            Component.onCompleted: look.board = board
            Component.onDestruction: look.board = null
            ScrapStickerBoard {
                id: board
                anchors.fill: parent
                ground: look.control
                sheet: panel.item as Item
                z: held ? 2 : 0
            }

            Item {
                id: tab
                visible: App.keepsakes.stickers.length > 0
                width: Ui.sp(26)
                height: Math.min(Ui.sp(70), entry)
                // the side bar's nine entries, six from its top and three from its foot (SideBar)
                readonly property real entry: Math.min(Ui.sp(52), (parent.height - Ui.sp(20)) / 9)
                readonly property real above: Ui.sp(6) + 6 * entry
                readonly property real below: parent.height - Ui.sp(8) - 3 * entry
                y: Math.round(below - above >= height ? Math.min(parent.height * 0.72, below - height) : parent.height - Ui.sp(8) - height)
                x: (panel.item ? (panel.item as Item).width + (panel.item as Item).x : 0) - (hand.containsMouse || look.open ? 0 : Ui.sp(4))
                Behavior on x { enabled: !look.sliding; NumberAnimation { duration: Theme.dur(130) } }
                ScrapShade { anchors.fill: parent; radius: Ui.sp(6); fall: [1, 2, 3, 8] }
                Rectangle {
                    anchors.fill: parent
                    topRightRadius: Ui.sp(7)
                    bottomRightRadius: Ui.sp(7)
                    color: Theme.night ? "#8a7a5e" : "#f7ecca"
                    ScrapTape { x: 0; y: Ui.sp(5); width: parent.width; height: Ui.sp(9); pattern: "asters"; torn: false }
                }
                Picture {
                    x: Ui.sp(1)
                    y: Ui.sp(24)
                    width: Ui.sp(24)
                    height: width * 0.96
                    rotation: -8
                    source: "qrc:/App/resources/themes/scrapbook/sticker-ten.webp"
                    mipmap: true
                }
                MouseArea {
                    id: hand
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Stickers")
                    Accessible.onPressAction: turn()
                    onClicked: turn()
                    function turn() {
                        look.open = !look.open
                        Sounds.play("page", 1.2, 0.5)
                    }
                }
                Loader {
                    active: hand.containsMouse && !look.open
                    sourceComponent: AppToolTip { parent: tab; text: qsTr("Stickers"); visible: true }
                }
            }

            Loader {
                id: panel
                active: look.open
                height: parent.height
                sourceComponent: Item {
                    id: drawer
                    width: Math.min(Ui.sp(500), look.width * 0.6)
                    NumberAnimation on x { from: -drawer.width; to: 0; duration: Theme.dur(200); easing.type: Easing.OutCubic; onRunningChanged: look.sliding = running }
                    // ahead of the page's own Escape, which would make a shortcut here ambiguous
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                    Keys.onEscapePressed: look.open = false
                    Component.onCompleted: forceActiveFocus()
                    ScrapShade { anchors.fill: parent; fall: [2, 6, 8, 30] }
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
                    Rectangle { anchors.fill: parent; color: Theme.pal.card }
                    ScrapPic { anchors.fill: parent; name: Theme.night ? "black" : "stock"; lap: Qt.size(Ui.sp(480), Ui.sp(240)); opacity: Theme.night ? 0.5 : 0.75 }
                    Text {
                        id: head
                        x: Ui.sp(34)
                        y: Ui.sp(54)
                        text: qsTr("Stickers")
                        color: Theme.textPrimary
                        font.pixelSize: Ui.tp(27)
                    }
                    Text {
                        anchors { left: head.right; leftMargin: Ui.sp(12); baseline: head.baseline; right: shut.left }
                        elide: Text.ElideRight
                        text: peels.loose > 0 ? qsTr("%1 still to stick").arg(peels.loose) : qsTr("All stuck")
                        visible: peels.all.length > 0
                        color: Theme.textMuted
                        font.pixelSize: Ui.tp(Theme.captionSize)
                    }
                    IconButton {
                        id: shut
                        anchors { right: parent.right; rightMargin: Ui.sp(10); verticalCenter: head.verticalCenter }
                        iconName: "x"
                        tip: qsTr("Close")
                        onClicked: look.open = false
                    }
                    Flickable {
                        id: list
                        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Ui.sp(12); leftMargin: Ui.sp(10); rightMargin: Ui.sp(10) }
                        contentHeight: peels.implicitHeight + Ui.sp(20)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        // a drag peels, so the wheel alone scrolls
                        interactive: false
                        WheelHandler { onWheel: event => list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY - event.angleDelta.y)) }
                        ScrapStickerSheet { id: peels; width: list.width }
                    }
                }
            }
        }
    }
}
