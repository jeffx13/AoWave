pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property CoverImage control
    Loader {
        anchors.fill: parent
        active: look.control.loading
        sourceComponent: InkFall { place: Math.max(0, Math.round(look.mapToItem(null, 0, 0).x / Ui.sp(150))); rimmed: Math.min(Ui.sp(26), look.width / 3) }
    }
    Loader {
        anchors.fill: parent
        active: !look.control.loading
        sourceComponent: Item {
            Rectangle { anchors.fill: parent; color: look.pal.raised }
            InkStroke {
                anchors { fill: parent; margins: Ui.sp(5) }
                name: "frame-3"
                rim: Math.min(Ui.sp(20), look.width / 4)
                ink: look.pal.text
                opacity: 0.6
            }
        }
    }
}
