pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: row
    property alias label: rowLabel.text
    property alias sublabel: rowSub.text
    property color mark: "transparent"
    // one item, which this row places
    default property alias content: slot.data
    readonly property Item control: slot.children.length > 0 ? slot.children[0] as Item : null
    readonly property var flip: Ui.flipOf(slot.children)
    readonly property real gap: Ui.sp(14)
    // a ComboBox counts by its implicit width, as below the name it fills the row
    readonly property real taken: !control ? 0 : control instanceof ComboBox ? control.implicitWidth : control.width
    // set by a neighbouring row, so their controls begin in line
    property real nameRoom: 0
    readonly property real ownRoom: {
        void metrics.font
        return Math.ceil(metrics.advanceWidth(rowLabel.text))
    }
    // a long name or sublabel may wrap to two lines rather than push a small control below
    readonly property real named: Math.max(Math.min(Math.max(nameRoom, ownRoom), Math.max(Ui.sp(116), width * 0.44)), Math.min(subRoom / 2, width * 0.5))
    readonly property real subRoom: {
        void subMetrics.font
        return rowSub.text === "" ? 0 : Math.ceil(subMetrics.advanceWidth(rowSub.text)) + rowSub.leftPadding
    }
    // always under it, for one whose size changes with what it holds
    property bool below: false
    readonly property bool under: below || named + gap + taken > width + 0.5

    Layout.fillWidth: true
    implicitHeight: under ? words.implicitHeight + (control ? control.height : 0) + Ui.sp(14)
                          : Math.max(Ui.sp(Theme.look.player.row), words.implicitHeight + Ui.sp(10), (control ? control.height : 0) + Ui.sp(8))
    opacity: enabled ? 1 : 0.45

    component Flip: OnWords {
        visible: row.flip !== null && row.enabled
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: row.flip.click() }
    }

    FontMetrics { id: metrics; font: rowLabel.font }
    Binding { target: row.control; when: row.under && row.control instanceof ComboBox; property: "width"; value: row.width }
    ColumnLayout {
        id: words
        width: row.under ? row.width : row.width - row.taken - row.gap
        y: row.under ? Ui.sp(4) : (row.height - height) / 2
        spacing: 0
        Text {
            id: rowLabel
            Layout.fillWidth: true
            color: Theme.onOverlay
            font { family: Ui.fontFamily; pixelSize: Ui.tp(Theme.bodySize) }
            wrapMode: Text.Wrap
            Flip {}
        }
        Text {
            id: rowSub
            Layout.fillWidth: true
            visible: text !== ""
            leftPadding: dot.visible ? dot.width + Ui.sp(6) : 0
            color: Theme.onOverlayDim
            font.pixelSize: Ui.tp(Theme.captionSize)
            wrapMode: Text.Wrap
            Flip {}
            Rectangle {
                id: dot
                visible: row.mark.a > 0
                y: (subMetrics.height - height) / 2
                width: Ui.sp(8)
                height: width
                radius: width / 2
                color: row.mark
                FontMetrics { id: subMetrics; font: rowSub.font }
            }
        }
    }
    Item {
        id: slot
        x: row.under ? 0 : row.width - row.taken
        y: row.under ? words.y + words.implicitHeight + Ui.sp(5) : (row.height - height) / 2
        width: row.taken
        height: row.control ? row.control.height : 0
    }
}
