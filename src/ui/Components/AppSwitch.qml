import QtQuick
import QtQuick.Controls
import App

Switch {
    id: sw

    implicitWidth: Ui.sp(Theme.look.switchWide)
    implicitHeight: Ui.sp(26)
    padding: 0
    hoverEnabled: true
    readonly property bool overlay: Ui.inOverlay(sw)
    focusPolicy: Qt.TabFocus
    // the style's window would draw its dotted box inside FocusRing
    property bool useSystemFocusVisuals: false
    opacity: enabled ? 1 : 0.5
    Accessible.name: sw.text || Ui.labelOf(sw)
    Keys.onPressed: event => Ui.clickOnEnter(event, sw)

    indicator: Skinned {
        part: "Switch"
        control: sw
        width: sw.implicitWidth
        height: sw.implicitHeight
        x: sw.leftPadding
        y: (sw.height - height) / 2
    }

    Place.pointer: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    property FocusRing ring: null
    onVisualFocusChanged: ring = Ui.lend(Ui.ring, sw, visualFocus, ring)
}
