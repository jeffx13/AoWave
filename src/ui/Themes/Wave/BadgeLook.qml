import QtQuick
import App

Skin {
    id: look
    required property CountBadge control
    busy: bubble.going
    NumberBubble {
        id: bubble
        anchors.centerIn: parent
        height: look.control.height + Ui.sp(5)
        width: Math.max(height, look.control.width + Ui.sp(3))
        count: look.control.count
        words: look.control.text
        key: look.control.key
    }
}
