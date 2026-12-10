import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: card
    property bool dark: Theme.night
    readonly property var inks: Scenes.inks(dark)
    property color color: inks.slip
    // where the red margin line runs, 0 for none
    property real margin: 0
    property var fall: [1, 2, 5, 10]
    ScrapCut { anchors.fill: parent; color: card.color; dark: card.dark; rest: card.fall }
    Rectangle { visible: card.margin > 0; x: card.margin; width: 1.5; height: parent.height; color: card.inks.redRule }
}
