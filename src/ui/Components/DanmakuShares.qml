pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    property var counts: []
    property int total: 0
    readonly property bool overlay: Ui.inOverlay(root)
    readonly property Shades pal: Ui.shadesOf(root)
    spacing: Ui.sp(9)

    Rectangle {
        width: parent.width
        height: Ui.sp(12)
        color: Qt.alpha(root.pal.text, 0.13)
        Row {
            height: parent.height
            Repeater {
                model: root.counts
                Rectangle {
                    required property var modelData
                    width: root.width * modelData.shown / Math.max(1, root.total)
                    height: parent?.height ?? 0
                    color: Ui.danmakuInk(modelData.site)
                    Behavior on width { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
                }
            }
        }
    }
    Flow {
        width: parent.width
        spacing: Ui.sp(20)
        Repeater {
            model: root.counts
            Row {
                id: part
                required property var modelData
                spacing: Ui.sp(8)
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Ui.sp(11); height: width; radius: width / 2; color: Ui.danmakuInk(part.modelData.site) }
                Text { text: part.modelData.site; color: root.pal.text; font.pixelSize: Ui.tp(Theme.metadataSize) }
                Text { text: "%L1 / %L2".arg(part.modelData.shown).arg(part.modelData.total); color: root.pal.sub; font.pixelSize: Ui.tp(Theme.metadataSize) }
            }
        }
        Text { visible: root.counts.length === 0; text: "–"; color: root.pal.sub; font.pixelSize: Ui.tp(Theme.metadataSize) }
    }
}
