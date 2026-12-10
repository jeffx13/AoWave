import QtQuick

Skin {
    id: look
    required property var control
    Rectangle {
        anchors.fill: parent
        color: ["#1f4a78", "#5f9cb8", "#b8321c", "#d3a23c", "#6d8f6a", "#a9a58e"][look.control.index % 6]
        border { width: 1; color: look.pal.key }
    }
}
