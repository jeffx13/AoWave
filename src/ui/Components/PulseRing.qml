import QtQuick

Rectangle {
    id: ring

    property color ringColor: Theme.accent
    property real  peakOpacity: 0.4
    property real  peakScale: 1.3
    property int   period: 2000
    property bool  running: true
    readonly property bool animated: running && !Theme.reduceMotion

    color: "transparent"
    border.color: ringColor
    border.width: 1
    opacity: 0

    // a few pulses, not endless: an endless one keeps the whole window drawing
    SequentialAnimation on opacity {
        loops: 3
        running: ring.animated
        onRunningChanged: if (!running) ring.opacity = 0
        NumberAnimation { to: ring.peakOpacity; duration: Theme.dur(ring.period / 2); easing.type: Easing.OutCubic }
        NumberAnimation { to: 0.0;              duration: Theme.dur(ring.period / 2); easing.type: Easing.InCubic }
    }
    NumberAnimation on scale {
        loops: 3
        running: ring.animated
        onRunningChanged: if (!running) ring.scale = 1
        from: 1.0
        to: ring.peakScale
        duration: Theme.dur(ring.period)
    }
}
