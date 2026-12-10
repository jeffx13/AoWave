import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool news: control.kind !== "done"
    Item {
        anchors { fill: parent; leftMargin: look.news ? -Ui.sp(38) : 0 }
        Rectangle { x: Ui.sp(8) - 3; y: Ui.sp(9) - 3; width: parent.width + 6; height: parent.height + 6; antialiasing: look.news; color: Theme.night ? "#99000000" : "#731b1718" }
        Rectangle { anchors { fill: parent; margins: -3 } antialiasing: look.news; color: "#1b1718" }
        Rectangle {
            anchors { fill: parent; leftMargin: look.news ? Ui.sp(38) : 0 }
            antialiasing: look.news
            color: "#fffdf8"
            Rectangle { anchors.bottom: parent.bottom; width: parent.width * look.control.life; height: Ui.sp(5); antialiasing: look.news; color: "#00a0e9" }
        }
        Text {
            visible: look.news
            width: Ui.sp(38)
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            text: "号\n外"
            color: "#ffffff"
            font.pixelSize: Ui.tp(24)
            lineHeight: 1.05
        }
        MangaBurst {
            visible: look.control.kind === "info" && look.control.cover !== ""
            anchors { right: parent.right; rightMargin: -Ui.sp(14) }
            y: -Ui.sp(24)
            text: qsTr("New")
        }
    }
}
