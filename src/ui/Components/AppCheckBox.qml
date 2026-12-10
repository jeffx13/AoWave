import QtQuick
import QtQuick.Controls
import App

CheckBox {
    id: box

    property int fontSize: Theme.bodySize
    readonly property int boxSize: Ui.sp(22)
    readonly property bool marked: checkState !== Qt.Unchecked
    readonly property bool hasText: text.length > 0
    readonly property bool overlay: Ui.inOverlay(box)

    // the label's own padding holds the box and the gap
    implicitWidth: (hasText ? Math.ceil(label.implicitWidth) : boxSize) + leftPadding + rightPadding
    implicitHeight: Math.max(boxSize, hasText ? label.implicitHeight : 0) + 8
    leftPadding: 0
    rightPadding: 0
    spacing: hasText ? 10 : 0
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    // the style's window would draw its dotted box inside FocusRing
    property bool useSystemFocusVisuals: false
    Accessible.name: text || Ui.labelOf(box)
    Keys.onPressed: event => Ui.clickOnEnter(event, box)

    indicator: Skinned {
        part: "Check"
        control: box
        width: box.boxSize
        height: box.boxSize
        x: box.hasText ? box.leftPadding : (box.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        opacity: box.enabled ? 1 : 0.5
        FocusRing { shown: box.visualFocus }
    }

    contentItem: Text {
        id: label
        visible: box.hasText
        leftPadding: box.hasText ? box.boxSize + box.spacing : 0
        text: box.text
        color: !box.enabled ? Theme.textDisabled
             : box.overlay ? (box.hovered ? Theme.onOverlay : Theme.onOverlayMuted)
             : box.hovered ? Theme.textPrimary : Theme.textSecondary
        font.family: Ui.fontFamily
        font.pixelSize: Ui.tp(box.fontSize)
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
    }

    Place.pointer: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
}
