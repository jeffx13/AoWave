pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    required property MangaWeek week
    width: 600
    height: 850

    readonly property int fit: 12
    readonly property var rows: week.shows.length > fit ? week.shows.slice(0, fit - 1) : week.shows
    readonly property var named: {
        const listed = rows.map(show => show.title)
        return week.begun.concat(week.done).filter((title, i, all) => all.indexOf(title) === i && !listed.includes(title))
    }
    readonly property real high: Math.min(134, 680 / Math.max(1, rows.length + (week.shows.length > fit ? 1 : 0)))
    readonly property real art: Math.max(62, Math.round((high - 8) * 0.7))

    MangaPaper { anchors.fill: parent; dark: false; color: "#fbf9f3" }
    Rectangle {
        width: parent.width
        height: 74
        color: "#00a0e9"
        Text { x: 20; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Contents"); color: "#fffdf8"; font.pixelSize: 40; style: Text.Outline; styleColor: "#1b1718" } // uilint: ok a printed page, scaled as a whole
        Text { anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter } text: qsTr("No. %1").arg(page.week.number); color: "#1b1718"; font.pixelSize: 24 } // uilint: ok a printed page, scaled as a whole
    }
    Rectangle { y: 74; width: parent.width; height: 4; color: "#1b1718" }
    Text {
        visible: page.rows.length === 0
        anchors.centerIn: parent
        text: qsTr("Nothing was watched")
        color: "#1b1718"
        font.pixelSize: 30 // uilint: ok a printed page, scaled as a whole
    }

    Column {
        x: 22
        y: 94
        width: parent.width - 44
        Repeater {
            model: page.rows
            delegate: Item {
                id: row
                required property int index
                required property var modelData
                readonly property bool begun: page.week.begun.includes(modelData.title)
                readonly property bool ended: page.week.done.includes(modelData.title)
                width: parent.width
                height: page.high
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 42
                    height: Math.min(42, row.height - 8)
                    color: "#1b1718"
                    Text { anchors.centerIn: parent; text: row.index + 1; color: "#fffdf8"; font.pixelSize: 22 } // uilint: ok a printed page, scaled as a whole
                }
                MangaPoster {
                    x: 52 + Math.round((page.art - width) / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    boxWide: page.art
                    boxHigh: row.height - 8
                    decode: 260
                    source: row.modelData.cover
                }
                Column {
                    x: 64 + page.art
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x
                    Item {
                        width: parent.width
                        height: title.height
                        Text {
                            id: title
                            width: Math.min(implicitWidth, parent.width - flag.width - 16)
                            text: row.modelData.title
                            color: "#1b1718"
                            elide: Text.ElideRight
                            font.pixelSize: row.height > 100 ? 32 : row.height > 56 ? 26 : 21 // uilint: ok a printed page, scaled as a whole
                        }
                        Text {
                            x: title.width + 6
                            width: Math.max(0, parent.width - x - flag.width - 6)
                            text: "· · · · · · · · · · · · · · · · · · · · · · · · · · · · · ·"
                            clip: true
                            color: "#8a8284"
                            font.pixelSize: title.font.pixelSize
                        }
                        Rectangle {
                            id: flag
                            visible: row.begun || row.ended
                            anchors { right: parent.right; verticalCenter: title.verticalCenter }
                            width: visible ? mark.implicitWidth + 16 : 0
                            height: 26
                            color: row.ended ? "#e60012" : "#ffe200"
                            border { width: 2; color: "#1b1718" }
                            Text { id: mark; anchors.centerIn: parent; text: row.ended ? qsTr("Final") : qsTr("New"); color: row.ended ? "#fffdf8" : "#1b1718"; font.pixelSize: page.week.least } // uilint: ok a printed page, scaled as a whole
                        }
                    }
                    Text {
                        visible: row.height > 44
                        text: (row.modelData.episodes > 0 ? page.week.count(row.modelData.episodes) + " · " : "") + Ui.spanText(row.modelData.seconds)
                        color: "#463d3f"
                        font.pixelSize: Math.max(page.week.least, row.height > 100 ? 24 : 0) // uilint: ok a printed page, scaled as a whole
                    }
                }
            }
        }
        Text {
            visible: page.week.shows.length > page.fit
            height: page.high
            verticalAlignment: Text.AlignVCenter
            text: qsTr("And %1 more shows").arg(page.week.shows.length - page.rows.length)
            color: "#1b1718"
            font.pixelSize: 22 // uilint: ok a printed page, scaled as a whole
        }
    }
    Text {
        visible: page.named.length > 0
        x: 24
        y: 790
        width: 552
        text: qsTr("Also in this week: %1").arg(page.named.join(" · "))
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: "#1b1718"
        font.pixelSize: page.week.least // uilint: ok a printed page, scaled as a whole
    }
}
