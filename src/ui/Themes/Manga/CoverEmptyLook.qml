import QtQuick
import App

Skin {
    id: look
    required property CoverImage control
    Rectangle { anchors.fill: parent; color: Theme.night ? "#ebe3d5" : "#fffdf8" }
    MangaDots { visible: !look.control.loading; anchors.fill: parent; opacity: 0.62; pitch: 4.2 }
    MangaSketch {
        visible: look.control.loading && look.width > Ui.sp(60)
        anchors { fill: parent; margins: Ui.sp(8); }
        kind: Math.abs(Math.round(look.mapToItem(null, 0, 0).x / Math.max(1, look.width)))
    }
}
