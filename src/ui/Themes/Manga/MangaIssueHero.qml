pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    required property MangaWeek week
    width: 600
    height: 850
    function fixed(n) { return n / Ui.uiScale }

    readonly property var hero: week.hero
    readonly property var story: hero ? App.keepsakes.story(hero.link) : ({})

    MangaPaper { anchors.fill: parent; dark: false; color: "#fbf9f3" }
    Rectangle {
        width: parent.width
        height: 74
        color: "#c4000f"
        Text { anchors.centerIn: parent; width: 560; horizontalAlignment: Text.AlignHCenter; text: qsTr("This week's hero"); color: "#ffffff"; font.pixelSize: 40; fontSizeMode: Text.HorizontalFit; style: Text.Outline; styleColor: "#1b1718" } // uilint: ok a printed page, scaled as a whole
    }

    MangaWords {
        id: title
        visible: page.hero !== null
        x: 18
        y: 92
        text: page.hero?.title ?? ""
        size: page.fixed(text.length > 22 ? 32 : 46)
        most: 560
        rows: 2
    }
    Text {
        visible: page.hero === null
        anchors.centerIn: parent
        width: 460
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: qsTr("No hero this week. The pages wait.")
        color: "#1b1718"
        font.pixelSize: 34 // uilint: ok a printed page, scaled as a whole
    }

    MangaPoster {
        id: art
        visible: page.hero !== null
        x: 22
        y: 206
        boxWide: 376
        boxHigh: 620
        rim: 5
        decode: 700
        source: page.hero?.cover ?? ""
        link: page.hero?.link ?? ""
        title: page.hero?.title ?? ""
    }

    Column {
        visible: page.hero !== null
        x: art.x + art.width + 16
        y: 206
        width: 582 - x
        spacing: 20
        MangaBurst {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(200, parent.width + 8)
            height: 150
            rays: 19
            fill: "#ffe200"
            ink: "#1b1718"
            size: page.fixed(20)
            room: width * 0.6
            text: qsTr("%1% of\nyour week").arg(Math.round(100 * (page.hero?.seconds ?? 0) / Math.max(1, page.week.seconds)))
            rotation: 5
        }
        Repeater {
            model: page.hero === null ? [] : [
                qsTr("%1 this week · %2").arg(page.week.count(page.hero.episodes ?? 0)).arg(Ui.spanText(page.hero.seconds)),
                page.story.from ? qsTr("Following since %1").arg(Ui.dateText(page.week.day(page.story.from), "dayLongYear")) : "",
                (page.story.days ?? 0) > 1 ? qsTr("%1 days together, %2 in all").arg(page.story.days).arg(Ui.spanText(page.story.seconds)) : ""
            ].filter(part => part !== "")
            delegate: Rectangle {
                required property string modelData
                width: parent.width
                height: said.implicitHeight + 20
                color: "#fffdf8"
                border { width: 3; color: "#1b1718" }
                Text { id: said; x: 10; y: 10; width: parent.width - 20; text: parent.modelData; color: "#1b1718"; font.pixelSize: Math.max(22, page.week.least); wrapMode: Text.Wrap } // uilint: ok a printed page, scaled as a whole
            }
        }
    }
}
