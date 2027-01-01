pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property ContinueStrip control
    readonly property ContinueStrip strip: control
    readonly property real lean: Ui.sp(22)
    readonly property int count: Math.max(1, Math.min(4, strip.rows.length, Math.floor((width - Ui.sp(370)) / Ui.sp(220)) + 1))
    Component.onCompleted: if (Theme.alive && !Theme.reduceMotion) arrive.start()
    property real come: 1000
    NumberAnimation { id: arrive; target: look; property: "come"; from: 0; to: 400; duration: Theme.dur(400) }
    function part(start, long) { const p = Math.max(0, Math.min(1, (come - start) / long)); return 1 - (1 - p) * (1 - p) * (1 - p) }

    MangaHead { id: head; width: parent.width; landed: look.part(0, 160) }

    Item {
        id: row
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; bottomMargin: 3 }
        readonly property real big: look.count > 2 ? 1.75 : 1.5
        readonly property real sum: big + look.count - 1
        // the side panels as one: as high as the longest words, and bare together
        readonly property real textsHigh: sides().reduce((high, panel) => Math.max(high, panel.textsHigh), 0)
        readonly property bool bare: sides().some(panel => panel.cramped)
        // itemAt gives null for a panel still being made, and nothing would ask again
        property int made: 0
        function sides() {
            void made
            const found = []
            for (let i = 1; i < panels.count; ++i) if (panels.itemAt(i)) found.push(panels.itemAt(i))
            return found
        }
        Rectangle { anchors.fill: parent; color: "#1b1718" }
        Repeater {
            id: panels
            onItemAdded: ++row.made
            model: look.count
            delegate: MangaPanel {
                id: panel
                required property int index
                readonly property var show: look.strip.rows[index] ?? look.strip.last
                readonly property bool hero: index === 0
                readonly property bool begun: show.watchState === "resume"
                Place.slip: true
                readonly property string said: Ui.stateLine(show)
                readonly property bool loud: hero && wordsWide >= Ui.sp(300)
                readonly property real textsHigh: texts.implicitHeight
                readonly property bool cramped: go.wide > wordsWide
                height: row.height
                before: panels.count > index && index > 0 ? panels.itemAt(index - 1) : null
                unit: (row.width + (look.count - 1) * lap) / row.sum
                grow: hero ? row.big : 1
                left_: hero ? 0 : look.lean
                right_: index === look.count - 1 ? 0 : look.lean
                posterHigh: hero ? 1 : 0.86
                posterWide: hero ? 0.38 : 0.33
                rush: hero
                gap: hero ? Ui.sp(28) : Ui.sp(14)
                poster.source: show.cover
                progress: begun ? show.episodeProgress : 0
                transform: Translate { x: panel.hero ? 0 : Ui.sp(520) * (1 - look.part((panel.index - 1) * 45, 210)) }
                MouseArea {
                    parent: panel.poster
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => mouse.button === Qt.RightButton ? look.strip.openMenu(panel.show, null) : look.strip.details(panel.show)
                }

                Column {
                    x: panel.wordsX
                    width: panel.wordsWide
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: -panel.barHigh / 2
                    spacing: Ui.sp(6)
                    Column {
                        id: texts
                        width: parent.width
                        height: panel.hero ? implicitHeight : row.textsHigh
                        spacing: Ui.sp(6)
                        MangaWords {
                            visible: panel.loud
                            width: parent.width
                            text: panel.loud ? panel.show.title : ""
                            size: text.length > 18 ? 26 : 34
                            most: parent.width
                            gapX: 4
                            gapY: 2
                            height: implicitHeight
                        }
                        Text {
                            id: title
                            visible: !panel.loud
                            width: parent.width
                            text: panel.show.title
                            color: "#1b1718"
                            font.pixelSize: Ui.tp(19)
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            HoverHandler { id: overTitle }
                            Loader { active: overTitle.hovered && title.truncated; sourceComponent: AppToolTip { parent: title; text: panel.show.title; visible: true } }
                        }
                        Text {
                            visible: text !== ""
                            width: parent.width
                            text: {
                                const name = panel.hero && panel.show.episodeTitle && panel.show.episodeTitle !== panel.show.title ? panel.show.episodeTitle.trim() : ""
                                return [Ui.tagOf(panel.show), name].filter(part => part !== "").join(" · ")
                            }
                            color: "#1b1718"
                            font.pixelSize: Ui.tp(Theme.bodySize)
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: text !== ""
                            width: parent.width
                            text: panel.said
                            color: "#463d3f"
                            font.pixelSize: Ui.tp(15)
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: Ui.sp(8)
                        AppButton {
                            id: go
                            compact: !panel.loud
                            // measured apart, since the button's own width follows what it shows
                            readonly property real wide: said_.advanceWidth + Ui.sp(compact ? 21 : 26) + 2 * leftPadding
                            wordless: panel.hero ? panel.cramped : row.bare
                            TextMetrics { id: said_; text: go.text; font { family: Ui.fontFamily; pixelSize: Ui.tp(go.fontSize) } }
                            iconName: panel.show.watchState === "next" ? "skip-forward" : "play"
                            text: panel.hero ? Ui.resumeLabel(panel.show) : Ui.playLabel(panel.show)
                            secondary: !panel.hero
                            onClicked: Ui.playHistory(panel.show)
                            onActiveFocusChanged: if (activeFocus) look.strip.reached()
                            Keys.onPressed: event => { if (Ui.isMenuKey(event)) { look.strip.openMenu(panel.show, this); event.accepted = true } }
                        }
                        AppButton {
                            visible: panel.hero && Ui.hasDetails(panel.show.provider)
                            secondary: true
                            compact: !panel.loud
                            wordless: go.width + Ui.sp(120) > panel.wordsWide
                            iconName: "details"
                            text: qsTr("Details")
                            onClicked: look.strip.details(panel.show)
                            onActiveFocusChanged: if (activeFocus) look.strip.reached()
                        }
                    }
                }
            }
        }
    }
}
