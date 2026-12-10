import QtQuick
import App

ShaderEffect {
    id: sky
    readonly property string kind: ["rain", "snow", "fog", "storm"].includes(World.weather) ? World.weather : ""
    visible: kind !== ""
    // a storm is drawn as rain, its flashes would tire the eyes
    readonly property real mode: ({ rain: 0, snow: 1, fog: 2, storm: 0 })[kind] ?? 0
    readonly property SlowClock clock: SlowClock { on: sky.visible && sky.width > 0 && Theme.alive && !Theme.reduceMotion }
    readonly property real time: clock.time
    readonly property size area: Qt.size(width, height)
    property color ink: Theme.night ? "#f7f1e6" : "#1b1718"
    property color paper: "#fffdf8"
    opacity: kind === "fog" ? 0.45 : 0.9
    fragmentShader: "qrc:/App/src/ui/shaders/manga_sky.frag.qsb"
}
