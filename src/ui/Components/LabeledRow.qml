pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: row

    property string iconName: ""
    property string label: ""
    property string sublabel: ""
    // shown while the pointer rests on the words
    property string more: ""
    property string reason: ""
    property string highlight: ""
    readonly property var flip: Ui.flipOf(children)

    Layout.fillWidth: true
    spacing: 8

    component Flip: OnWords {
        visible: row.flip !== null && row.enabled
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: row.flip.click() }
    }

    AppIcon {
        visible: row.iconName !== ""
        Layout.leftMargin: 4
        Layout.rightMargin: 6
        name: row.iconName
        size: Ui.sp(22)
        color: Theme.textAccent
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: Math.min(name.implicitWidth, row.width * 0.45)
        spacing: 0
        HoverHandler { id: wordsHover; enabled: row.more !== ""; margin: Ui.sp(8) }
        Tip { visible: wordsHover.hovered && row.more !== ""; text: row.more }

        Text {
            id: name
            text: row.highlight === "" ? row.label : Ui.marked(row.label, row.highlight)
            textFormat: row.highlight === "" ? Text.PlainText : Text.StyledText
            color: Theme.textPrimary
            opacity: row.enabled ? 1 : 0.42
            font.pixelSize: Ui.tp(Theme.bodySize)
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Flip {}
        }
        Text {
            text: row.highlight === "" ? row.sublabel : Ui.marked(row.sublabel, row.highlight)
            textFormat: row.highlight === "" ? Text.PlainText : Text.StyledText
            visible: row.sublabel !== ""
            color: Theme.textMuted
            opacity: row.enabled ? 1 : 0.42
            font.pixelSize: Ui.tp(Theme.captionSize)
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Flip {}
        }
        Text {
            text: row.reason
            visible: !row.enabled && row.reason !== ""
            color: Theme.textMuted
            font.pixelSize: Ui.tp(Theme.captionSize)
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}
