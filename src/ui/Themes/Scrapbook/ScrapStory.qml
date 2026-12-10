pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    // as App.keepsakes.finished() lists it
    required property var show
    signal open()
    signal close()
    readonly property var story: App.keepsakes.story(show.link)
    readonly property var shots: (story.photos ?? []).slice(0, 3)
    ScrapDates { id: dates; story: page.story }
    implicitWidth: Ui.sp(880)
    implicitHeight: Math.max(Ui.sp(462), words.implicitHeight + Ui.sp(60))

    function save() {
        buttons.visible = false
        Ui.savePicture(sheet, page.show.title, () => buttons.visible = true)
    }

    Item {
        id: sheet
        anchors.fill: parent
        ScrapShade { anchors.fill: parent; fall: [3, 8, 12, 40] }
        Rectangle { anchors.fill: parent; color: Theme.pal.paper }
        ScrapPic { anchors.fill: parent; name: Theme.night ? "black" : "paper"; lap: Qt.size(Ui.sp(720), Ui.sp(720)) }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Item {
            id: poster
            x: Ui.sp(36)
            y: Ui.sp(38)
            width: Ui.sp(250)
            height: Ui.sp(362)
            rotation: -1.6
            ScrapCut { anchors.fill: parent; color: "#fffdf6"; rest: [1, 3, 6, 14] }
            ScrapPoster { anchors { fill: parent; margins: Ui.sp(10) } decodeWidth: 520; source: page.show.cover ?? "" }
            ScrapTape { x: -Ui.sp(50); y: -Ui.sp(14); width: Ui.sp(90); height: Ui.sp(24); rotation: -40; pattern: "asters" }
            ScrapTape { x: parent.width - Ui.sp(40); y: -Ui.sp(14); width: Ui.sp(90); height: Ui.sp(24); rotation: 40; pattern: "asters" }
        }
        ScrapStars {
            anchors.horizontalCenter: poster.horizontalCenter
            y: poster.y + poster.height + Ui.sp(22)
            size: Ui.sp(27)
            visible: (page.story.score ?? 0) > 0
            score: Math.round((page.story.score ?? 0) * 10 / Math.max(1, page.story.full ?? 10))
        }

        Column {
            id: words
            x: Ui.sp(326)
            y: Ui.sp(34)
            width: parent.width - x - Ui.sp(36)
            spacing: Ui.sp(8)
            Text {
                width: parent.width
                text: page.show.title ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.textPrimary
                font.pixelSize: Ui.tp(32)
                Accessible.role: Accessible.Heading
            }
            Repeater {
                model: [dates.when, dates.long_, dates.time, dates.late].filter(line => line !== "")
                Text {
                    required property string modelData
                    width: words.width
                    text: modelData
                    wrapMode: Text.Wrap
                    color: Theme.pal.soft
                    font.pixelSize: Ui.tp(18)
                }
            }
            Item { width: 1; height: Ui.sp(6) }
            ScrapWritten {
                width: parent.width
                text: page.story.note ?? ""
                lines: 6
                ScrapTape { x: parent.width - Ui.sp(44); y: -Ui.sp(7); width: Ui.sp(62); height: Ui.sp(18); rotation: 33; pattern: "mint" }
            }
            Item {
                visible: page.shots.length > 0
                width: parent.width
                height: Ui.sp(140)
                Repeater {
                    model: page.shots
                    ScrapPrint {
                        id: print_
                        required property int index
                        required property var modelData
                        x: index * Ui.sp(172)
                        y: Ui.sp(14) + [2, 8, 0][index]
                        width: Ui.sp(164)
                        rotation: [-3, 2, -1.5][index]
                        source: modelData.file
                        caption: modelData.episode
                        ScrapTape { x: parent.width * 0.3; y: -Ui.sp(11); width: parent.width * 0.4; height: Ui.sp(16); pattern: ["yellow", "pink", "blue"][print_.index] }
                    }
                }
            }
            Item { width: 1; height: Ui.sp(8) }
            Flow {
                id: buttons
                width: parent.width
                spacing: Ui.sp(10)
                AppButton { text: qsTr("Open"); iconName: "info"; onClicked: page.open() }
                AppButton { text: qsTr("Save as picture"); secondary: true; iconName: "download"; onClicked: page.save() }
                AppButton { text: qsTr("Close"); secondary: true; iconName: "x"; onClicked: page.close() }
            }
        }
        ScrapPic { x: poster.x + poster.width - Ui.sp(30); y: poster.y - Ui.sp(22); width: Ui.sp(62); height: Ui.sp(60); rotation: 14; name: "star1"; dim: "tack" }
    }
}
