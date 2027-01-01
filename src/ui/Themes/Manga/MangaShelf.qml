pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Rectangle {
    id: shelf
    property var rows: []
    property int count: 0
    property int left_: 0
    color: Theme.night ? "#e5c900" : "#ffe200"
    readonly property real lean: Ui.sp(22)
    readonly property real calm: Ui.sp(50)
    readonly property int shown: Math.min(rows.length, Math.max(1, Math.floor(width / Ui.sp(255))))
    // ms since the first panel began to fall into the row
    property real fall: 1000
    NumberAnimation { id: falling; target: shelf; property: "fall"; from: 0; to: 240; duration: Theme.dur(240) }
    onShownChanged: if (shown > 0 && fall === 1000 && Theme.alive && !Theme.reduceMotion) falling.start()

    MangaSky { width: parent.width; height: parent.height - shelf.calm }

    Row {
        id: figures
        visible: !App.library.searchAllLists
        x: Ui.sp(98)
        y: Ui.sp(7)
        spacing: Ui.sp(8)
        Repeater {
            model: [[shelf.count, shelf.count === 1 ? qsTr("show") : qsTr("shows")]].concat(shelf.left_ > 0 ? [[shelf.left_, shelf.left_ === 1 ? qsTr("episode to go") : qsTr("episodes to go")]] : [])
            delegate: Row {
                id: figure
                required property var modelData
                spacing: Ui.sp(6)
                readonly property real at: figures.x + x
                readonly property bool covered: Ui.playsUntil > 0 && at + width + Ui.sp(8) > Ui.playsFrom && at - Ui.sp(8) < Ui.playsUntil
                readonly property bool fits: !covered || Ui.playsUntil + Ui.sp(12) + width <= shelf.width - Ui.sp(200)
                transform: Translate { x: figure.covered && figure.fits ? Ui.playsUntil + Ui.sp(12) - figure.at : 0 }
                opacity: fits ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
                MangaLabel { text: figure.modelData[0]; size: 17; pad: 9; rotation: -1.5 }
                Text { text: figure.modelData[1]; color: "#1b1718"; font.pixelSize: Ui.tp(17); anchors.verticalCenter: parent.verticalCenter; rightPadding: Ui.sp(4) }
            }
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: "#1b1718" }
    Item {
        id: row
        y: Ui.sp(42)
        width: parent.width
        height: shelf.height - y - shelf.calm
        visible: shelf.shown > 0
        clip: falling.running
        readonly property real sum: shelf.shown
        // all panels alike: names as high as the highest, tags under the keys once one has no room
        readonly property real nameHigh: all().reduce((high, panel) => Math.max(high, panel.nameHigh), 0)
        readonly property bool stacked: all().some(panel => panel.cramped)
        // itemAt gives null for a panel still being made, and nothing would ask again
        property int made: 0
        function all() {
            void made
            const found = []
            for (let i = 0; i < panels.count; ++i) if (panels.itemAt(i)) found.push(panels.itemAt(i))
            return found
        }
        Repeater {
            id: panels
            model: shelf.shown
            onItemAdded: ++row.made
            delegate: MangaPanel {
                id: panel
                required property int index
                readonly property var show: shelf.rows[index] ?? ({ link: "", title: "", cover: "", left: 0, fresh: false })
                Place.slip: true
                readonly property real nameHigh: name.implicitHeight
                readonly property bool cramped: key.width + Ui.sp(8) + tail.implicitWidth + 2 * Ui.sp(3) > wordsWide
                height: row.height
                before: panels.count > index && index > 0 ? panels.itemAt(index - 1) : null
                unit: (row.width + (shelf.shown - 1) * lap) / row.sum
                function open() { App.loadShow(App.library.indexOf(show.link), true) }
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: show.title
                Accessible.onPressAction: open()
                Keys.onPressed: event => {
                    if (event.isAutoRepeat || ![Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) return
                    event.accepted = true
                    open()
                }
                left_: index > 0 ? shelf.lean : 0
                right_: index < shelf.shown - 1 ? shelf.lean : 0
                transform: Translate { readonly property real k: Math.max(0, Math.min(1, (shelf.fall - panel.index * 20) / 140)); y: -Ui.sp(150) * (1 - k) * (1 - k) * (1 - k) }
                poster.source: show.cover
                MouseArea {
                    parent: panel.poster
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.open()
                }
                FocusRing { shown: panel.activeFocus; z: 1 }
                Column {
                    x: panel.wordsX
                    width: panel.wordsWide
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Ui.sp(5)
                    Text {
                        id: name
                        width: parent.width
                        height: row.nameHigh
                        text: panel.show.title
                        color: "#1b1718"
                        font.pixelSize: Ui.tp(17)
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        HoverHandler { id: overName }
                        Loader { active: overName.hovered && name.truncated; sourceComponent: AppToolTip { parent: name; text: panel.show.title; visible: true } }
                    }
                    Grid {
                        columns: row.stacked ? 1 : 2
                        columnSpacing: Ui.sp(8)
                        rowSpacing: Ui.sp(5)
                        AbstractButton {
                            id: key
                            width: Ui.sp(32)
                            height: width
                            focusPolicy: Qt.TabFocus
                            hoverEnabled: true
                            Accessible.name: qsTr("Play %1").arg(panel.show.title)
                            onClicked: App.appendToPlaylists(App.library.indexOf(panel.show.link), true, true)
                            Keys.onPressed: event => Ui.clickOnEnter(event, key)
                            background: Rectangle {
                                color: "#1b1718"
                                Rectangle { anchors { fill: parent; margins: 2 } color: key.hovered ? "#c4000f" : "#ffe200" }
                            }
                            contentItem: Item { AppIcon { anchors.centerIn: parent; name: "play"; size: Ui.sp(15); color: key.hovered ? "#ffffff" : "#1b1718" } }
                            Place.pointer: Qt.PointingHandCursor
                            FocusRing { shown: key.visualFocus }
                            Tip { visible: key.hovered; text: qsTr("Play %1").arg(panel.show.title) }
                        }
                        Rectangle {
                            readonly property real room: row.stacked ? panel.wordsWide : panel.wordsWide - key.width - Ui.sp(8)
                            width: Math.min(tail.implicitWidth + 2 * Ui.sp(7), room)
                            height: row.stacked ? Ui.sp(24) : key.height
                            color: panel.show.fresh ? "#c0006a" : "#1b1718"
                            Text {
                                id: tail
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, parent.width - 2 * Ui.sp(3))
                                elide: Text.ElideRight
                                text: (panel.show.fresh ? qsTr("New") + " · " : "") + qsTr("%1 left").arg(panel.show.left)
                                color: "#ffffff"
                                font.pixelSize: Ui.tp(15)
                            }
                        }
                    }
                }
            }
        }
    }
}
