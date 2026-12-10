import QtQuick
import App

Item {
    id: thing
    property bool on: false
    property int wait: 0
    property int pace: 200
    property real big: 1.3
    property real askew: 0
    property real home: 0
    property real k: 0
    opacity: k > 0 ? 1 : 0
    scale: big + (1 - big) * k
    rotation: home + askew * (1 - k)
    onOnChanged: {
        come.stop()
        k = 0
        if (on) come.start()
    }
    Component.onCompleted: if (on) come.start()
    SequentialAnimation {
        id: come
        PauseAnimation { duration: Theme.dur(thing.wait) }
        NumberAnimation { target: thing; property: "k"; from: 0.02; to: 1; duration: Theme.dur(thing.pace); easing.type: Easing.InQuad }
    }
}
