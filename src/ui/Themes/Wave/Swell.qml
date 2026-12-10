import QtQuick
import App

// the kinds are the rows of swells.png
ShaderEffect {
    id: swell
    property real kind: 0
    property real period: Ui.sp(60)
    property real phase: 0
    property real crest: 0
    property real fill: 1
    property color water: Theme.pal.chosen
    property color foam: "#fffaf0"
    // seconds to run one wave's length on; 0 stands
    property real lap: 0
    readonly property size area: Qt.size(width, height)
    property Image swells: Picture { source: "qrc:/App/resources/themes/wave/swells.png" }
    fragmentShader: "qrc:/App/src/ui/shaders/swell.frag.qsb"
    NumberAnimation on phase {
        running: swell.lap > 0 && swell.visible && Theme.alive && !Theme.reduceMotion
        from: 0
        to: 1
        duration: swell.lap * 1000
        loops: Animation.Infinite
    }
}
