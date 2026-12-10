import QtQuick
import App

Rectangle {
    id: tide
    property real place: 0
    // the swell lifts each a little later than the one to its left
    readonly property real beat: Ui.shimmer * Math.PI * 2 - place * 0.7
    function level(at, late) { return height * (at + 0.055 * Math.sin(beat - late)) }
    readonly property SlowClock clock: SlowClock { on: tide.visible && tide.width > 0 }
    clip: true
    gradient: Gradient {
        GradientStop { position: 0; color: Theme.night ? "#0d1a33" : "#e9b9a0" }
        GradientStop { position: 0.55; color: Theme.night ? "#2a4a72" : "#f6e3bd" }
    }
    // the moon, since no red sun stands behind this sea
    Rectangle {
        visible: Theme.night
        x: tide.width * 0.64
        y: tide.height * 0.14
        width: tide.width * 0.2
        height: width
        radius: width / 2
        color: "#f6ecc4"
    }
    Swell {
        anchors.fill: parent
        kind: 1
        period: tide.width * 0.46
        water: Theme.night ? "#35648c" : "#6f9db5"
        foam: "#cfe0e2"
        phase: Ui.shimmer - tide.place * 0.2
        crest: tide.level(0.45, 0)
    }
    Picture {
        width: tide.width * 0.42
        height: width * 127 / 165
        x: tide.width * (0.2 + 0.05 * Math.sin(tide.beat))
        y: tide.level(0.57, 0.9) - height * 0.62
        rotation: 7 * Math.cos(tide.beat - 0.9)
        source: "qrc:/App/resources/themes/wave/boat.webp"
        mipmap: true
    }
    Swell {
        anchors.fill: parent
        kind: 2
        period: tide.width * 0.62
        water: "#2c5f94"
        foam: "#fbf4e2"
        phase: tide.place * 0.33 - Ui.shimmer
        crest: tide.level(0.59, 0.9)
    }
    Swell {
        anchors.fill: parent
        kind: 3
        period: tide.width * 0.8
        water: Theme.night ? "#132a4c" : "#17406b"
        foam: "#fbf4e2"
        phase: Ui.shimmer - tide.place * 0.13
        crest: tide.level(0.75, 1.8)
    }
}
