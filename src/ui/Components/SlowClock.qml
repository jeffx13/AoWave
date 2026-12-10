import QtQuick

// for slow motion on the shared 30 Hz clock, as an animation redraws at the screen's rate
QtObject {
    id: own
    property bool on: false
    property real time: 0
    property bool counted: false
    function count() {
        if (gone || on === counted) return
        counted = on
        Ui.shimmerUsers += on ? 1 : -1
    }
    onOnChanged: count()
    Component.onCompleted: count()
    // it gives its place back once, though "on" may still change as it goes
    property bool gone: false
    Component.onDestruction: {
        gone = true
        if (counted) Ui.shimmerUsers--
    }
    readonly property Connections beat: Connections {
        target: Ui
        enabled: own.on
        function onShimmerChanged() { own.time += Ui.shimmerClock.interval / 1000 }
    }
}
