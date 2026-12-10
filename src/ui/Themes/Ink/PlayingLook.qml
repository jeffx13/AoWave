import QtQuick
import App

Skin {
    id: look
    required property var control
    InkStroke {
        anchors { fill: parent; leftMargin: -Ui.sp(8); rightMargin: -Ui.sp(8) }
        rim: Ui.sp(20)
        ink: look.pal.raised
    }
    InkStroke { anchors.fill: parent; name: "frame-3"; rim: Ui.sp(10); ink: look.pal.text; opacity: 0.72 }
    InkStroke {
        visible: look.control.played > 0
        x: Ui.sp(3)
        y: parent.height - Ui.sp(6)
        width: (parent.width - Ui.sp(6)) * look.control.played
        height: Ui.sp(6)
        name: "bar-1"
        rim: Ui.sp(5)
        tip: Ui.sp(24)
        ink: look.pal.primary
    }
}
