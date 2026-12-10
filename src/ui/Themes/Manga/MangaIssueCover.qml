pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    required property MangaWeek week
    width: 600
    height: 850
    // the page is scaled as a whole, so what Ui.sp would also scale is divided back
    function fixed(n) { return n / Ui.uiScale }

    readonly property var star: week.hero ?? App.library.historyModel.rowAt(0)
    readonly property var main_: week.headlines[0] ?? null
    readonly property bool hoursSaid: main_?.kind === "hours"

    Rectangle { anchors.fill: parent; color: "#fffdf8" }
    MangaFx { y: 140; width: 600; height: 610; mode: 0; from: Qt.point(art.x + art.width / 2, art.y + art.height / 2 - 140); to: Qt.point(330, 250); seed: page.week.number }

    Rectangle { width: parent.width; height: 134; color: "#ffe200" }
    Rectangle { y: 134; width: parent.width; height: 6; color: "#1b1718" }
    Picture {
        x: 16
        y: 14
        width: 330
        height: width * 212 / 640
        source: "qrc:/App/resources/themes/manga/logo.webp"
        mipmap: true
    }
    Column {
        x: 362
        y: 14
        width: 224
        spacing: 2
        Text { width: parent.width; horizontalAlignment: Text.AlignRight; text: qsTr("No. %1").arg(page.week.number); color: "#1b1718"; font.pixelSize: 58; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 28 } // uilint: ok a printed page, scaled as a whole
        Text { width: parent.width; horizontalAlignment: Text.AlignRight; text: Ui.dateText(page.week.out, "dayLongYear"); color: "#1b1718"; font.pixelSize: Math.max(24, page.week.least); fontSizeMode: Text.HorizontalFit; minimumPixelSize: 16 } // uilint: ok a printed page, scaled as a whole
    }

    MangaPoster {
        id: art
        x: 16 + Math.round((440 - width) / 2)
        y: 154 + Math.round((584 - height) / 2)
        boxWide: 440
        boxHigh: 584
        rim: 5
        decode: 900
        source: page.star?.cover ?? ""
        link: page.star?.link ?? ""
        title: page.star?.title ?? ""
    }

    MangaBurst {
        visible: page.week.episodes > 1
        x: 462
        y: 164
        width: 132
        height: 128
        rays: 19
        fill: "#c4000f"
        size: page.fixed(30)
        text: page.hoursSaid ? page.week.episodes + "\n" + qsTr("episodes") : Math.round(page.week.seconds / 3600) >= 1 ? qsTr("%1 h").arg(Math.round(page.week.seconds / 3600)) + "!" : page.week.episodes + "!"
        rotation: 8
    }
    Rectangle {
        id: code
        x: 470
        y: 660
        width: 116
        height: 78
        color: "#fffdf8"
        readonly property string digits: "49" + String(page.week.number).padStart(4, "0") + Qt.formatDate(page.week.out, "yyMMdd")
        Repeater {
            model: 32
            Rectangle {
                required property int index
                readonly property int digit: Number(code.digits.charAt(index % code.digits.length))
                x: 7 + index * 3.2
                y: 6
                width: 1 + ((digit + index) % 3) * 0.7
                height: index < 2 || index > 29 || index === 15 ? 56 : 50
                color: "#1b1718"
            }
        }
        Text { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 } text: code.digits; color: "#1b1718"; font.pixelSize: 13 } // uilint: ok the digits of a barcode
    }

    Rectangle {
        y: 752
        width: parent.width
        height: 98
        color: "#1b1718"
        Text {
            anchors { fill: parent; margins: 10; leftMargin: 18; rightMargin: 18 }
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: page.main_?.text ?? ""
            color: "#ffe200"
            wrapMode: Text.Wrap
            font.pixelSize: 44 // uilint: ok a printed page, scaled as a whole
            fontSizeMode: Text.Fit
            minimumPixelSize: 24
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 0.95
        }
    }
    Rectangle { anchors.fill: parent; color: "transparent"; border { width: 3; color: "#1b1718" } }
}
