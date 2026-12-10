import QtQuick
import App
import "scenes.js" as Scenes

Skin {
    id: look
    required property AppSlider control
    readonly property bool dark: overlay || Theme.night
    readonly property string pattern: ["yellow", "pink", "mint", "blue"][Scenes.pick(control.Accessible.name + Math.round(control.to), 4)]
    readonly property bool plain: overlay && Ui.sideOf(control) === 1 && control.plain
    ScrapLine { visible: !look.plain; anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter } height: Ui.sp(8); under: Qt.alpha(look.pal.text, 0.28) }
    ScrapTape {
        visible: !look.plain && width > 2
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, look.control.visualPosition * (parent.width - Ui.sp(20)) + Ui.sp(10))
        height: Ui.sp(15)
        grain: Ui.sp(24)
        pattern: look.pattern
        dark: look.dark
        torn: false
        body: 1
    }
    Rectangle {
        visible: look.plain
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        height: Ui.sp(4)
        radius: height / 2
        color: "#66ffffff"
        Rectangle { width: look.control.visualPosition * parent.width; anchors.verticalCenter: parent.verticalCenter; height: Ui.sp(6); radius: height / 2; color: "#ffffff" }
    }
}
