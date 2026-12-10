import QtQuick
import App

Skin {
    id: look
    required property var control
    Rectangle {
        anchors.fill: parent
        color: ["#00a0e9", "#ffe200", "#e5007f", "#1b1718", "#fffdf8", "#8c8284"][look.control["index"] % 6]
        border { width: 2; color: look.pal.key }
    }
}
