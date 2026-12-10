import QtQuick
import App

Item {
    id: size
    implicitWidth: Ui.sp(260)
    implicitHeight: Ui.controlHeight

    AppIcon {
        id: small
        anchors.verticalCenter: parent.verticalCenter
        name: "image"
        size: Ui.sp(15)
    }
    AppSlider {
        anchors { left: small.right; right: large.left; leftMargin: Ui.sp(10); rightMargin: Ui.sp(10); verticalCenter: parent.verticalCenter }
        from: 60
        to: 200
        stepSize: 5
        unitSuffix: "%"
        value: App.settings.cardSize
        onMoved: App.settings.cardSize = value
        Accessible.name: qsTr("Poster size")
    }
    AppIcon {
        id: large
        anchors { right: number.left; rightMargin: Ui.sp(8); verticalCenter: parent.verticalCenter }
        name: "image"
        size: Ui.sp(23)
    }
    Text {
        id: number
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        width: Ui.sp(48)
        horizontalAlignment: Text.AlignRight
        text: App.settings.cardSize + "%"
        color: Theme.textSecondary
        font.pixelSize: Ui.tp(Theme.metadataSize)
    }
}
