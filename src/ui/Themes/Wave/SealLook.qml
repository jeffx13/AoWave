import QtQuick

Skin {
    id: look
    required property var control
    readonly property bool trouble: control.kind === "warning"
    Rectangle { anchors.fill: parent; radius: Ui.sp(5); color: look.trouble ? "#8a5a12" : "#b8321c" }
    Text {
        visible: !look.trouble
        anchors.centerIn: parent
        text: "波"
        color: "#fff4dc"
        font { family: "Yu Mincho"; bold: true; pixelSize: Math.round(look.height * 0.58) }
    }
    AppIcon { visible: look.trouble; anchors.centerIn: parent; name: "circle-alert"; size: Math.round(look.height * 0.56); color: "#fff4dc" }
}
