import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool counts: true
    implicitHeight: label.implicitHeight
    Rectangle { anchors { fill: label; margins: -Ui.sp(3) } rotation: label.rotation; antialiasing: true; color: "#1b1718" }
    MangaLabel { id: label; x: -Ui.sp(31); y: -Ui.sp(34); text: look.control.text; size: 24; pad: 12; color: "#ffe200"; ink: "#1b1718"; rotation: 1.5 }
    MangaLabel { visible: text !== ""; x: label.x + label.width + Ui.sp(6); anchors.bottom: label.bottom; text: look.control.count; size: Theme.metadataSize; rotation: label.rotation }
}
