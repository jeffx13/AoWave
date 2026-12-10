import QtQuick

Rectangle {
    id: sweep
    property real strength: 0.07
    property color tint: Theme.textPrimary
    readonly property SlowClock clock: SlowClock { on: sweep.visible && sweep.width > 0 }

    width: parent.width * 0.6
    height: parent.height
    x: -width + (parent.width + width) * Ui.shimmer
    rotation: 12
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.5; color: Qt.alpha(sweep.tint, sweep.strength) }
        GradientStop { position: 1.0; color: "transparent" }
    }
}
