import QtQuick
import App

Skin {
    id: look
    required property var control
    // ink's own shape by name, since a theme change asks the next theme's folder for it
    CutImage {
        anchors.fill: parent
        source: Picture { source: look.control.still; sourceSize.width: Math.ceil(look.control.width * 2); asynchronous: true }
        way: ({ shape: "../ink/cover", cut: 0.2, rim: 8, top: 0.5 })
        grey: look.control.seen ? 1 : 0
    }
    Tinted { visible: look.control.played > 0; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Ui.sp(5); source: "qrc:/App/resources/themes/ink/hair.webp"; ink: "#d9ffffff" }
    InkStroke {
        visible: look.control.played > 0
        anchors.bottom: parent.bottom
        width: Math.max(Ui.sp(14), parent.width * look.control.played)
        height: Ui.sp(6)
        name: "bar-1"
        rim: Ui.sp(6)
        tip: Ui.sp(24)
        ink: look.control.now ? "#ffffff" : "#d8432f"
    }
}
