import QtQuick
import QtQuick.Effects
import App
import "scenes.js" as Scenes

Item {
    id: shade
    property bool dark: Theme.night
    readonly property var inks: Scenes.inks(dark)
    property real radius: 0
    property real spread: 0
    // down and blur of the close shadow, then of the wide one
    property var fall: [1, 2, 4, 9]
    RectangularShadow { anchors.fill: parent; radius: shade.radius; spread: shade.spread; offset: Qt.vector2d(0, shade.fall[2]); blur: shade.fall[3]; color: shade.inks.far }
    RectangularShadow { anchors.fill: parent; radius: shade.radius; spread: shade.spread; offset: Qt.vector2d(0, shade.fall[0]); blur: shade.fall[1]; color: shade.inks.near }
}
