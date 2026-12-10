import QtQuick
import App

Row {
    id: picked
    required property PickTonight pick
    property color ink: Theme.pal.text
    property color soft: Theme.pal.soft
    readonly property var show: pick.chosen ?? ({ title: "", cover: "", planned: true, at: 0 })
    spacing: Ui.sp(20)

    CoverImage {
        width: Ui.sp(128)
        height: Math.round(width * Ui.coverAspect)
        radius: 0
        source: picked.show.cover
    }
    Column {
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(270)
        spacing: Ui.sp(8)
        Text {
            width: parent.width
            text: picked.show.title
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            color: picked.ink
            font.pixelSize: Ui.tp(24)
        }
        Text {
            width: parent.width
            text: picked.show.planned ? qsTr("Planned") : qsTr("Last watched %1").arg(Ui.ago(picked.show.at))
            wrapMode: Text.Wrap
            color: picked.soft
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
        Item { width: 1; height: Ui.sp(4) }
        Flow {
            width: parent.width
            spacing: Ui.sp(10)
            AppButton { text: qsTr("Open"); onClicked: picked.pick.take() }
            AppButton { text: qsTr("Another one"); secondary: true; onClicked: picked.pick.again() }
        }
    }
}
