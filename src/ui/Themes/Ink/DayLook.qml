import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool first: control.first
    Tinted {
        x: Ui.sp(look.first ? -5 : -1)
        y: parent.height - Ui.sp(look.first ? 39 : 33)
        width: Ui.sp(look.first ? 35 : 25)
        height: width
        source: "qrc:/App/resources/themes/ink/" + ((look.first ? "blot-3" : ["dot-3", "blot-1", "dot-2", "blot-2"][Scenes.pick(look.control.section, 4)]) + ".webp")
        ink: look.first ? look.pal.primary : look.pal.text
    }
    Text {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Ui.sp(Theme.look.history.indent); bottomMargin: Ui.sp(6) }
        text: look.control.text
        color: look.pal.text
        font.pixelSize: Ui.tp(22)
        elide: Text.ElideRight
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }
}
