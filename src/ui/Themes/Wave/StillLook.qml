import QtQuick
import App

Skin {
    id: look
    required property var control
    Picture {
        anchors.fill: parent
        source: look.control.still
        sourceSize.width: Math.ceil(look.control.width * 2)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
    }
    Rectangle {
        visible: look.control.played > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Ui.sp(4)
        color: "#9e14233b"
        Rectangle { width: parent.width * look.control.played; height: parent.height; color: "#ffcf6b" }
    }
}
