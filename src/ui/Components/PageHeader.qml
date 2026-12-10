import QtQuick
import QtQuick.Layouts

// a page's title row: the title, controls that belong to it, a muted count, then the page's actions
RowLayout {
    id: header

    property string title: ""
    property string subtitle: ""
    property alias leading: leadingRow.data
    default property alias actions: actionRow.data

    Layout.fillWidth: true
    Layout.preferredHeight: Ui.controlHeight
    spacing: 8

    Text {
        text: header.title
        color: Theme.textPrimary
        font.pixelSize: Ui.sp(Theme.headingSize)
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Heading
        Layout.rightMargin: 4
    }
    RowLayout {
        id: leadingRow
        visible: children.length > 0
        spacing: 8
    }
    Text {
        text: header.subtitle
        color: Theme.textMuted
        font.pixelSize: Ui.sp(Theme.compactSize)
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.leftMargin: 4
    }
    RowLayout {
        id: actionRow
        spacing: 8
    }
}
