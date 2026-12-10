import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool cast: control["cast"] ?? false
    draws: cast
    room: inside
    Rectangle { visible: !look.cast; anchors { fill: parent; margins: look.width > Ui.sp(50) ? -3 : -2 } radius: width / 2; color: look.pal.key }
    Rectangle { visible: !look.cast; anchors.fill: parent; radius: width / 2; color: look.pal.tint }
    Item { id: inside; anchors.fill: parent }
    MangaPane {
        visible: look.cast
        anchors { fill: parent; rightMargin: -Ui.sp(8) }
        source: look.cast ? look.control["source"] : ""
        decodeWidth: Math.ceil(look.width * 1.5)
        crop: 0
        blank: gone
        rim: 3
        edge: "#1b1718"
        a: Qt.point(Ui.sp(14), 0)
        c: Qt.point(width - Ui.sp(14), height)
    }
}
