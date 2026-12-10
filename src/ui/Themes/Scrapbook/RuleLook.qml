import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool carded: {
        for (let at = control.parent; at; at = at.parent) if (at.settingsCard === true) return !at.plain || at.category === "trackers" || (control.parent.items?.length ?? 0) > 0
        return false
    }
    ScrapLine {
        visible: !look.carded
        width: Math.min(parent.width, Ui.sp(130))
        height: Ui.sp(9)
        anchors { verticalCenter: parent.verticalCenter; verticalCenterOffset: Ui.sp(2) }
        under: Qt.alpha(look.pal.text, 0.4)
        thin: Ui.sp(9)
    }
}
