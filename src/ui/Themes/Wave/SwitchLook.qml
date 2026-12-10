import QtQuick
import App

Skin {
    id: look
    required property AppSwitch control
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: look.control.checked ? look.pal.chosen : look.pal.card
        border { width: 1.5; color: look.pal.key }
        Behavior on color { ColorAnimation { duration: Theme.dur(200) } }
        Rectangle {
            width: parent.height - 7
            height: width
            radius: width / 2
            y: 3.5
            x: look.control.checked ? parent.width - width - 3.5 : 3.5
            color: look.control.checked ? "#fff4dc" : look.pal.card
            border { width: 1.5; color: look.pal.key }
            Behavior on x { NumberAnimation { duration: Theme.dur(220); easing.type: Easing.OutBack } }
        }
    }
}
