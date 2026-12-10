import QtQuick
import App

Item {
    id: card
    property url picture
    property string title
    property date day: new Date()
    width: Ui.sp(264)
    height: Ui.sp(184)

    ScrapShade { anchors.fill: parent; fall: [2, 4, 8, 20] }
    Rectangle { anchors.fill: parent; color: Theme.night ? "#e8dfcd" : "#fdf8ec"; antialiasing: true }
    Picture {
        x: Ui.sp(8)
        y: Ui.sp(8)
        // the stamp has a strip of its own, since the picture may be a poster
        width: parent.width - Ui.sp(68)
        height: parent.height - Ui.sp(52)
        source: card.picture
        sourceSize.width: 520
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        antialiasing: true
    }
    Text {
        x: Ui.sp(12)
        anchors { bottom: parent.bottom; bottomMargin: Ui.sp(14) }
        width: parent.width - Ui.sp(80)
        text: card.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: "#1d3461"
        font.pixelSize: Ui.tp(Theme.bodySize)
    }
    Picture {
        x: parent.width - Ui.sp(52)
        y: Ui.sp(8)
        width: Ui.sp(46)
        height: width * 149 / 125
        rotation: 5
        source: "qrc:/App/resources/themes/scrapbook/stamp.webp"
        mipmap: true
    }
    ScrapPostmark { x: parent.width - width - Ui.sp(20); y: parent.height - Ui.sp(40); day: card.day; dark: false; rotation: -11 }
}
