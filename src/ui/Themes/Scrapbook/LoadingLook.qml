import QtQuick
import App

Skin {
    id: look
    required property Waiting control
    readonly property bool dark: control.film || Theme.night
    ScrapPencil {
        anchors.centerIn: parent
        width: height * 1.14
        height: parent.height
        running: look.control.visible && look.control.loading
        dark: look.dark
    }
}
