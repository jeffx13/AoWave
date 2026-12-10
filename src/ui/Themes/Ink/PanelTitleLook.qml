import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: title.implicitWidth
    implicitHeight: title.implicitHeight
    Tinted { x: -Ui.sp(6); y: title.height - Ui.sp(5); width: Math.max(Ui.sp(112), title.width + Ui.sp(18)); height: Ui.sp(8); source: "qrc:/App/resources/themes/ink/stroke-7.webp"; ink: look.pal.text }
    Text { id: title; text: look.control.text; color: look.pal.text; font.pixelSize: Ui.tp(Theme.headingSize) }
}
