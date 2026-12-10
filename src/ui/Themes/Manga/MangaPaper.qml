import QtQuick
import App

Rectangle {
    id: paper
    readonly property real size: 0.5 * Ui.uiScale
    property bool dark: Theme.night
    color: Theme.pal.paper
    clip: true
    Picture {
        width: parent.width / paper.size
        height: parent.height / paper.size
        scale: paper.size
        transformOrigin: Item.TopLeft
        source: "qrc:/App/resources/themes/manga/" + (paper.dark ? "paper-night.webp" : "paper.webp")
        fillMode: Image.Tile
        verticalAlignment: Image.AlignTop
        horizontalAlignment: Image.AlignLeft
    }
}
