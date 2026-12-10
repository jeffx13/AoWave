import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// a question with Cancel and one action; without an action, only something to read and Close
AppPopup {
    id: dialog

    property string title: ""
    property string text: ""
    property string action: ""
    property string actionIcon: ""
    // Enter lands on Cancel unless the action loses nothing
    property bool harmless: false
    signal confirmed()

    modal: true
    focus: true
    parent: Overlay.overlay
    anchors.centerIn: Overlay.overlay
    dialog: true
    kind: "ask"
    width: Math.min(Ui.sp(Theme.look.dialog.wide), parent ? parent.width - 60 : Ui.sp(Theme.look.dialog.wide))
    padding: Ui.sp(22)
    leftPadding: Ui.sp(Theme.look.dialog.side)
    onOpened: (harmless && action !== "" ? actionButton : cancelButton).forceActiveFocus(Qt.TabFocusReason)

    contentItem: ColumnLayout {
        spacing: Ui.sp(14)

        Text {
            visible: text !== ""
            Layout.fillWidth: true
            text: dialog.title
            color: Theme.textPrimary
            font.pixelSize: Ui.tp(Theme.look.dialog.title)
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: dialog.text
            color: Theme.textPrimary
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
        RowLayout {
            spacing: Ui.sp(Theme.look.dialog.gap)
            Item { Layout.fillWidth: true }
            AppButton {
                id: cancelButton
                secondary: true
                text: dialog.action !== "" ? qsTr("Cancel") : qsTr("Close")
                onClicked: dialog.close()
            }
            AppButton {
                id: actionButton
                visible: dialog.action !== ""
                Layout.rightMargin: Ui.sp(Theme.look.dialog.end)
                iconName: dialog.actionIcon
                text: dialog.action
                onClicked: {
                    dialog.close()
                    dialog.confirmed()
                }
            }
        }
    }
}
