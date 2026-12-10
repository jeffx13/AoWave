pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property EpisodeTile control
    // the panel behind, whose lean the marks keep to
    readonly property var back: {
        for (const one of parent?.parent?.children ?? []) if (one.part === "ShotBack") return one.item
        return null
    }
    readonly property bool begun: control.progress >= 0
    scale: back?.scale ?? 1
    transform: Translate { x: look.back?.jolted ?? 0 }

    Rectangle {
        visible: look.begun
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 4; leftMargin: 4 + Math.max(0, -(look.back?.l ?? 0)); rightMargin: 4 + Math.max(0, look.back?.r ?? 0) }
        height: Ui.sp(7) + 2
        color: "#1b1718"
        Rectangle { y: 2; width: parent.width * Math.min(1, look.control.progress); height: parent.height - 2; color: "#00a0e9" }
    }
    Rectangle {
        x: Math.max(0, -(look.back?.l ?? 0)) + (look.control.now ? 3 : 0)
        anchors { bottom: parent.bottom; bottomMargin: look.begun ? Ui.sp(13) : 0 }
        width: Math.max(Ui.sp(32), words.implicitWidth + Ui.sp(18))
        height: Ui.sp(26)
        color: look.control.now ? "#e60012" : "#1b1718"
        Rectangle { visible: Theme.night && !look.control.now; anchors { fill: parent; margins: -2 } z: -1; color: "#f7f1e6" }
        Row {
            id: words
            anchors.centerIn: parent
            spacing: Ui.sp(6)
            Text { visible: text !== ""; anchors.verticalCenter: parent.verticalCenter; text: look.control.tag; color: "#ffffff"; font.pixelSize: Ui.tp(Theme.captionSize) }
            AppIcon { visible: look.control.tag === ""; anchors.verticalCenter: parent.verticalCenter; name: look.control.icon; size: Ui.sp(14); color: "#ffffff" }
            AppIcon {
                visible: look.control.onDisk > 0
                anchors.verticalCenter: parent.verticalCenter
                name: look.control.diskIcon
                size: Ui.sp(14)
                color: look.control.now ? "#ffffff" : "#5cc4f1"
            }
        }
    }
    Loader {
        active: look.control.seen
        readonly property real k: look.back?.inking ? Math.max(0, Math.min(1, (look.back.ms - 330) / 360)) : 1
        readonly property real fall: k < 0.62 ? 0 : Math.pow((k - 0.62) / 0.38, 2)
        x: parent.width - Math.max(0, look.back?.r ?? 0) - Ui.sp(7) - width - Ui.sp(104) * (1 - fall)
        y: Ui.sp(7) + Ui.sp(50) * (1 - fall)
        width: Ui.sp(38)
        height: width
        opacity: Math.min(1, k / 0.32)
        scale: k < 0.32 ? 6 - 3.2 * k / 0.32 : k < 0.62 ? 2.8 + (k - 0.32) / 3 : 2.9 - 1.9 * fall
        rotation: -30 * (1 - Math.min(1, k / 0.32))
        sourceComponent: Item {
            // on a disc of paper, or its bare parts would show the picture
            Rectangle { anchors { fill: parent; margins: -2 } radius: width / 2; color: "#fffdf8" }
            Picture { anchors.fill: parent; source: "qrc:/App/resources/themes/manga/zumi.webp"; mipmap: true }
        }
    }
}
