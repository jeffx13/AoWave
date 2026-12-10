pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property bool head: control["head"]
    readonly property bool last: control["last"]
    readonly property string stage: head ? "" : control["stage"]
    readonly property string cover: control["cover"]
    readonly property bool failed: stage === "failed"

    Rectangle { anchors.fill: parent; color: look.pal.card }
    Rectangle { visible: look.failed; anchors.fill: parent; color: Qt.alpha(look.pal.primary, 0.16) }
    Rectangle { visible: !look.head && look.control["hovered"]; anchors.fill: parent; color: Qt.alpha(look.pal.chosen, 0.3) }

    Loader {
        active: look.head && look.cover !== ""
        x: 3
        y: 3
        width: Ui.sp(50)
        height: parent.height - 6
        sourceComponent: Item {
            MangaPoster { anchors.centerIn: parent; boxWide: parent.width - 6; boxHigh: parent.height - 6; source: look.cover; decode: 160 }
            Rectangle { x: parent.width; width: 3; height: parent.height; color: look.pal.key }
        }
    }

    Loader {
        active: !look.head
        x: Ui.sp(11)
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.sp(104)
        height: Ui.sp(59)
        sourceComponent: Item {
            MangaPoster {
                id: art
                x: width < parent.width - Ui.sp(36) ? Ui.sp(4) : Math.round((parent.width - width) / 2)
                anchors.verticalCenter: parent.verticalCenter
                boxWide: parent.width - 4
                boxHigh: parent.height - 4
                source: look.cover
                decode: 208
            }
            readonly property bool aside: art.width < width - Ui.sp(36)
            Rectangle {
                visible: look.stage === "waiting" || look.failed
                x: parent.aside ? art.x + art.width + Ui.sp(8) : Math.round((parent.width - width) / 2)
                anchors.verticalCenter: parent.verticalCenter
                width: Ui.sp(34)
                height: width
                radius: width / 2
                color: look.failed ? "#c4000f" : "#1b1718"
                AppIcon { anchors.centerIn: parent; name: look.failed ? "circle-alert" : "clock"; size: Ui.sp(22); color: "#ffffff" }
            }
        }
    }

    Rectangle { width: 3; height: parent.height; color: look.pal.key }
    Rectangle { x: parent.width - 3; width: 3; height: parent.height; color: look.pal.key }
    Rectangle { visible: look.head; width: parent.width; height: 3; color: look.pal.key }
    Rectangle { visible: look.head; y: parent.height - 3; width: parent.width; height: 3; color: look.pal.key }
    Rectangle { visible: !look.head && !look.last; x: 3; y: parent.height - 1.5; width: parent.width - 6; height: 1.5; color: look.pal.line }
    Rectangle {
        visible: !look.head && look.last
        y: parent.height
        width: parent.width
        height: Ui.sp(5) + 3
        color: look.pal.key
        Rectangle { x: 3; width: parent.width - 6; height: parent.height - 3; color: look.pal.card }
    }
}
