import QtQuick
import App

Tinted {
    id: still
    property string name
    // 0 from the left, 1 from above, 2 from the right
    property int side: 0
    property int after: 0
    property real run: 1
    property real own: 0
    readonly property vector4d ends: side === 1 ? Qt.vector4d(0, 0, 1, run) : side === 2 ? Qt.vector4d(1 - run, 0, 1, 1) : Qt.vector4d(0, 0, run, 1)
    function come() { coming.restart() }
    source: "qrc:/App/resources/themes/ink/" + name + ".webp"
    fragmentShader: "qrc:/App/src/ui/shaders/ink_still.frag.qsb"
    SequentialAnimation {
        id: coming
        PropertyAction { target: still; property: "run"; value: 0 }
        PauseAnimation { duration: Theme.dur(still.after) }
        NumberAnimation { target: still; property: "run"; to: 1; duration: Theme.dur(420); easing.type: Easing.OutCubic }
    }
}
