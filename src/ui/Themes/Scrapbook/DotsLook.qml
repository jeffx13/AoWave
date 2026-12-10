pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property Item control
    readonly property bool dark: overlay || Theme.night
    opacity: overlay || Ui.scrolled > 6 ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
    Row {
        x: Ui.sp(5)
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: 3
            Item {
                width: Ui.sp(24)
                height: width
                Rectangle {
                    anchors.centerIn: parent
                    width: Ui.sp(19)
                    height: width
                    radius: width / 2
                    color: look.pal.card
                    ScrapShade { z: -1; anchors.fill: parent; radius: width / 2; dark: look.dark; fall: [1, 2, 1, 5] }
                }
            }
        }
    }
}
