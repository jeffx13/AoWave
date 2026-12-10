import QtQuick
import App

Skin {
    required property Item control
    tall: Ui.sp(17)
    Picture {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Ui.sp(6) }
        height: Ui.sp(7)
        source: "qrc:/App/resources/themes/wave/ripple.svg"
        sourceSize: Qt.size(Ui.sp(28), Ui.sp(7))
        fillMode: Image.TileHorizontally
        horizontalAlignment: Image.AlignLeft
    }
}
