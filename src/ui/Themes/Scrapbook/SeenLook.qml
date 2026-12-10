import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property real t: Math.pow(control.stamp ?? 1, 1.67)
    opacity: Math.min(1, t / 0.12)
    scale: t < 0.12 ? 1.6 - 0.42 * t : t < 0.62 ? 1.55 - 1.24 * (t - 0.12) : t < 0.8 ? 0.93 + 0.61 * (t - 0.62) : 1.04 - 0.2 * (t - 0.8)
    Tinted {
        anchors.fill: parent
        rotation: -9
        source: "qrc:/App/resources/themes/scrapbook/seen.webp"
        ink: look.overlay || Theme.night ? Scenes.dark.stamp : Scenes.day.stamp
    }
}
