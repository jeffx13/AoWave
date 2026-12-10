import QtQuick
import QtQuick.Controls
import App

Slider {
    id: slider

    property int   decimals: 0
    property string unitSuffix: ""
    // said at the end instead of the number
    property string endText: ""
    property bool plain: false
    // whether its value stands over the knob
    property bool told: pressed || visualFocus
    function textOf(v) {
        return endText !== "" && v >= to ? endText : (decimals > 0 ? Number(v).toFixed(decimals) : Math.round(v)) + unitSuffix
    }

    implicitHeight: Ui.sp(26)
    implicitWidth: Ui.sp(140)
    padding: 0
    hoverEnabled: true
    readonly property bool overlay: Ui.inOverlay(slider)
    readonly property bool active: hovered || pressed
    focusPolicy: Qt.TabFocus
    // the style's window would draw its dotted box inside FocusRing
    property bool useSystemFocusVisuals: false
    Accessible.name: Ui.labelOf(slider)
    live: true
    snapMode: Slider.SnapAlways

    Place.pointer: slider.pressed ? Qt.ClosedHandCursor : slider.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

    background: Skinned { part: "SliderTrack"; control: slider }

    handle: Skinned {
        part: "SliderKnob"
        control: slider
        x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
        y: slider.topPadding + (slider.availableHeight - height) / 2
        width: Ui.sp(20)
        height: width
        scale: slider.pressed ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: Theme.dur(110); easing.type: Easing.OutCubic } }
        FocusRing { shown: slider.visualFocus; radius: width / 2 }

        Rectangle {
            visible: slider.told
            z: 1
            anchors.horizontalCenter: parent.horizontalCenter
            y: -height - Ui.sp(5)
            width: value.implicitWidth + Ui.sp(14)
            height: Ui.sp(24)
            radius: 3
            color: Theme.pal.deep
            Text {
                id: value
                anchors.centerIn: parent
                text: slider.textOf(slider.value)
                color: Theme.pal.deepInk
                font.pixelSize: Ui.tp(Theme.metadataSize)
            }
        }
    }
}
