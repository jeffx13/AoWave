import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool trouble: control.kind === "warning"
    Rectangle { anchors.fill: parent; color: look.trouble ? "#ffe200" : "#1b1718"; rotation: -4; antialiasing: true; border { width: 2; color: "#1b1718" } }
    AppIcon { visible: look.trouble; anchors.centerIn: parent; name: "circle-alert"; size: Math.round(look.height * 0.6); color: "#1b1718" }
    Text { visible: !look.trouble; anchors.centerIn: parent; text: "!"; color: "#ffe200"; rotation: 8; font.pixelSize: Math.round(look.height * 0.8) }
}
