import QtQuick

Item {
    id: line
    property real progress: 0
    // watched, running, waiting, failed or done, for the lines of downloads
    property string stage: ""
    property bool onPicture: false
    property bool marked: false
    property int turn: -1
    readonly property bool overlay: Ui.inOverlay(line)
    readonly property real share: Math.max(0, Math.min(1, progress))
    implicitHeight: Ui.sp(onPicture ? 4 : 6)
    Skinned { anchors.fill: parent; part: "Bar"; control: line }
}
