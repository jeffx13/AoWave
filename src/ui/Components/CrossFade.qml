pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: fade
    // whose content changes
    required property Item of
    property var waiting: null
    // the drawn part, on whole pixels with a margin for what stands out
    property rect part
    property size dots
    parent: of?.parent ?? null
    x: (of?.x ?? 0) + part.x
    y: (of?.y ?? 0) + part.y
    z: (of?.z ?? 0) + 1
    width: part.width
    height: part.height
    visible: waiting !== null || run.running

    function measure() {
        const ratio = Screen.devicePixelRatio, at = of.mapToItem(null, 0, 0), more = 16
        const left = Math.floor((at.x - more) * ratio), top = Math.floor((at.y - more) * ratio)
        const right = Math.ceil((at.x + of.width + more) * ratio), bottom = Math.ceil((at.y + of.height + more) * ratio)
        part = Qt.rect(left / ratio - at.x, top / ratio - at.y, (right - left) / ratio, (bottom - top) / ratio)
        dots = Qt.size(right - left, bottom - top)
    }
    // runs what changes it, a frame later, once the still is taken
    function turn(change) {
        if (waiting) settle()
        run.complete()
        if (Theme.reduceMotion || !of || !of.visible || of.width <= 0 || of.height <= 0) { change(); return }
        measure()
        waiting = change
        old.scheduleUpdate()
        late.restart()
    }
    function settle() {
        late.stop()
        const change = waiting
        waiting = null
        if (!change) return
        change()
        run.start()
    }

    component Still: ShaderEffectSource {
        sourceRect: fade.part
        textureSize: fade.dots
        smooth: false
    }
    // what is not drawn takes no still, so it is drawn too faint to see; at rest it holds no picture
    Still {
        id: old
        anchors.fill: parent
        opacity: fade.waiting ? 0.01 : 0
        live: !fade.visible
        sourceItem: fade.visible ? fade.of : null
        onScheduledUpdateCompleted: fade.settle()
    }
    Still {
        id: now
        visible: false
        sourceItem: run.running ? fade.of : null
        hideSource: run.running
    }
    ShaderEffect {
        id: both
        anchors.fill: parent
        visible: run.running
        property var before: old
        property var after: now
        property real share: 0
        fragmentShader: "qrc:/App/src/ui/shaders/dissolve.frag.qsb"
    }
    // for a window that draws nothing, and so takes no still
    Timer { id: late; interval: 60; onTriggered: fade.settle() }
    NumberAnimation { id: run; target: both; property: "share"; from: 0; to: 1; duration: Theme.dur(150) }
}
