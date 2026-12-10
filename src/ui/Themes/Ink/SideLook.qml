import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property SideBar control
    readonly property color tone: Theme.night ? "#0a0a0b" : "#121419"
    // the torn edge keeps its width while the bar opens
    readonly property real rail: Math.min(control.width, control.rail)
    readonly property real opened: control.width - rail
    Connections {
        target: Ui
        function onPageChanged() { Scenes.open() }
    }
    Item {
        parent: look.control.parent
        visible: look.control.visible && Ui.page !== MainWindow.Player
        x: look.control.x
        y: look.control.y
        z: look.control.z - 0.2
        width: look.control.docked
        height: look.control.height
        clip: true
        Skinned { width: look.control.parent.width; height: parent.height; part: "Paper"; control: look.control }
    }
    Rectangle {
        parent: look.control.parent
        visible: look.control.visible && look.opened > 0
        x: look.control.x
        y: look.control.y
        z: look.control.z - 0.1
        width: look.opened + Ui.sp(20)
        height: look.control.height
        color: look.tone
    }
    Tinted {
        parent: look.control.parent
        visible: look.control.visible
        x: look.control.x + look.opened
        y: look.control.y - Ui.sp(4)
        z: look.control.z - 0.1
        // beside a video the torn edge stays within the bar, off the picture
        width: look.rail + (Ui.page === MainWindow.Player ? 0 : Ui.sp(36) * look.rail / look.control.rail)
        height: look.control.height + Ui.sp(8)
        source: "qrc:/App/resources/themes/ink/side.webp"
        ink: look.tone
    }
}
