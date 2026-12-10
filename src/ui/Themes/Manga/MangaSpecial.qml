pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Item {
    id: page
    required property int leaf
    // scope is the open book, for the year, picks, feast and the smallest letter size
    required property var scope
    width: 600
    height: 850
    function fixed(n) { return n / Ui.uiScale }

    readonly property var facts: scope.yearly
    readonly property var shows: facts.all ?? []
    readonly property real seconds: facts.seconds ?? 0
    readonly property int small: scope.least

    Rectangle { anchors.fill: parent; color: "#fffdf8" }
    Loader { anchors.fill: parent; sourceComponent: [cover, figures, best, holidays, holidays, back][page.leaf] }

    component Band: Rectangle {
        property alias text: words.text
        width: 600
        height: 86
        color: "#c4000f"
        Text {
            id: words
            anchors.centerIn: parent
            width: parent.width - 32
            horizontalAlignment: Text.AlignHCenter
            color: "#ffffff"
            font.pixelSize: 42 // uilint: ok a printed page, scaled as a whole
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 24
        }
        Rectangle { anchors.top: parent.bottom; width: parent.width; height: 5; color: "#1b1718" }
    }

    Component {
        id: cover
        Item {
            Rectangle { width: 600; height: 150; color: "#ffe200" }
            Rectangle { y: 150; width: 600; height: 6; color: "#1b1718" }
            Picture { x: 16; y: 20; width: 320; height: width * 212 / 640; source: "qrc:/App/resources/themes/manga/logo.webp"; mipmap: true }
            Text { x: 360; y: 30; width: 224; horizontalAlignment: Text.AlignRight; text: page.scope.year; color: "#1b1718"; font.pixelSize: 68 } // uilint: ok a printed page, scaled as a whole
            Text { x: 360; y: 104; width: 224; horizontalAlignment: Text.AlignRight; text: Ui.dateText(new Date(Ui.now), "dayLong"); color: "#1b1718"; font.pixelSize: page.small; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14 } // uilint: ok a printed page, scaled as a whole
            MangaWords {
                x: 18
                y: 176
                text: page.scope.feastName
                size: page.fixed(52)
                most: 564
                rows: 2
            }
            Rectangle {
                x: 110
                y: 300
                width: 380
                height: 380 * 360 / 300
                color: "#1b1718"
                Picture {
                    anchors { fill: parent; margins: 5 }
                    source: page.scope.feastId !== "" ? "qrc:/App/resources/themes/manga/feast-" + page.scope.feastId + ".webp" : ""
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                }
            }
            Rectangle {
                x: 16
                y: 776
                width: 568
                height: 60
                color: "#1b1718"
                Text {
                    anchors { fill: parent; margins: 10 }
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("Your year in shows and what to watch next")
                    color: "#ffe200"
                    font.pixelSize: 30 // uilint: ok a printed page, scaled as a whole
                    fontSizeMode: Text.Fit
                    minimumPixelSize: 18
                }
            }
        }
    }

    component Figure: Rectangle {
        id: box
        property string figure: ""
        property string words: ""
        width: 272
        height: 180
        color: "#fffdf8"
        border { width: 5; color: "#1b1718" }
        Column {
            anchors.centerIn: parent
            width: parent.width - 24
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: box.figure; color: "#c4000f"; font.pixelSize: 64; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 26 } // uilint: ok a printed page, scaled as a whole
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: box.words; color: "#1b1718"; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; font.pixelSize: page.small } // uilint: ok a printed page, scaled as a whole
        }
    }

    Component {
        id: figures
        Item {
            Band { text: qsTr("Your year in shows") }
            Grid {
                x: 18
                y: 112
                columns: 2
                spacing: 20
                Figure { figure: Math.round(page.seconds / 3600); words: qsTr("hours watched") }
                Figure { figure: page.facts.episodes ?? 0; words: qsTr("episodes") }
                Figure { figure: (page.facts.days ?? []).filter(s => s > 0).length; words: qsTr("days with something on") }
                Figure { figure: page.shows.length; words: qsTr("shows") }
                Figure { figure: (page.facts.begun ?? []).length; words: qsTr("shows begun") }
                Figure { figure: (page.facts.done ?? []).length; words: qsTr("shows finished") }
            }
            Column {
                x: 24
                y: 710
                width: 552
                spacing: 8
                Repeater {
                    model: [
                        page.facts.spree ? qsTr("Biggest day: %1 episodes of %2").arg(page.facts.spree.episodes).arg(page.facts.spree.title) : "",
                        page.facts.late ? qsTr("Latest night: still watching at %1:00").arg(page.facts.late.hour) : ""
                    ].filter(line => line !== "")
                    Text { required property string modelData; width: 552; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: modelData; color: "#1b1718"; font.pixelSize: page.small } // uilint: ok a printed page, scaled as a whole
                }
            }
        }
    }

    component Choice: AbstractButton {
        id: choice
        property var row: ({ link: "", title: "", cover: "" })
        property string under: ""
        property real high: 250
        property real wide: 270
        width: wide
        height: high + 96
        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        Accessible.name: row.title
        Keys.onPressed: event => Ui.clickOnEnter(event, choice)
        onClicked: page.scope.show(row)
        background: Rectangle { color: choice.hovered ? "#ffe200" : "transparent"; border { width: choice.hovered || choice.visualFocus ? 3 : 0; color: "#1b1718" } }
        Place.pointer: Qt.PointingHandCursor
        MangaPoster {
            x: Math.round((parent.width - width) / 2)
            y: Math.round((choice.high - height) / 2) + 6
            boxWide: choice.width - 16
            boxHigh: choice.high - 4
            source: choice.row.cover
            decode: 360
        }
        Column {
            y: choice.high + 8
            x: 6
            width: parent.width - 12
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; lineHeight: 0.9; elide: Text.ElideRight; text: choice.row.title; color: "#1b1718"; font.pixelSize: Math.max(22, page.small) } // uilint: ok a printed page, scaled as a whole
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: choice.under; color: "#463d3f"; font.pixelSize: page.small } // uilint: ok a printed page, scaled as a whole
        }
        Tip { visible: choice.hovered; text: choice.row.title }
    }

    Component {
        id: best
        Item {
            Band { text: qsTr("What you watched most") }
            Grid {
                x: 14
                y: 104
                columns: 2
                columnSpacing: 32
                rowSpacing: 4
                Repeater {
                    model: page.shows.slice(0, 4)
                    Choice {
                        required property var modelData
                        row: modelData
                        under: Ui.spanText(modelData.seconds)
                        high: 264
                    }
                }
            }
            Text {
                visible: page.shows.length === 0
                anchors.centerIn: parent
                text: qsTr("Nothing was watched")
                color: "#1b1718"
                font.pixelSize: 30 // uilint: ok a printed page, scaled as a whole
            }
        }
    }

    Component {
        id: holidays
        Item {
            id: advice
            readonly property var list: page.scope.picks.slice(page.leaf === 3 ? 0 : 4, page.leaf === 3 ? 4 : 8)
            Band { color: "#0a6e36"; text: page.leaf === 3 ? qsTr("What to watch over the holidays") : qsTr("And for the long nights") }
            Grid {
                x: 14
                y: 104
                columns: 2
                columnSpacing: 32
                rowSpacing: 4
                Repeater {
                    model: advice.list
                    Choice {
                        required property var modelData
                        row: modelData
                        under: modelData.planned ? qsTr("Planned") : qsTr("Left half way")
                        high: 264
                    }
                }
            }
            Text {
                visible: advice.list.length === 0
                anchors.centerIn: parent
                width: 440
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: page.leaf === 3 ? qsTr("Add shows to Planned and they appear here.") : ""
                color: "#1b1718"
                font.pixelSize: 30 // uilint: ok a printed page, scaled as a whole
            }
        }
    }

    Component {
        id: back
        Item {
            id: ended
            readonly property var seen: (page.facts.done ?? []).map(title => page.shows.find(show => show.title === title)).filter(show => show)
            Band { text: qsTr("Seen to the end") }
            Text {
                visible: ended.seen.length === 0
                x: 30
                y: 120
                width: 540
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("No show finished yet. The holidays are long.")
                color: "#1b1718"
                font.pixelSize: 30 // uilint: ok a printed page, scaled as a whole
            }
            Grid {
                x: Math.round((600 - width) / 2)
                y: 104
                columns: ended.seen.length > 4 ? 3 : 2
                columnSpacing: 8
                rowSpacing: 4
                Repeater {
                    model: ended.seen.slice(0, 6)
                    Choice {
                        required property var modelData
                        row: modelData
                        under: Ui.spanText(modelData.seconds)
                        wide: ended.seen.length > 4 ? 186 : 270
                        high: 218
                    }
                }
            }
            Picture {
                visible: ended.seen.length < 3
                x: 120
                y: ended.seen.length === 0 ? 220 : 430
                width: 360
                height: 736 - y
                source: page.scope.feastId !== "" ? "qrc:/App/resources/themes/manga/feast-" + page.scope.feastId + ".webp" : ""
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
            Rectangle {
                y: 740
                width: 600
                height: 110
                color: "#1b1718"
                Picture { anchors.centerIn: parent; width: 260; height: width * 212 / 640; source: "qrc:/App/resources/themes/manga/logo.webp"; mipmap: true }
            }
        }
    }
}
