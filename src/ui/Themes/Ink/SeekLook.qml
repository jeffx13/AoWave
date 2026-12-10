import QtQuick
import App

Skin {
    id: look
    required property var control
    Tinted { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Ui.sp(6); source: "qrc:/App/resources/themes/ink/hair.webp"; ink: "#73ffffff" }
    Tinted { anchors.verticalCenter: parent.verticalCenter; width: parent.width * look.control.buffered; height: Ui.sp(7); source: "qrc:/App/resources/themes/ink/dry-4.webp"; ink: "#80ffffff" }
    InkStroke {
        visible: look.control.share > 0
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Ui.sp(8), parent.width * look.control.share)
        height: Ui.sp(7) + look.height
        name: "bar-1"
        rim: Ui.sp(8)
        tip: Ui.sp(42)
        ink: "#d8432f"
    }
}
