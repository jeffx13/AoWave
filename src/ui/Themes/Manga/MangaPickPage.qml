pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: page
    property var show: ({ title: "", cover: "" })
    property bool verso: false
    property int number: 1
    // blank leaves the right page for what to do once the magazine has stopped
    property bool blank: false
    width: 600
    height: 850

    Rectangle { anchors.fill: parent; color: "#fffdf8" }
    Item {
        visible: !page.blank
        x: page.verso ? 22 : 16
        y: 22
        width: 562
        height: 786
        clip: true
        MangaFx {
            anchors { fill: parent; margins: -60 }
            mode: 0
            from: Qt.point(width / 2, height * 0.45)
            to: Qt.point(width * 0.4, height * 0.36)
            seed: page.number
        }
        MangaPoster {
            anchors.centerIn: parent
            boxWide: 520
            boxHigh: 700
            rim: 5
            decode: 700
            source: page.show.cover
        }
        Rectangle { anchors.fill: parent; color: "transparent"; border { width: 5; color: "#1b1718" } }
    }
    MangaWords {
        // the poster carries its own name, so it is said only under it, never over
        visible: !page.blank && text !== "" && !page.verso
        x: 32
        y: 850 - implicitHeight - 6
        text: page.show.title
        size: 44 / Ui.uiScale
        most: 520
    }
    Text {
        x: page.verso ? 24 : 600 - 24 - width
        y: 816
        text: page.number
        color: "#1b1718"
        font.pixelSize: 20 // uilint: ok a printed page, scaled as a whole
    }
}
