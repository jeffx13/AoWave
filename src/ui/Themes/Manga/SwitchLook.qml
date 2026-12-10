import QtQuick
import App

Skin {
    id: look
    required property AppSwitch control
    readonly property bool on: control.checked
    MangaBox { anchors.fill: parent; key: look.pal.key; snug: look.control.hovered && look.control.enabled; fill: look.on ? look.pal.chosen : look.pal.card }
    Rectangle {
        x: look.on ? parent.width - width - Ui.sp(4) : Ui.sp(4)
        y: (parent.height - height) / 2
        width: Ui.sp(18)
        height: width
        color: look.on ? "#1b1718" : look.pal.key
        Behavior on x { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
    }
    Text {
        visible: look.width >= Ui.sp(60)
        anchors { verticalCenter: parent.verticalCenter; horizontalCenter: parent.horizontalCenter; horizontalCenterOffset: (look.on ? -1 : 1) * Ui.sp(11) }
        text: look.on ? qsTr("ON") : qsTr("OFF")
        color: look.on ? "#1b1718" : look.pal.text
        font.pixelSize: Ui.tp(15)
    }
}
