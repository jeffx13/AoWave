import QtQuick

// the loading sweep over a placeholder, stepped by Ui's shared clock
Rectangle {
    id: sweep
    property real strength: 0.07
    readonly property bool live: visible && width > 0

    width: parent.width * 0.6
    height: parent.height
    x: -width + (parent.width + width) * Ui.shimmer
    rotation: 12
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.5; color: Qt.alpha(Theme.textPrimary, sweep.strength) }
        GradientStop { position: 1.0; color: "transparent" }
    }

    property bool counted: false
    function sync() {
        if (live === counted) return
        counted = live
        Ui.shimmerUsers += live ? 1 : -1
    }
    onLiveChanged: sync()
    Component.onCompleted: sync()
    Component.onDestruction: if (counted) Ui.shimmerUsers--
}
