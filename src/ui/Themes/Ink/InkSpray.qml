import QtQuick
import App

Tinted {
    id: spray
    property bool moves: true
    property bool late: false
    source: "qrc:/App/resources/themes/ink/bamboo-spray.webp"
    ink: Theme.pal.text
    opacity: Theme.night ? 0.7 : 1
    readonly property SlowClock wind: SlowClock { on: spray.moves && spray.visible }
    readonly property real lean: 1.5 * Math.sin(wind.time * 0.593 + (late ? 0.64 : -0.34)) - 0.1
    transform: Rotation { origin.x: spray.width; origin.y: spray.height * 0.66; angle: spray.lean }
}
