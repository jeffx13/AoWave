pragma ComponentBehavior: Bound
import QtQuick
import App

CoverFace {
    id: look
    required property ShowItem control
    readonly property bool counted: control.unseen > 0
    sign: marks.list
    nameInk: control.hovered && !control.selecting ? "#c4001a" : "#1b1718"
    noteInk: "#4c4543"

    Loader {
        id: poked
        active: false
        sourceComponent: MangaPoke {
            card: look.control
            sheet: look.parent.parent
            onDone: Qt.callLater(() => poked.active = false)
        }
    }
    Connections {
        target: look.control
        function onPoked(x, y) {
            if (!App.settings.visitors || Theme.reduceMotion) return
            poked.active = true
            const hit = poked.item as MangaPoke
            hit.at(x, y)
        }
    }

    Loader {
        anchors.centerIn: parent
        active: look.control.bare && !look.control.named
        sourceComponent: Rectangle {
            width: Math.min(look.width - Ui.sp(20), written.implicitWidth + Ui.sp(18) + 4)
            height: written.height + Ui.sp(12) + 4
            color: "#fffdf8"
            border { width: 2; color: "#1b1718" }
            Text {
                id: written
                anchors.centerIn: parent
                width: Math.min(implicitWidth, look.width - Ui.sp(42))
                text: look.control.showTitle
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                color: "#1b1718"
                font.pixelSize: Ui.tp(look.width < Ui.tp(150) ? 17 : 21)
                lineHeight: 0.95
            }
        }
    }

    // most covers bear no sign at all
    Loader {
        id: marks
        readonly property Item list: (item as CoverMarks)?.list ?? null
        anchors.fill: parent
        active: look.counted || look.control.libraryType >= 0 || look.control.done || look.control.fresh || look.control.selecting || look.control.selected
        sourceComponent: CoverMarks {
            list: kept
            Rectangle {
                id: kept
                visible: look.counted || look.control.libraryType >= 0 || look.control.done
                anchors { right: parent.right; top: parent.top; margins: Ui.sp(6) }
                width: Math.max(height, count.visible ? count.implicitWidth + Ui.sp(14) : 0)
                height: Ui.sp(27)
                color: "#1b1718"
                border { width: 2; color: "#fffdf8" }
                Text { id: count; visible: look.counted; anchors.centerIn: parent; text: look.control.unseen; color: "#ffffff"; font.pixelSize: Ui.tp(Theme.captionSize) }
                AppIcon { visible: !look.counted; anchors.centerIn: parent; name: look.control.done ? "check" : Ui.libraryTypeIcons[look.control.libraryType] ?? "library"; size: Ui.sp(14); color: "#ffffff" }
            }
            MangaBurst {
                visible: look.control.fresh && !look.control.selecting && !look.control.selected
                x: -Ui.sp(14)
                // below the count where a small poster has no room for both
                y: kept.visible && x + (width + wordWidth) / 2 > kept.x + Ui.sp(5) ? kept.y + kept.height - Ui.sp(8) : -Ui.sp(14)
                z: 3
                width: Math.max(Ui.sp(60), wordWidth + Ui.sp(24))
                height: Ui.sp(54)
                size: 16
                text: qsTr("New")
            }
            Rectangle {
                visible: look.control.selecting && !look.control.selected
                x: -Ui.sp(6)
                y: x
                width: Ui.sp(30)
                height: width
                color: "#fffdf8"
                border { width: 3; color: "#1b1718" }
            }

            Item {
                visible: look.control.selected
                z: 4
                anchors { fill: parent; margins: -Ui.sp(7) }
                Rectangle { visible: Theme.night; anchors { fill: parent; margins: -3 } color: "transparent"; border { width: 3; color: "#f7f1e6" } }
                Rectangle { anchors.fill: parent; color: "transparent"; border { width: Ui.sp(12); color: "#1b1718" } }
                Rectangle { anchors { fill: parent; margins: Ui.sp(5) } color: "transparent"; border { width: Ui.sp(5); color: "#ffe200" } }
                Rectangle {
                    x: Ui.sp(1)
                    y: Ui.sp(1)
                    width: Ui.sp(36)
                    height: width
                    color: "#1b1718"
                    Rectangle { anchors { fill: parent; margins: 3 } color: "#e60012" }
                    AppIcon { anchors.centerIn: parent; name: "check"; size: Ui.sp(22); color: "#ffffff" }
                }
            }
        }
    }
}
