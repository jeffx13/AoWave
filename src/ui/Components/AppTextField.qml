pragma ComponentBehavior: Bound
import QtQuick.Controls
import QtQuick

TextField {
    id: field

    property int fontSize: Theme.bodySize
    property bool showClearButton: false
    property bool secret: false
    property bool revealed: false
    property string trailingIcon: ""
    property string trailingTip: ""
    signal trailingClicked()
    // the clear button emptied it, not the keys
    signal cleared()
    readonly property bool overlay: Ui.inOverlay(field)
    property alias switches: switches.data

    font.family: Ui.fontFamily
    font.pixelSize: Ui.tp(fontSize)
    color: overlay ? Theme.onOverlay : Theme.textPrimary
    placeholderTextColor: overlay ? Theme.onOverlayDim : Theme.textMuted
    property string iconName: ""
    selectionColor: overlay ? Theme.overlaySelection : Theme.selection
    selectedTextColor: color
    hoverEnabled: true
    readonly property string spoken: Ui.labelOf(field) || placeholderText
    Accessible.name: spoken
    // Qt keeps a password field's name to itself
    Accessible.description: secret && !revealed ? spoken : ""
    echoMode: secret && !revealed ? TextInput.Password : TextInput.Normal
    leftPadding: Ui.sp(12) + (iconName !== "" ? Ui.sp(27) : 0)
    rightPadding: trailing.visible ? trailing.width + Ui.sp(12) : Ui.sp(12)
    implicitHeight: Ui.controlHeight
    implicitWidth: Math.max(160, placeholderMetrics.advanceWidth + leftPadding + rightPadding + 4)

    ContextMenu.menu: null
    ContextMenu.onRequested: (position) => { textMenu.active = true; (textMenu.item as TextMenu).popup(position) }
    Loader { id: textMenu; active: false; sourceComponent: TextMenu { target: field } }

    TextMetrics {
        id: placeholderMetrics
        font: field.font
        text: field.placeholderText
    }

    // the field ignores Enter after accepting, which would let the page under it act on Enter as well
    Keys.priority: Keys.AfterItem
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            event.accepted = true
            field.focus = false
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true
        }
    }
    property bool keepsFocus: false
    onAccepted: if (!keepsFocus) Qt.callLater(() => field.focus = false)
    onActiveFocusChanged: if (!activeFocus) field.unfocused()
    // filled-in text shows its start, unless the text menu, which holds focus, is pasting
    onTextChanged: if (!activeFocus && !(textMenu.item as TextMenu)?.visible) cursorPosition = 0
    signal unfocused()

    background: FieldBackground {
        focused: field.activeFocus
        hovered: field.hovered

        // a text field has no visualFocus of its own
        FocusRing {
            shown: field.activeFocus && [Qt.TabFocusReason, Qt.BacktabFocusReason, Qt.ShortcutFocusReason].includes(field.focusReason)
        }
    }

    AppIcon {
        visible: field.iconName !== ""
        anchors { left: parent.left; leftMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
        name: field.iconName
        size: Ui.sp(18)
        color: field.color
        opacity: 0.7
    }

    Row {
        id: trailing
        visible: field.secret || (field.showClearButton && field.text.length > 0) || field.trailingIcon !== ""
        spacing: Ui.sp(3)
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter

        Row { id: switches; anchors.verticalCenter: parent.verticalCenter; spacing: Ui.sp(3) }

        IconButton {
            size: "small"
            visible: field.secret
            variant: field.overlay ? "overlay" : ""
            iconName: field.revealed ? "eye-off" : "eye"
            tip: field.revealed ? qsTr("Hide") : qsTr("Show")
            onClicked: field.revealed = !field.revealed
        }

        IconButton {
            size: "small"
            visible: field.showClearButton && field.text.length > 0
            variant: field.overlay ? "overlay" : ""
            iconName: "x"
            destructive: true
            tip: qsTr("Clear")
            onClicked: {
                field.clear()
                field.cleared()
            }
        }

        IconButton {
            size: "small"
            visible: field.trailingIcon !== ""
            variant: field.overlay ? "overlay" : ""
            iconName: field.trailingIcon
            tip: field.trailingTip
            onClicked: field.trailingClicked()
        }
    }

    MouseArea {
        anchors.fill: parent
        anchors.rightMargin: trailing.visible ? trailing.width + 6 : 0
        cursorShape: Qt.IBeamCursor
        acceptedButtons: Qt.NoButton
    }
}
