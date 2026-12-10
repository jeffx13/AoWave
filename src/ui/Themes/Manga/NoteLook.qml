pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property ShowNote control
    frame: SlipFrame { left: 22; right: 22; top: 31; bottom: 17 }
    property real crossTop: 0
    ink: "#1b1718"
    readonly property color blue: "#4aa7d6"

    Rectangle { x: Ui.sp(4); y: Ui.sp(5); width: parent.width; height: parent.height; color: Theme.night ? "#80000000" : "#331b1718" }
    Rectangle {
        anchors.fill: parent
        color: Theme.night ? "#ebe3d5" : "#fffdf8"
        border { width: 1; color: "#1b1718" }
    }
    Picture { anchors { fill: parent; margins: 1 } source: "qrc:/App/resources/themes/manga/paper.webp"; fillMode: Image.Tile; opacity: 0.45 }
    Rectangle { anchors { fill: parent; leftMargin: Ui.sp(10); rightMargin: Ui.sp(10); topMargin: Ui.sp(22); bottomMargin: Ui.sp(8) } color: "transparent"; border { width: 1; color: look.blue } }
    Repeater {
        model: 4
        Item {
            required property int index
            x: index % 2 ? look.width - Ui.sp(10) : Ui.sp(10)
            y: index < 2 ? Ui.sp(22) : look.height - Ui.sp(8)
            Rectangle { x: -Ui.sp(8); width: Ui.sp(16); height: 1; color: look.blue }
            Rectangle { y: -Ui.sp(6); width: 1; height: Ui.sp(12); color: look.blue }
        }
    }
    Text {
        x: Ui.sp(22)
        y: Ui.sp(3)
        text: qsTr("Editor's memo")
        color: "#1a6f9c"
        font.pixelSize: Ui.tp(15)
    }
    Rectangle {
        x: parent.width - width - Ui.sp(34)
        y: -Ui.sp(8)
        width: Ui.sp(58)
        height: Ui.sp(19)
        rotation: 3
        color: "#b3ffe200"
    }
}
