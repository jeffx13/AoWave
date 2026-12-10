pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    Rectangle {
        anchors.fill: parent
        color: Scenes.dark.print
        Picture {
            anchors { fill: parent; margins: Ui.sp(3) }
            source: look.control.still
            sourceSize.width: Math.ceil(look.control.width * 2)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(180) } }
        }
    }
    Loader {
        active: look.control.played > 0
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(2); rightMargin: Ui.sp(2); bottomMargin: -Ui.sp(2) }
        height: Ui.sp(8)
        sourceComponent: ProgressLine { onPicture: true; progress: look.control.played }
    }
}
