import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool chosen: control.chosen
    Rectangle { anchors.fill: parent; color: look.pal.card; border { width: 1.5; color: look.pal.key } }
    Item {
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1.5 }
        height: look.control.tall
        clip: true
        Picture {
            anchors.fill: parent
            source: look.control.picture
            fillMode: Image.PreserveAspectCrop
            mipmap: true
            scale: look.control.hovered ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: Theme.dur(260); easing.type: Easing.OutCubic } }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1.5; color: look.pal.key }
    }
    Rectangle {
        visible: look.chosen
        anchors { fill: parent; margins: -Ui.sp(4) }
        color: "transparent"
        border { width: Ui.sp(3); color: look.pal.primary }
    }
}
