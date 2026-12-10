pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

ScrollBar {
    id: bar

    readonly property bool overlay: Ui.inOverlay(bar)

    policy: ScrollBar.AsNeeded
    minimumSize: 0.06
    // implicit, so a new text size moves it back to the edge; twice its drawn width, to be hit
    implicitWidth: Ui.sp(14)
    padding: 0
    readonly property real drawn: Ui.sp(hovered || pressed ? 10 : 7)

    component Line: Rectangle {
        visible: bar.size < 1.0
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: bar.drawn
        radius: width / 2
        Behavior on width { NumberAnimation { duration: Theme.dur(120) } }
    }
    contentItem: Item {
        Line {
            color: Ui.shadesOf(bar).accent
            opacity: bar.pressed ? 1.0 : bar.hovered ? 0.7 : 0.45
            Behavior on opacity { NumberAnimation { duration: Theme.dur(120) } }
        }
    }
    background: Item { Line { color: bar.overlay ? Theme.overlayFill : Theme.surfaceAlt } }
}
