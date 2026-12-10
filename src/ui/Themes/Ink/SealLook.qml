import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property string kind: control.kind
    Tinted { anchors.fill: parent; rotation: -2; source: "qrc:/App/resources/themes/ink/square-1.webp"; ink: look.kind === "warning" ? "#111317" : look.pal.primary }
    Tinted { visible: look.kind === "done"; anchors.centerIn: parent; width: Math.round(parent.width * 0.62); height: width; source: "qrc:/App/resources/themes/ink/tick.svg"; ink: "#ffffff" }
    AppIcon { visible: look.kind === "warning"; anchors.centerIn: parent; name: "circle-alert"; size: Math.round(look.height * 0.56); color: "#f7f1e5" }
    Text {
        visible: look.kind !== "done" && look.kind !== "warning"
        anchors.centerIn: parent
        text: "墨"
        color: "#fbf3e4"
        font { family: "Yu Mincho"; bold: true; pixelSize: Math.round(look.height * 0.58) }
    }
}
