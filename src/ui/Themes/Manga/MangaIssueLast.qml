import QtQuick
import App

Item {
    id: page
    required property MangaWeek week
    width: 600
    height: 850

    // never the picture on the front
    readonly property var other: week.shows[1] ?? null
    readonly property string picture: other?.cover ?? ""
    readonly property date next: new Date(week.out.getFullYear(), week.out.getMonth(), week.out.getDate() + 7)

    Rectangle { anchors.fill: parent; color: "#fffdf8" }
    MangaFx { width: parent.width; height: 740; mode: 0; from: Qt.point(width / 2 - 40, height / 2); to: Qt.point(200, 240) }
    MangaPoster {
        visible: page.picture !== ""
        x: 20 + Math.round((480 - width) / 2)
        y: 20 + Math.round((700 - height) / 2)
        boxWide: 480
        boxHigh: 700
        rim: 5
        decode: 700
        source: page.picture
    }
    Rectangle {
        x: 512
        y: 200
        width: 72
        height: 300
        color: "#fffdf8"
        border { width: 5; color: "#1b1718" }
        Text { anchors.centerIn: parent; horizontalAlignment: Text.AlignHCenter; text: "つ\nづ\nく"; color: "#1b1718"; font.pixelSize: 52 } // uilint: ok a printed page, scaled as a whole
    }
    Rectangle {
        y: parent.height - 110
        width: parent.width
        height: 110
        color: "#1b1718"
        Picture { x: 20; anchors.verticalCenter: parent.verticalCenter; width: 180; height: width * 212 / 640; source: "qrc:/App/resources/themes/manga/logo.webp"; mipmap: true }
        Text {
            x: 220
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - 20
            wrapMode: Text.Wrap
            text: page.week.latest ? qsTr("No. %1 comes on %2").arg(page.week.number + 1).arg(Ui.dateText(page.next, "weekday"))
                                   : qsTr("No. %1 is on the shelf").arg(page.week.number + 1)
            color: "#ffe200"
            font.pixelSize: 26 // uilint: ok a printed page, scaled as a whole
        }
    }
    Rectangle { anchors.fill: parent; color: "transparent"; border { width: 3; color: "#1b1718" } }
}
