import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property var control
    readonly property bool trouble: control.kind === "warning"
    ScrapPic { visible: !look.trouble; anchors { fill: parent; margins: -Ui.sp(2) } name: "stamp-paper"; dim: "box"; rotation: -6 }
    Tinted {
        anchors { fill: parent; margins: Ui.sp(look.trouble ? 2 : 6) }
        rotation: look.trouble ? 0 : -9
        source: "qrc:/App/resources/themes/scrapbook/" + (look.trouble ? "cross" : "seen") + ".webp"
        ink: look.trouble ? Scenes.inks(Theme.night).red : "#cf3a2b"
    }
}
