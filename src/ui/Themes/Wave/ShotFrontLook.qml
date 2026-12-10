pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    Rectangle {
        visible: look.control.seen
        anchors { fill: parent; margins: 2 }
        color: look.pal.paper
        opacity: 0.52
    }
    Rectangle {
        anchors { left: parent.left; bottom: parent.bottom; margins: Ui.sp(8) }
        width: Math.max(Ui.sp(26), words.implicitWidth + Ui.sp(12))
        height: Ui.sp(25)
        color: "#fbf4e2"
        border { width: 1; color: "#14233b" }
        Row {
            id: words
            anchors.centerIn: parent
            spacing: Ui.sp(5)
            Text {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: look.control.tag
                color: "#14233b"
                font.pixelSize: Ui.tp(15)
            }
            AppIcon { visible: look.control.tag === ""; anchors.verticalCenter: parent.verticalCenter; name: look.control.icon; size: Ui.sp(14); color: "#14233b" }
            AppIcon {
                visible: look.control.onDisk > 0
                anchors.verticalCenter: parent.verticalCenter
                name: look.control.diskIcon
                size: Ui.sp(14)
                color: look.control.onDisk === 2 ? "#2f6b4c" : "#b0301b"
            }
        }
    }
    Loader {
        anchors { right: parent.right; top: parent.top; margins: Ui.sp(8) }
        width: Ui.sp(42)
        height: width
        active: look.control.seen
        sourceComponent: Skinned { part: "Seen"; control: look.control }
    }
    Loader {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1.5 }
        height: Ui.sp(7)
        active: look.control.progress >= 0
        sourceComponent: Rectangle {
            color: "#9e14233b"
            Rectangle { width: parent.width * look.control.progress; height: parent.height; color: "#ffcf6b" }
        }
    }
}
