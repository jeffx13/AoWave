import QtQuick

Item {
    id: line
    property real progress: 0
    // watched, running, waiting, failed or done, for the lines of downloads
    property string stage: ""
    property bool onPicture: false
    // one that says where the show is, which a theme may mark
    property bool marked: false
    // which of several under each other, where they are told apart by it
    property int turn: -1
    readonly property bool overlay: Ui.inOverlay(line)
    readonly property real share: Math.max(0, Math.min(1, progress))
    implicitHeight: Ui.sp(onPicture ? 4 : 6)
    Skinned { anchors.fill: parent; part: "Bar"; control: line }
}
