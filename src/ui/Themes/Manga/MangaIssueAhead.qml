pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    required property MangaWeek week
    width: 600
    height: 850
    function fixed(n) { return n / Ui.uiScale }
    signal goTo(int number)

    // {date, shows} for those of the next seven days that have something
    readonly property var days: {
        const found = [], today = new Date(Ui.now)
        for (let i = 0; i < 7; ++i) {
            const date = new Date(today.getFullYear(), today.getMonth(), today.getDate() + i)
            const shows = week.schedule.filter(show => show.at.toDateString() === date.toDateString())
            if (shows.length > 0) found.push({ date: date, today: i === 0, shows: shows })
        }
        return found
    }
    readonly property int entries: days.reduce((all, day) => all + day.shows.length, 0)
    readonly property real row: Math.min(104, (690 - days.length * 12) / Math.max(1, Math.min(entries, 10)))
    readonly property var listed: {
        let left = 10
        return days.map(day => {
            const shows = day.shows.slice(0, Math.max(0, left))
            left -= shows.length
            return { date: day.date, today: day.today, shows: shows }
        }).filter(day => day.shows.length > 0)
    }

    MangaPaper { anchors.fill: parent; dark: false; color: "#fbf9f3" }
    Rectangle {
        width: parent.width
        height: 74
        color: "#e5007f"
        Text {
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            width: 560
            text: page.week.latest ? qsTr("Coming up this week") : qsTr("And the next week?")
            color: "#fffdf8"
            font.pixelSize: 38 // uilint: ok a printed page, scaled as a whole
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 22
            style: Text.Outline
            styleColor: "#1b1718"
        }
    }
    Rectangle { y: 74; width: parent.width; height: 4; color: "#1b1718" }

    Loader {
        anchors { fill: parent; topMargin: 90 }
        sourceComponent: page.week.latest ? ahead : then_
    }

    Component {
        id: ahead
        Item {
            MangaCut {
                visible: page.listed.length === 0
                x: 40
                y: 150
                width: 520
                height: 300
                rim: 5
                MangaFx { anchors { fill: parent; margins: 8 } mode: 0; from: Qt.point(width / 2, height / 2); to: Qt.point(200, 90) }
                Text {
                    anchors.centerIn: parent
                    width: 360
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: qsTr("No air times known. Shows you are watching appear here.")
                    color: "#1b1718"
                    font.pixelSize: 28 // uilint: ok a printed page, scaled as a whole
                }
            }
            Column {
                x: 18
                width: parent.width - 36
                spacing: 12
                Repeater {
                    model: page.listed
                    delegate: Item {
                        id: day
                        required property var modelData
                        width: parent.width
                        height: list.height
                        Rectangle {
                            width: 104
                            height: parent.height
                            color: day.modelData.today ? "#ffe200" : "#1b1718"
                            border { width: 3; color: "#1b1718" }
                            Column {
                                anchors.centerIn: parent
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.modelData.today ? qsTr("Today") : Qt.locale().dayName(day.modelData.date.getDay(), Locale.ShortFormat); color: day.modelData.today ? "#1b1718" : "#fffdf8"; font.pixelSize: 24 } // uilint: ok a printed page, scaled as a whole
                                Text { visible: day.height > 50; anchors.horizontalCenter: parent.horizontalCenter; text: Ui.dateText(day.modelData.date, "day"); color: day.modelData.today ? "#1b1718" : "#fffdf8"; font.pixelSize: Math.max(16, page.week.least) } // uilint: ok a printed page, scaled as a whole
                            }
                        }
                        Column {
                            id: list
                            x: 112
                            width: parent.width - x
                            Repeater {
                                model: day.modelData.shows
                                delegate: Item {
                                    id: show
                                    required property var modelData
                                    width: parent.width
                                    height: page.row
                                    MangaPoster {
                                        id: face
                                        anchors.verticalCenter: parent.verticalCenter
                                        boxWide: (show.height - 8) * 0.8
                                        boxHigh: show.height - 8
                                        decode: 240
                                        source: App.library.savedEntry(show.modelData.link).cover ?? ""
                                    }
                                    Column {
                                        x: face.width + 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - x
                                        Text { width: parent.width; text: show.modelData.title; elide: Text.ElideRight; color: "#1b1718"; font.pixelSize: page.row > 90 ? 28 : 23 } // uilint: ok a printed page, scaled as a whole
                                        Text {
                                            text: (show.modelData.episode > 0 ? "E" + show.modelData.episode + " · " : "") + (show.modelData.guess ? qsTr("expected") : Ui.clockText(show.modelData.at))
                                            color: "#463d3f"
                                            font.pixelSize: Math.max(page.row > 90 ? 21 : 17, page.week.least) // uilint: ok a printed page, scaled as a whole
                                        }
                                    }
                                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#55463d3f" }
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: page.entries > 10
                    text: page.entries === 11 ? qsTr("And 1 more show") : qsTr("And %1 more shows").arg(page.entries - 10)
                    color: "#1b1718"
                    font.pixelSize: Math.max(20, page.week.least) // uilint: ok a printed page, scaled as a whole
                }
            }
        }
    }

    Component {
        id: then_
        Item {
            MangaWeek { id: next; number: page.week.number + 1; schedule: [] }
            MangaPoster {
                x: 18 + Math.round((564 - width) / 2)
                y: 4
                boxWide: 564
                boxHigh: 410
                rim: 5
                decode: 700
                source: next.hero?.cover ?? ""
                visible: (next.hero?.cover ?? "") !== ""
            }
            MangaWords {
                x: 30
                y: 436
                text: next.headlines[0]?.text ?? ""
                size: page.fixed(36)
                most: 520
                rows: 3
                from: 1
            }
            AppButton {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 620
                text: qsTr("Read No. %1").arg(next.number)
                iconName: "arrow-right"
                onClicked: page.goTo(next.number)
            }
        }
    }
}
