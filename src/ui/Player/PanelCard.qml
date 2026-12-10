pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id: card
    property string title: ""
    // title to use where the note would not fit beside the full one
    property string brief: ""
    property string icon: ""
    // shown beside the title; a shorter form for less room may follow a \u009C
    property string note: ""
    // 0 and 1 stand beside each other where there is room, 2 lies over both
    property int column: 0
    default property alias content: rows.data
    property alias tools: slot.data
    readonly property real pad: Ui.sp(12)
    // the widest choice beside its name; one nearly as wide takes its width, to begin at one line
    readonly property real even: Math.max(0, ...Array.from(rows.children, child => {
        const choice = (child as SettingRow)?.control as PanelChoice
        return choice && choice.natural <= choice.beside ? choice.natural : 0
    }))
    implicitHeight: rows.y + rows.implicitHeight + Ui.sp(10)

    Rectangle {
        anchors.fill: parent
        color: Theme.overlayFill
        border { width: 1; color: Qt.alpha(Theme.onOverlay, 0.17) }
        radius: Ui.sp(Theme.look.player.round)
    }
    RowLayout {
        id: head
        visible: card.title !== ""
        x: card.pad
        y: Ui.sp(9)
        width: card.width - 2 * card.pad
        height: Ui.sp(32)
        spacing: Ui.sp(9)
        AppIcon { visible: card.icon !== ""; name: card.icon; size: Ui.sp(19); color: Theme.onOverlayAccent }
        TextMetrics { id: whole; font: heading.font; text: card.title }
        TextMetrics { id: least; font: aside.font; text: card.note.split("\u009C").pop() }
        Text {
            id: heading
            readonly property real room: head.width - Ui.sp(19) - 3 * head.spacing - slot.implicitWidth
            text: card.brief !== "" && whole.advanceWidth + least.advanceWidth + 2 > room ? card.brief : card.title
            color: Theme.onOverlay
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
        Text {
            id: aside
            Layout.fillWidth: true
            text: card.note
            elide: Text.ElideRight
            color: Theme.onOverlayDim
            font.pixelSize: Ui.tp(Theme.captionSize)
            HoverHandler { id: asideHover }
            Loader {
                active: asideHover.hovered && aside.truncated
                sourceComponent: AppToolTip { parent: aside; text: card.note.split("\u009C")[0]; visible: true }
            }
        }
        Row { id: slot; spacing: Ui.sp(8) }
    }
    ColumnLayout {
        id: rows
        x: card.pad
        y: head.visible ? head.y + head.height + Ui.sp(3) : Ui.sp(10)
        width: card.width - 2 * card.pad
        spacing: Ui.sp(2)
    }
}
