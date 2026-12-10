pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

SpinBox {
    id: spin

    implicitHeight: Ui.controlHeight
    implicitWidth: Ui.sp(110)
    hoverEnabled: true
    // without its frame until the pointer or the keys are on it
    property bool bare: false
    readonly property bool overlay: Ui.inOverlay(spin)
    editable: true
    Accessible.name: Ui.labelOf(spin)
    inputMethodHints: Qt.ImhDigitsOnly
    leftPadding: Ui.sp(26) + 4
    rightPadding: leftPadding
    // Universal pads the top 5 and the bottom 7, which lifts the number off centre
    topPadding: 0
    bottomPadding: 0
    textFromValue: (value, locale) => String(value)
    valueFromText: (text, locale) => parseInt(text, 10)

    contentItem: TextInput {
        id: spinInput
        // the keys rest here, not on the box that has the name
        Accessible.name: spin.Accessible.name
        ContextMenu.onRequested: (position) => { textMenu.active = true; (textMenu.item as TextMenu).popup(position) }
        Loader { id: textMenu; active: false; sourceComponent: TextMenu { target: spinInput } }
        text: spin.textFromValue(spin.value, spin.locale)
        readOnly: !spin.editable
        selectByMouse: true
        validator: spin.validator
        inputMethodHints: Qt.ImhDigitsOnly
        font.family: Ui.fontFamily
        font.pixelSize: Ui.tp(Theme.bodySize)
        color: spin.overlay ? Theme.onOverlay : Theme.textPrimary
        selectionColor: spin.overlay ? Theme.overlaySelection : Theme.selection
        selectedTextColor: color
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        // after the box takes Enter, Enter and Escape hand the keys back, as AppTextField does
        Keys.priority: Keys.AfterItem
        Keys.onPressed: (event) => {
            if (event.key !== Qt.Key_Escape && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return
            event.accepted = true
            Qt.callLater(() => spin.focus = false)
        }
    }
    onActiveFocusChanged: {
        if (activeFocus) return
        // a number past the range can leave the value as it was, and the text as typed
        spinInput.text = Qt.binding(() => spin.textFromValue(spin.value, spin.locale))
        spin.unfocused()
    }
    signal unfocused()

    component StepButton: Item {
        id: step
        property string iconName
        property bool pressed
        property bool hovered
        implicitWidth: Ui.sp(26)
        implicitHeight: parent.height
        Place.pointer: step.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        AppIcon {
            anchors.centerIn: parent
            name: step.iconName
            size: Ui.sp(14)
            scale: step.pressed ? 0.8 : 1
            color: step.hovered ? (spin.overlay ? Theme.over : Theme.pal).link : (spin.overlay ? Theme.over : Theme.pal).sub
        }
    }
    down.indicator: StepButton {
        anchors.left: parent.left
        iconName: "minus"
        pressed: spin.down.pressed
        hovered: spin.down.hovered
    }
    up.indicator: StepButton {
        anchors.right: parent.right
        iconName: "plus"
        pressed: spin.up.pressed
        hovered: spin.up.hovered
    }

    background: FieldBackground {
        opacity: spin.bare && !spin.hovered && !spin.activeFocus ? 0 : 1
        focused: spin.activeFocus
        hovered: spin.hovered
        FocusRing { shown: spin.visualFocus }
    }
}
