pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property SkeletonCard control
    readonly property real held: control.held
    holds: true
    InkFall {
        id: fall
        width: parent.width
        height: look.control.framed
        place: look.control.across
        rimmed: Ui.sp(26)
        held: look.held
        ink: look.held < 0 ? look.pal.text : "#0e0f12"
    }
    Loader {
        readonly property var set: Scenes.stamped((look.held - 0.9) / 0.1)
        active: look.held > 0.9
        anchors.centerIn: fall
        scale: set[0]
        opacity: set[1]
        sourceComponent: Tinted { width: Ui.sp(36); height: Ui.sp(63); source: "qrc:/App/resources/themes/ink/collector.webp"; ink: "#d8432f" }
    }
}
