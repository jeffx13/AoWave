pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    required property MangaWeek week
    width: 600
    height: 850
    function fixed(n) { return n / Ui.uiScale }

    readonly property real change: week.seconds - week.before
    // no week before to stand beside, or neither has anything in it
    readonly property bool nothing: week.number === 1 || week.before <= 0 && week.seconds <= 0
    readonly property var told: {
        const all = []
        if (week.spree) all.push({ kind: "spree", figure: "×" + week.spree.episodes, words: qsTr("%1 in one day").arg(week.spree.title), show: week.showFor(week.spree.title) })
        if (week.late) all.push({ kind: "late", figure: week.late.hour + ":00", words: qsTr("Latest night: %1").arg(week.weekday(week.late.day)) })
        if (week.done.length > 0) all.push({ kind: "done", figure: String(week.done.length), words: week.done.length === 1 ? qsTr("Finished: %1").arg(week.done[0]) : qsTr("Shows finished"), show: week.showFor(week.done[0]) })
        if (week.begun.length > 0) all.push({ kind: "begun", figure: String(week.begun.length), words: week.begun.length === 1 ? qsTr("Begun: %1").arg(week.begun[0]) : qsTr("Shows begun"), show: week.showFor(week.begun[0]) })
        all.push({ kind: "days", figure: week.activeDays + "/7", words: qsTr("Days with an episode") })
        if (all.length < 2) all.push({ kind: "shows", figure: String(week.shows.length), words: qsTr("Shows on screen") })
        return all.slice(0, 2)
    }

    MangaPaper { anchors.fill: parent; dark: false; color: "#fbf9f3" }
    Rectangle {
        width: parent.width
        height: 74
        color: "#1b1718"
        Text { x: 20; anchors.verticalCenter: parent.verticalCenter; width: 380; text: qsTr("The week in numbers"); color: "#ffe200"; font.pixelSize: 36; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20 } // uilint: ok a printed page, scaled as a whole
        Text { anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter } text: Ui.dateText(page.week.from, "day") + " – " + Ui.dateText(page.week.day(page.week.data.to), "day"); color: "#fffdf8"; font.pixelSize: 20 } // uilint: ok a printed page, scaled as a whole
    }

    MangaCut {
        x: 18
        y: 90
        width: 564
        height: 250
        rim: 5
        b: Qt.point(width, 0)
        c: Qt.point(width, height - 34)
        d: Qt.point(0, height)
        MangaFx { x: 6; y: 6; width: 552; height: 206; mode: 0; from: Qt.point(width * 0.5, height * 0.5); to: Qt.point(190, 62); seed: page.week.number }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 56
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, 500)
                text: Ui.spanText(page.week.seconds)
                color: "#1b1718"
                font.pixelSize: 80 // uilint: ok a printed page, scaled as a whole
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 30
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: page.week.seconds > 0 ? qsTr("in front of the screen") : qsTr("the screen stayed dark"); color: "#1b1718"; font.pixelSize: 23 } // uilint: ok a printed page, scaled as a whole
        }
    }

    MangaCut {
        x: 18
        y: 318
        width: 272
        height: 232
        rim: 5
        a: Qt.point(0, 34)
        b: Qt.point(width, 8)
        c: Qt.point(width - 26, height)
        d: Qt.point(0, height)
        MangaFx { x: 5; y: 110; width: 240; height: 117; mode: 1; from: Qt.point(0, 0); to: Qt.point(0, height); pitch: 8 }
        Text {
            x: 0
            y: 54
            width: parent.width - 20
            horizontalAlignment: Text.AlignHCenter
            text: page.week.episodes
            color: "#1b1718"
            font.pixelSize: 108 // uilint: ok a printed page, scaled as a whole
            style: Text.Outline
            styleColor: "#fffdf8"
        }
        Rectangle {
            x: (parent.width - width) / 2 - 10
            y: parent.height - 46
            width: what.implicitWidth + 20
            height: 32
            color: "#1b1718"
            Text { id: what; anchors.centerIn: parent; text: page.week.episodes === 1 ? qsTr("episode") : qsTr("episodes"); color: "#fffdf8"; font.pixelSize: 21 } // uilint: ok a printed page, scaled as a whole
        }
    }

    MangaCut {
        x: 278
        y: 312
        width: 304
        height: 238
        rim: 5
        fill: page.change < 0 ? "#2b2629" : "#ffe200"
        a: Qt.point(28, 20)
        b: Qt.point(width, 0)
        c: Qt.point(width, height)
        d: Qt.point(0, height)
        Column {
            x: 24
            y: page.week.least > 19 ? 22 : 30
            width: parent.width - 32
            spacing: 0
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: page.nothing ? "—" : (page.change < 0 ? "▼" : "▲")
                color: page.change < 0 ? "#fffdf8" : "#e60012"
                font.pixelSize: 44 // uilint: ok a printed page, scaled as a whole
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: page.week.number === 1 ? qsTr("First issue") : Ui.spanText(Math.abs(page.change))
                color: page.change < 0 ? "#fffdf8" : "#1b1718"
                font.pixelSize: 44 // uilint: ok a printed page, scaled as a whole
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }
            Text {
                width: parent.width
                height: 62
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                fontSizeMode: Text.Fit
                minimumPixelSize: page.week.least
                lineHeight: 0.9
                text: page.nothing ? qsTr("nothing to beat yet") : page.change < 0 ? qsTr("less than the week before") : qsTr("more than the week before")
                color: page.change < 0 ? "#fffdf8" : "#1b1718"
                font.pixelSize: Math.max(19, page.week.least) // uilint: ok a printed page, scaled as a whole
            }
        }
    }

    MangaCut {
        x: 18
        y: 562
        width: 564
        height: 142
        rim: 5
        Repeater {
            model: 7
            delegate: Item {
                id: day
                required property int index
                readonly property real most: Math.max(1, ...page.week.days)
                readonly property real seconds: page.week.days[index] ?? 0
                readonly property bool best: seconds > 0 && seconds === most
                x: 24 + index * 76
                y: 12
                width: 60
                height: 118
                Repeater {
                    model: day.seconds > 0 ? Math.max(1, Math.round(day.seconds / day.most * 9)) : 0
                    Rectangle {
                        required property int index
                        x: (index % 2) * 3
                        y: 84 - index * 9
                        width: 54
                        height: 8
                        color: day.best ? "#e60012" : "#1b1718"
                    }
                }
                Rectangle { y: 93; width: 60; height: 3; color: "#1b1718" }
                Text { anchors.horizontalCenter: parent.horizontalCenter; y: 99; text: Qt.locale().dayName((day.index + 1) % 7, Locale.ShortFormat); color: "#1b1718"; font.pixelSize: 17 } // uilint: ok a printed page, scaled as a whole
            }
        }
    }

    Repeater {
        model: page.told
        delegate: MangaCut {
            id: card
            required property int index
            required property var modelData
            readonly property bool night: modelData.kind === "late"
            readonly property string cover: modelData.show?.cover ?? ""
            x: index === 0 ? 18 : 306
            y: 712
            width: 276
            height: 128
            rim: 5
            fill: night ? "#1b1718" : "#fffdf8"
            a: Qt.point(index === 0 ? 0 : 14, 0)
            c: Qt.point(width - (index === 0 ? 14 : 0), height)
            d: Qt.point(0, height)
            MangaPoster {
                id: face
                visible: card.cover !== ""
                x: (card.index === 0 ? 8 : 20) + Math.round((66 - width) / 2)
                anchors.verticalCenter: parent.verticalCenter
                boxWide: 66
                boxHigh: 96
                decode: 240
                source: card.cover
            }
            Column {
                x: face.visible ? (card.index === 0 ? 82 : 94) : 18
                anchors.verticalCenter: parent.verticalCenter
                width: card.width - x - 18
                Text { width: parent.width; text: card.modelData.figure; color: card.night ? "#ffe200" : "#e60012"; font.pixelSize: 40; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 22 } // uilint: ok a printed page, scaled as a whole
                Text { width: parent.width; text: card.modelData.words; color: card.night ? "#fffdf8" : "#1b1718"; font.pixelSize: Math.max(18, page.week.least); wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight } // uilint: ok a printed page, scaled as a whole
            }
        }
    }
}
