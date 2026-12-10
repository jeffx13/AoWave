pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import App

Item {
    id: root
    required property MpvPlayer player
    readonly property var subtitles: root.player.subtitles
    readonly property var lines: root.subtitles.lines
    readonly property Lookup card: root.subtitles.lookup
    readonly property Shades pal: Ui.shadesOf(root)
    signal editorReleased()
    signal tracksRequested()

    function focusSearch() { list.focusSearch() }

    onVisibleChanged: if (!visible && root.card.inList) root.card.close()

    ColumnLayout {
        anchors { fill: parent; bottomMargin: Ui.sp(10) }
        spacing: Ui.sp(8)

        FollowList {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: root.lines
            searchName: qsTr("Search subtitle lines")
            nowRow: root.lines.current
            // a word being read keeps its line
            held: root.card.open && root.card.inList
            noneIcon: "captions"
            none: root.lines.none
            noneAction: qsTr("Choose subtitles")
            summary: count === 0 ? "" : count === 1 ? qsTr("1 line") : qsTr("%L1 lines").arg(count)
            onEditorReleased: root.editorReleased()
            onNoneActed: root.tracksRequested()
            query: root.lines.filter
            onQueryChanged: root.lines.filter = query

            delegate: ListRow {
                id: line
                required property int index
                required property double time
                required property string first
                required property string second

                implicitWidth: ListView.view.width
                implicitHeight: Math.max(Ui.sp(36), lineRow.implicitHeight + Ui.sp(14))
                lined: !Theme.look.plainRows
                current: line.index === root.lines.current
                hovered: lineHover.hovered
                Accessible.role: Accessible.ListItem
                Accessible.name: [Ui.timeText(line.time), line.first, line.second].join(" ")
                Accessible.onPressAction: line.jump()

                function jump() { root.player.seek(line.time) }

                HoverHandler { id: lineHover }
                // under the words, which keep their own clicks
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: line.jump()
                }

                RowLayout {
                    id: lineRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                              leftMargin: Ui.sp(9); rightMargin: Ui.sp(9) }
                    spacing: Ui.sp(12)

                    TimeCode {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: Ui.sp(2)
                        text: Ui.timeText(line.time)
                        color: line.current ? line.ink : root.pal.sub
                        pixelSize: Ui.tp(Theme.captionSize)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Words {
                            visible: line.first !== ""
                            text: line.first
                            other: line.second
                            color: line.ink
                            lit: line.current
                            onJump: line.jump()
                            onAsked: list.hold(line.index)
                        }
                        Words {
                            visible: line.second !== ""
                            slot: 1
                            text: line.second
                            other: line.first
                            color: line.current ? line.ink : App.settings.subSecondColor
                            lit: line.current
                            onJump: line.jump()
                            onAsked: list.hold(line.index)
                        }
                    }
                }
            }
        }

        WordCard {
            Layout.fillWidth: true
            visible: root.card.open && root.card.inList
            player: root.player
            maximumHeight: root.height * 0.6
        }
    }

    component Words: TextEdit {
        id: words
        property int slot: 0
        property bool lit: false
        // what the other subtitle says meanwhile
        property string other: ""
        readonly property bool marked: root.card.open && root.card.inList && root.card.sentence === text && root.card.other === other
        signal jump()
        signal asked()
        onMarkedChanged: mark()
        Connections {
            target: words.marked ? root.card : null
            function onChanged() { words.mark() }
        }
        function mark() {
            if (marked) select(root.card.from, root.card.from + root.card.length)
            else deselect()
        }
        Layout.fillWidth: true
        readOnly: true
        selectByMouse: false
        activeFocusOnPress: false
        activeFocusOnTab: false
        persistentSelection: true
        textFormat: TextEdit.PlainText
        wrapMode: TextEdit.Wrap
        // the app's own font can hold another language's shapes of the same letters
        font.family: (words.slot === 0 ? root.subtitles.first : root.subtitles.second).family || Ui.fontFamily // uilint: ok the language's own font
        font.pixelSize: Ui.tp(words.slot === 0 ? Theme.bodySize : Theme.captionSize)
        selectionColor: words.lit ? root.pal.paper : Qt.alpha(root.pal.accent, 0.6)
        selectedTextColor: root.pal.lit
        Accessible.ignored: true

        function wordAt(x, y) {
            let at = words.positionAt(x, y)
            const way = words.isRightToLeft(Math.max(0, at - 1), Math.max(1, at)) ? -1 : 1
            // the nearest gap between two letters can be the one after the letter
            if (at > 0 && (words.positionToRectangle(at).x - x) * way > 0) --at
            const spot = words.positionToRectangle(at)
            if (y < spot.y || y > spot.y + spot.height || (x - spot.x) * way < 0 || at >= words.length) return null
            const word = root.subtitles.wordAt(words.text, at, words.slot)
            const end = Math.max(spot.x * way, words.positionToRectangle(word.from + word.length).x * way)
            return word.length > 0 && x * way <= end + words.font.pixelSize ? { from: word.from, length: word.length, at: at } : null
        }

        MouseArea {
            property var word: null
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: mouse => {
                word = words.wordAt(mouse.x, mouse.y)
                if (word) words.select(word.from, word.from + word.length)
                else words.mark()
            }
            onExited: words.mark()
            onClicked: mouse => {
                const picked = words.wordAt(mouse.x, mouse.y)
                if (picked) {
                    root.subtitles.lookUpInList(words.text, picked.at, words.slot, words.other)
                    words.asked()
                } else {
                    words.jump()
                }
            }
        }
    }
}
