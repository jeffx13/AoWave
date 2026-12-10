pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property Segmented control
    readonly property bool dark: overlay || Theme.night
    readonly property int at: Math.max(0, control.at)
    inset: control.onPainting ? Ui.sp(4) : 0
    ink: Scenes.tabInk
    Loader {
        anchors.fill: parent
        active: look.control.onPainting
        sourceComponent: ScrapCut { rotation: 0.5; color: Scenes.inks(look.dark).slip; rest: [1, 2, 5, 10] }
    }
    Rectangle {
        visible: !look.control.onPainting
        y: parent.height - height + 1
        width: parent.width
        height: 2
        color: look.pal.line
    }
    Item {
        id: chosen
        visible: look.control.at >= 0
        x: look.inset + look.control.offset(look.at) + 1
        y: look.inset + Ui.sp(3)
        width: (look.control.widths[look.at] ?? 0) - 2
        height: parent.height - 2 * look.inset - Ui.sp(4)
        // over the video the paper is black, and a yellow slip shows better than a stroke
        ScrapCut { visible: look.overlay; anchors.fill: parent; cut: [0.01, 0.04, 0.99, 0, 1, 0.96, 0, 1]; color: "#ffd23d"; casts: false }
        ScrapStroke { visible: !look.overlay; anchors.fill: parent; shape: "mark"; ink: look.pal.chosen; pace: 200 }
    }
    onAtChanged: if (!Theme.reduceMotion) mark.restart()
    NumberAnimation { id: mark; target: chosen; property: "width"; from: 0; to: (look.control.widths[look.at] ?? 0) - 2; duration: Theme.dur(200); easing.type: Easing.OutCubic
                      onStopped: chosen.width = Qt.binding(() => (look.control.widths[look.at] ?? 0) - 2) }
}
