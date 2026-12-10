import QtQuick
import App

Item {
    id: logo
    // the provider's name
    property string site: ""
    readonly property url picture: App.providers.logo(site)
    implicitWidth: Ui.sp(24)
    implicitHeight: implicitWidth

    Picture {
        anchors.fill: parent
        source: logo.picture
        sourceSize: Qt.size(160, 160)
        mipmap: true
        asynchronous: false
    }
    Rectangle {
        anchors.fill: parent
        visible: logo.picture.toString() === "" && logo.site !== ""
        radius: width * 0.22
        color: Theme.accent
        Text {
            anchors.centerIn: parent
            text: logo.site.charAt(0).toUpperCase()
            color: Theme.inkOn(Theme.accent)
            font.pixelSize: Math.round(parent.height * 0.6)
        }
    }
}
