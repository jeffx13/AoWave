import QtQuick
import QtQuick.Effects
import App

// a round picture of someone, their initial until it loads or when there is none
Item {
    id: avatar
    property url source
    property string name: ""
    implicitWidth: Ui.sp(36)
    implicitHeight: implicitWidth

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        // an accent tint reads on every surface, Paper's white cards included
        color: Qt.alpha(Theme.accent, 0.16)
        Text {
            anchors.centerIn: parent
            visible: picture.status !== Image.Ready
            text: avatar.name.length > 0 ? Array.from(avatar.name)[0].toUpperCase() : "?"
            color: Theme.textAccent
            font.pixelSize: Math.max(Ui.sp(Theme.captionSize), Math.round(avatar.height * 0.4))
            font.bold: true
        }
    }
    Image {
        id: picture
        anchors.fill: parent
        visible: false
        source: avatar.source
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(Math.ceil(avatar.width * 2), Math.ceil(avatar.height * 2))
    }
    // every avatar shares this one picture, where a layer each was an offscreen texture each
    Image {
        id: mask
        anchors.fill: parent
        visible: false
        source: "qrc:/App/resources/images/round-mask.svg"
        sourceSize: Qt.size(128, 128)
    }
    MultiEffect {
        anchors.fill: parent
        visible: picture.status === Image.Ready
        source: picture
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
