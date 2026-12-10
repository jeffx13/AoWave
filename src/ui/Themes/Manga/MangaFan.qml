pragma ComponentBehavior: Bound
import QtQuick
import App

Rectangle {
    id: fan
    property var covers: []
    color: Theme.night ? "#c5006c" : "#e5007f"
    clip: true
    MangaSky { anchors.fill: parent }
    Picture { anchors.fill: parent; source: "qrc:/App/resources/themes/manga/speed.webp"; opacity: 0.35; asynchronous: true; mipmap: true }
    Row {
        id: row
        // between the page's name and the switch at its right
        x: Math.round(fan.width * 0.34)
        y: Ui.barHeight + Ui.sp(4)
        spacing: Ui.sp(14)
        readonly property real high: fan.height - y - Ui.sp(10)
        readonly property int fit: Math.max(0, Math.floor((fan.width * 0.4) / (high * 0.72 + spacing)))
        Repeater {
            model: fan.covers.slice(0, Math.min(7, row.fit))
            delegate: MangaPoster {
                required property int index
                required property var modelData
                source: modelData
                boxHigh: row.high
                decode: 240
                rotation: [-2, 1.5, -1, 2, -1.5, 1, -2][index % 7]
                antialiasing: true
            }
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: "#1b1718" }
}
