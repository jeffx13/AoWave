pragma ComponentBehavior: Bound
import QtQuick
import App

// the water at a button's foot, there only while it stands
Loader {
    id: foot
    property bool wet: false
    property bool ebbing: false
    property color water: "#3f7fb5"
    property color foam: "#fffaf0"
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1.5 }
    height: Ui.sp(8)
    active: wet || ebbing
    sourceComponent: Swell {
        id: swell
        property real level: 0
        lap: 1.1
        period: Ui.sp(24)
        water: foot.water
        foam: foot.foam
        crest: height * (1.1 - 0.9 * level)
        Behavior on level { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutCubic } }
        Component.onCompleted: level = Qt.binding(() => foot.wet ? 1 : 0)
        onLevelChanged: foot.ebbing = level > 0
    }
}
