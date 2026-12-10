pragma ComponentBehavior: Bound
import QtQuick.Controls
import QtQuick

TextField {
    id: field

    property int fontSize: Theme.bodySize
    property bool showClearButton: false
    property bool secret: false
    property bool revealed: false
    // a button at the field's end, as a date field's calendar
    property string trailingIcon: ""
    property string trailingTip: ""
    signal trailingClicked()
    readonly property bool overlay: Ui.inOverlay(field)

    font.family: Ui.fontFamily
    font.pixelSize: Ui.sp(fontSize)
    color: overlay ? Theme.onOverlay : Theme.textPrimary
    placeholderTextColor: overlay ? Theme.onOverlayDim : Theme.textMuted
    selectionColor: overlay ? Theme.overlaySelection : Theme.selection
    selectedTextColor: color
    hoverEnabled: true
    Accessible.name: Ui.labelOf(field) || placeholderText
    echoMode: secret && !revealed ? TextInput.Password : TextInput.Normal
    leftPadding: 14
    rightPadding: trailing.visible ? trailing.width + 8 : 14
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
    // a field that takes one entry after another keeps the keys after Enter
    property bool keepsFocus: false
    onAccepted: if (!keepsFocus) Qt.callLater(() => field.focus = false)
    onActiveFocusChanged: if (!activeFocus) field.unfocused()
    signal unfocused()

    background: FieldBackground {
        focused: field.activeFocus
        hovered: field.hovered
        restingBorder: Theme.border

        Rectangle {
            visible: field.activeFocus
            anchors {
                fill: parent
                margins: -3
            }
            radius: parent.radius + 3
            color: "transparent"
            border.color: Theme.focusRing
            border.width: 2
            opacity: field.activeFocus ? 1.0 : 0.0
            Behavior on opacity {
                NumberAnimation { duration: Theme.dur(200) }
            }
        }
    }

    Row {
        id: trailing
        visible: field.secret || (field.showClearButton && field.text.length > 0) || field.trailingIcon !== ""
        spacing: 2
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter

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
            iconName: "x"
            destructive: true
            tip: qsTr("Clear")
            onClicked: field.clear()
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
