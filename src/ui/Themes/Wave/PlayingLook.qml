import QtQuick
import App

Skin {
    id: look
    required property var control
    Rectangle {
        anchors.fill: parent
        color: look.pal.raised
        border { width: 1.5; color: look.pal.key }
        Item {
            x: 1.5
            y: parent.height - height - 1.5
            width: (parent.width - 3) * look.control.played
            height: Ui.sp(12)
            clip: true
            Swell {
                width: look.width
                height: parent.height
                kind: 6
                period: Ui.sp(46)
                water: Theme.night ? "#2c5f94" : "#1f4a78"
                foam: Theme.night ? "#d9cfb9" : "#fbf4e2"
            }
        }
    }
}
