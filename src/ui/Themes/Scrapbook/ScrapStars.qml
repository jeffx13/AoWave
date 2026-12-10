pragma ComponentBehavior: Bound
import QtQuick
import App

Row {
    id: stars
    property int score: 0
    property real size: Ui.sp(30)
    spacing: 1
    Repeater {
        model: 10
        Item {
            id: one
            required property int index
            width: stars.size
            height: stars.size
            Tinted {
                anchors { fill: parent; margins: stars.size * 0.12 }
                visible: one.index >= stars.score
                source: "qrc:/App/resources/themes/scrapbook/star.webp"
                ink: Theme.pal.sub
                opacity: 0.45
            }
            ScrapPic {
                anchors.fill: parent
                visible: one.index < stars.score
                name: "star" + (one.index % 3 + 1)
                dim: "tack"
                rotation: (one.index * 37) % 24 - 12
            }
        }
    }
}
