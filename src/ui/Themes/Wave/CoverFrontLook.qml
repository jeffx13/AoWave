pragma ComponentBehavior: Bound
import QtQuick
import App

CoverFace {
    id: look
    required property ShowItem control
    readonly property real edge: Ui.sp(4)
    sign: marks.list
    nameInk: control.hovered && !control.selecting ? Theme.textAccent : Theme.textPrimary

    Rectangle {
        visible: !look.control.bare
        x: look.edge - 0.5
        y: x
        width: parent.width - 2 * x
        height: look.control.framed - 2 * y
        color: "transparent"
        border { width: 1; color: "#8c14233b" }
    }

    Loader {
        anchors.fill: parent
        active: look.control.bare && !look.control.named
        sourceComponent: Item {
            Rectangle {
                id: slip
                readonly property bool small: look.width < Ui.sp(110)
                x: (parent.width - width) / 2
                y: (look.control.framed - height) / 2
                width: Math.min(parent.width - Ui.sp(small ? 10 : 28), written.width + Ui.sp(small ? 14 : 26))
                height: written.height + Ui.sp(small ? 14 : 24)
                color: "#fbf4e2"
                border { width: 1.5; color: "#14233b" }
                Rectangle { anchors { fill: parent; margins: Ui.sp(4) } color: "transparent"; border { width: 1; color: "#5914233b" } }
                Text {
                    id: written
                    anchors.centerIn: parent
                    width: Math.min(Math.ceil(natural.advanceWidth) + 2, look.width - Ui.sp(slip.small ? 24 : 54))
                    horizontalAlignment: Text.AlignHCenter
                    text: look.control.showTitle
                    wrapMode: Text.Wrap
                    maximumLineCount: Math.max(1, Math.min(6, Math.floor((look.control.framed - Ui.sp(slip.small ? 24 : 70)) / (font.pixelSize * 1.4))))
                    elide: Text.ElideRight
                    color: "#14233b"
                    font.pixelSize: Ui.tp(slip.small ? 15 : look.width < Ui.tp(150) ? 18 : 23)
                    lineHeight: 1.1
                }
                TextMetrics { id: natural; font: written.font; text: written.text }
            }
        }
    }

    // most covers bear no sign at all
    Loader {
        id: marks
        property bool bursting: false
        readonly property Item list: (item as CoverMarks)?.list ?? null
        anchors.fill: parent
        active: look.control.libraryType >= 0 || look.control.done || look.control.unseen > 0 || look.control.fresh || look.control.selecting || look.control.selected || bursting
        sourceComponent: CoverMarks {
            list: kept
            Rectangle {
                id: kept
                visible: (look.control.libraryType >= 0 || look.control.done) && look.control.unseen === 0
                anchors { right: parent.right; top: parent.top; margins: Ui.sp(8) }
                width: Ui.sp(26)
                height: width
                radius: width / 2
                color: "#1f4a78"
                border { width: 1.5; color: "#fbf4e2" }
                AppIcon { anchors.centerIn: parent; name: look.control.done ? "check" : Ui.libraryTypeIcons[look.control.libraryType] ?? "library"; size: Ui.sp(14); color: "#fff4dc" }
            }
            Loader {
                id: unseen
                anchors { right: parent.right; top: parent.top; margins: Ui.sp(6) }
                height: Ui.sp(34)
                active: look.control.unseen > 0 || marks.bursting
                sourceComponent: NumberBubble {
                    count: Math.max(0, look.control.unseen)
                    key: look.control.showTitle
                    onLastsChanged: marks.bursting = lasts
                    Component.onDestruction: marks.bursting = false
                }
            }

            Rectangle {
                readonly property bool picking: look.control.selecting || look.control.selected
                visible: look.control.fresh || picking
                x: -Ui.sp(picking ? 11 : 13)
                // below the count where a small poster has no room for both
                y: !picking && look.control.unseen > 0 && x + width > unseen.x + Ui.sp(5) ? unseen.y + unseen.height - Ui.sp(8) : x
                width: picking ? Ui.sp(32) : Math.max(Ui.sp(38), word.implicitWidth + Ui.sp(8))
                height: width
                radius: width / 2
                rotation: picking ? 0 : -8
                color: picking && !look.control.selected ? "#fbf4e2" : "#b8321c"
                border { width: picking ? 2 : 0; color: look.control.selected ? "#fbf4e2" : "#14233b" }
                Rectangle { visible: !parent.picking; anchors { fill: parent; margins: 2.5 } radius: width / 2; color: "transparent"; border { width: 1; color: "#fff4dc" } }
                AppIcon { visible: look.control.selected; anchors.centerIn: parent; name: "check"; size: Ui.sp(20); color: "#fff4dc" }
                Text { id: word; visible: !parent.picking; anchors.centerIn: parent; text: qsTr("New"); color: "#fff4dc"; font.pixelSize: Ui.tp(Theme.captionSize) }
            }
        }
    }
}
