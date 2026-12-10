import QtQuick
import QtQuick.Controls

ScrollBar {
    id: bar

    property color barColor: Theme.accent
    property real  barOpacity: 0.45
    property bool  showTrack: true
    readonly property bool overlay: Ui.inOverlay(bar)

    policy: ScrollBar.AsNeeded
    width: 8

    contentItem: Rectangle {
        visible: bar.size < 1.0
        radius: width / 2
        color: bar.barColor
        opacity: bar.pressed ? 1.0 : (bar.hovered ? Math.min(1.0, bar.barOpacity + 0.25) : bar.barOpacity)
        Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
    }

    background: Rectangle {
        visible: bar.showTrack && bar.size < 1.0
        radius: width / 2
        color: bar.overlay ? Theme.overlayFill : Theme.surfaceAlt
    }
}
