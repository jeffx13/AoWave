import QtQuick
import App

Skin {
    id: look
    required property Item control
    Tinted { anchors.verticalCenter: parent.verticalCenter; width: parent.width - Ui.sp(24); height: Ui.sp(6); source: "qrc:/App/resources/themes/ink/dry-4.webp"; ink: look.pal.text; opacity: 0.4 }
}
