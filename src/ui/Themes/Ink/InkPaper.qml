import QtQuick
import App

Rectangle {
    color: Theme.pal.paper
    Picture {
        anchors.fill: parent
        source: "qrc:/App/resources/themes/ink/" + (Theme.night ? "paper-night.webp" : "paper.webp")
        fillMode: Image.Tile
        verticalAlignment: Image.AlignTop
        horizontalAlignment: Image.AlignLeft
    }
}
