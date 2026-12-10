import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real beside: cover.visible ? Ui.sp(62) : 0
    implicitWidth: beside + Math.max(strips.implicitWidth, line.visible ? line.width : 0) + Ui.sp(6)
    implicitHeight: Math.max(cover.visible ? Ui.sp(72) : 0, strips.implicitHeight + (line.visible ? line.height + Ui.sp(4) : 0) + Ui.sp(6))
    Rectangle {
        id: cover
        visible: look.control.cover !== ""
        x: Ui.sp(2)
        y: Ui.sp(2)
        width: Ui.sp(46) + 8
        height: Ui.sp(64) + 8
        rotation: -3
        antialiasing: true
        color: "#1b1718"
        Rectangle { anchors { fill: parent; margins: 2 } color: "#fffdf8"; antialiasing: true }
        CoverImage { anchors { fill: parent; margins: 4 } radius: 0; decodeWidth: 160; source: look.control.cover }
    }
    MangaWords { id: strips; x: look.beside; y: Ui.sp(6); text: look.control.title; size: 22; most: look.control.most - x }
    MangaLabel {
        id: line
        visible: text !== ""
        x: look.beside + Ui.sp(3)
        y: strips.y + strips.implicitHeight + Ui.sp(4)
        text: look.control.line
        format: Text.PlainText
        size: 15
        most: look.control.most - x
    }
}
