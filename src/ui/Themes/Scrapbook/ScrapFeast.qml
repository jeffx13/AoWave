pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: feast
    property bool wanted: true
    property bool seeks: false
    // what the head says, since other words there bring other buttons
    property string heading: ""
    readonly property string day: World.feast === "" ? "" : new Date().toDateString() + " " + World.feast
    readonly property var all: ({
        newyear: { file: "newyear", words: qsTr("Happy New Year") },
        spring: { file: "spring", words: qsTr("Happy Lunar New Year") },
        lanterns: { file: "lanterns", words: qsTr("Lantern Festival") },
        midautumn: { file: "midautumn", words: qsTr("Mid-Autumn Festival") },
        solstice: { file: "solstice", words: qsTr("Winter solstice") },
        christmas: { file: "christmas", words: qsTr("Merry Christmas") },
        halloween: { file: "halloween", words: qsTr("Happy Halloween") }
    })
    readonly property var card: all[World.feast] ?? null
    property string put: App.settings.value("ui/scrapFeast", "")
    readonly property bool up: wanted && card !== null && put !== day && App.settings.visitors
    property bool found: !seeks
    width: Ui.sp(224)
    height: Ui.sp(76)
    visible: up && found

    // another page's card may have been closed meanwhile
    function reread() { put = App.settings.value("ui/scrapFeast", "") }
    onVisibleChanged: Qt.callLater(reread)
    onUpChanged: if (up && seeks) later.restart()
    onWidthChanged: if (up && seeks) later.restart()
    // at once as well, or the card lies on a new button until the timer
    onHeadingChanged: if (up && seeks) { Qt.callLater(seek); later.restart() }
    Component.onCompleted: if (up && seeks) later.restart()
    function seek() {
        const board = Scenes.kept.board
        if (!seeks || !up || !board || !parent || !parent.visible) return
        // hidden for the survey, or its own words and cross would count against it
        found = false
        board.survey()
        for (let at = parent.width - width - Ui.sp(16); at >= Ui.sp(16); at -= Ui.sp(36)) {
            const middle = parent.mapToItem(board, at + width / 2, y + height / 2)
            if (!board.free(middle.x, middle.y, width * 1.35, height * 1.35)) continue
            x = at
            found = true
            return
        }
    }
    Timer { id: later; interval: 250; onTriggered: feast.seek() }
    Connections { target: feast.seeks ? feast.parent : null; function onWidthChanged() { later.restart() } function onVisibleChanged() { later.restart() } }

    Loader {
        anchors.fill: parent
        active: feast.up
        sourceComponent: Item {
            rotation: -1.2
            ScrapShade { anchors.fill: parent; fall: [2, 4, 8, 20] }
            Rectangle { anchors.fill: parent; color: Theme.pal.card; antialiasing: true }
            Picture {
                id: picture
                x: Ui.sp(8)
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - Ui.sp(14)
                width: Math.min(Ui.sp(72), height * implicitWidth / Math.max(1, implicitHeight))
                source: "qrc:/App/resources/themes/scrapbook/feast-" + feast.card.file + ".webp"
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
                antialiasing: true
            }
            Text {
                anchors { left: picture.right; leftMargin: Ui.sp(10); right: parent.right; rightMargin: Ui.sp(30); verticalCenter: parent.verticalCenter }
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                text: World.feast === "solstice" && World.coldDay > 0 ? feast.card.words + " · " + qsTr("Day %1 of 81").arg(World.coldDay) : feast.card.words
                color: Theme.pal.text
                font.pixelSize: Ui.tp(15)
            }
            IconButton {
                anchors { right: parent.right; top: parent.top; margins: Ui.sp(2) }
                size: "small"
                iconName: "x"
                tip: qsTr("Close")
                onClicked: {
                    Sounds.play("page", 1.3, 0.5)
                    App.settings.setValue("ui/scrapFeast", feast.day)
                    feast.put = feast.day
                }
            }
            ScrapTape { x: Ui.sp(20); y: -Ui.sp(9); width: Ui.sp(58); height: Ui.sp(16); rotation: -5; pattern: "yellow" }
        }
    }
}
