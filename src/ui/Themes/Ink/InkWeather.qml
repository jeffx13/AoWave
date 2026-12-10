import QtQuick
import App

ShaderEffect {
    id: weather
    readonly property bool rains: World.weather === "rain" || World.weather === "storm"
    readonly property bool snows: World.weather === "snow" || !rains && ["christmas", "solstice"].includes(World.feast)
    readonly property bool falls: snows || rains
    property size px: Qt.size(width, height)
    property real t: clock.time
    property real kind: snows ? 1 : 0
    property real much: World.weather === "" || World.weather === "clear" ? 0.3 : 0.22 + 0.36 * World.fall
    property real wind: (snows ? 0.08 : -0.12) * (0.4 + World.wind * 1.6)
    // for rain and snow moon.x is the fade-in width, so no straight edge shows by the words
    property point moon: Qt.point(Ui.sp(220), 0)
    property real radius: 0
    property real night: Theme.night ? 1 : 0
    property color ink: snows ? (Theme.night ? "#a08b919e" : "#a08e95a2") : (Theme.night ? "#b9c2d4" : "#2a3040")
    property real foot: 0.45
    visible: falls
    opacity: 0.8
    fragmentShader: "qrc:/App/src/ui/shaders/ink_sky.frag.qsb"
    property SlowClock clock: SlowClock { on: weather.visible && weather.shows && Theme.alive && !Theme.reduceMotion }
    // whether the page it lies on is the one in sight
    property bool shows: true
}
