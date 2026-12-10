pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: extra
    objectName: "mangaExtra"
    signal done()

    MangaWeek { id: weekly; number: App.keepsakes.issues() + 1 }
    readonly property var star: weekly.hero ?? App.library.historyModel.rowAt(0)
    readonly property real k: Math.min(1, (height - Ui.sp(120)) / 700, (width - Ui.sp(120)) / 900)
    property real come: 0
    property real gone: 0
    Component.onCompleted: show.start()

    Rectangle { anchors.fill: parent; color: "#1b1718"; opacity: 0.5 * extra.come * (1 - extra.gone) }
    Item {
        width: 900
        height: 660
        x: (extra.width - width) / 2 + extra.gone * extra.width
        y: (extra.height - height) / 2 - extra.gone * Ui.sp(200)
        scale: extra.k * (0.05 + 0.95 * extra.come)
        rotation: -3 + 1080 * (1 - extra.come) + 70 * extra.gone

        Rectangle { x: 18; y: 22; width: parent.width; height: parent.height; color: "#73000000" }
        Rectangle { anchors.fill: parent; color: "#fffdf8"; border { width: 3; color: "#1b1718" } }
        Picture { anchors { fill: parent; margins: 3 } source: "qrc:/App/resources/themes/manga/paper.webp"; fillMode: Image.Tile; opacity: 0.5 }
        Rectangle {
            x: 24
            y: 22
            width: 140
            height: parent.height - 44
            color: "#c4000f"
            Column {
                anchors.centerIn: parent
                Repeater {
                    model: ["号", "外"]
                    Text {
                        required property string modelData
                        text: modelData
                        color: "#ffffff"
                        font.pixelSize: 108 // uilint: ok a printed page, scaled as a whole
                    }
                }
            }
        }
        MangaPoster {
            x: 188 + Math.round((420 - width) / 2)
            y: 30 + Math.round((600 - height) / 2)
            boxWide: 420
            boxHigh: 600
            rim: 4
            decode: 640
            source: extra.star?.cover ?? ""
        }
        Column {
            x: 636
            y: 30
            width: 240
            spacing: 14
            Repeater {
                model: weekly.headlines.slice(0, 2)
                MangaWords {
                    required property int index
                    required property var modelData
                    text: modelData.text
                    from: index + 1
                    size: (index ? 28 : 36) / Ui.uiScale
                    most: 240
                    rows: 6
                }
            }
        }
        Rectangle {
            x: 636
            y: 560
            width: 240
            height: foot.implicitHeight + 20
            color: "#ffe200"
            border { width: 3; color: "#1b1718" }
            rotation: -2
            Text {
                id: foot
                x: 10
                y: 10
                width: 220
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("No. %1 comes on %2").arg(weekly.number).arg(Ui.dateText(weekly.out, "day"))
                color: "#1b1718"
                font.pixelSize: 24 // uilint: ok a printed page, scaled as a whole
            }
        }
    }
    SequentialAnimation {
        id: show
        running: false
        ScriptAction { script: Sounds.play("whirl") }
        NumberAnimation { target: extra; property: "come"; from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic } // uilint: ok a piece that plays only when called
        ScriptAction { script: { Sounds.play("smash", 0.8, 0.6); cry.shout(); Secrets.find("m-extra") } }
        PauseAnimation { duration: 6000 }
        NumberAnimation { target: extra; property: "gone"; to: 1; duration: Theme.dur(240); easing.type: Easing.InQuad }
        ScriptAction { script: extra.done() }
    }
    MangaCry { id: cry; x: extra.width / 2 + 390 * extra.k; y: extra.height / 2 - 320 * extra.k; text: "バン!"; size: 54 }
}
