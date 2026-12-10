pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: row

    property string label: ""
    property string sublabel: ""
    property string reason: ""
    // a search query to mark in the label and sublabel
    property string highlight: ""

    Layout.fillWidth: true
    spacing: 8

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0

        Text {
            text: row.highlight === "" ? row.label : Ui.marked(row.label, row.highlight)
            textFormat: row.highlight === "" ? Text.PlainText : Text.StyledText
            color: Theme.textSecondary
            font.pixelSize: Ui.sp(Theme.bodySize)
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
        Text {
            id: sublabelText
            text: row.highlight === "" ? row.sublabel : Ui.marked(row.sublabel, row.highlight)
            textFormat: row.highlight === "" ? Text.PlainText : Text.StyledText
            visible: row.sublabel !== ""
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.captionSize)
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            Layout.fillWidth: true

            HoverHandler { id: sublabelHover }
            Loader {
                active: sublabelHover.hovered && sublabelText.truncated
                sourceComponent: AppToolTip { parent: sublabelText; text: row.sublabel; visible: true }
            }
        }
        Text {
            text: row.reason
            visible: !row.enabled && row.reason !== ""
            color: Theme.textMuted
            font.pixelSize: Ui.sp(Theme.captionSize)
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
    }
}
