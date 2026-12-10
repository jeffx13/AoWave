import QtQuick
import App

Skin {
    id: look
    required property var control
    implicitWidth: words.implicitWidth
    implicitHeight: words.implicitHeight
    Text { id: words; text: look.control.text; color: look.pal.text; font.pixelSize: Ui.tp(Theme.headingSize) }
}
