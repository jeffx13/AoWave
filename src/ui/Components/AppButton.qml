import QtQuick.Controls
import QtQuick
import QtQuick.Layouts

Button {
    id: btn

    property bool  secondary: false
    property bool  compact: false
    readonly property bool overlay: Ui.inOverlay(btn)
    property color backgroundDefaultColor: !secondary ? Theme.accent : overlay ? Theme.overlayFill : Theme.surfaceAlt
    property color contentItemTextColor: !secondary ? Theme.inkOn(backgroundDefaultColor)
                                       : overlay ? Theme.onOverlay : Theme.textPrimary
    property int   fontSize: compact ? Theme.compactSize : Theme.buttonSize
    property alias radius: bg.radius

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    // the style's window would draw its dotted box inside FocusRing
    property bool useSystemFocusVisuals: false
    Keys.onPressed: event => Ui.clickOnEnter(event, btn)
    leftPadding: compact ? 12 : 16
    rightPadding: compact ? 12 : 16
    topPadding: 0
    bottomPadding: 0

    implicitWidth: Math.ceil(label.implicitWidth) + leftPadding + rightPadding
    implicitHeight: compact ? Ui.sp(32) : Ui.controlHeight
    Layout.minimumWidth: implicitWidth

    scale: down ? 0.95 : 1.0
    // one fade for the whole button, so a disabled label keeps its contrast with its fill
    opacity: enabled ? 1 : 0.5
    Behavior on scale { NumberAnimation { duration: Theme.dur(110); easing.type: Easing.OutCubic } }

    contentItem: Text {
        id: label
        text: btn.text
        color: btn.contentItemTextColor
        font {
            family: Ui.fontFamily
            pixelSize: Ui.sp(btn.fontSize)
            weight: Font.DemiBold
            letterSpacing: 0.4
        }
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        opacity: btn.down ? 0.7 : 1.0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(100) } }
    }

    background: Rectangle {
        id: bg
        radius: btn.compact ? 8 : 10
        color: btn.down ? Qt.darker(btn.backgroundDefaultColor, 1.4)
                        : btn.backgroundDefaultColor
        Behavior on color { ColorAnimation { duration: Theme.dur(110) } }

        border.width: 1
        border.color: btn.down    ? "transparent"
                    : btn.hovered ? Theme.glossHi
                    : btn.secondary ? (btn.overlay ? Theme.overlayLine : Theme.border)
                    :               Qt.alpha(Theme.glossHi, 0.11)
        Behavior on border.color { ColorAnimation { duration: Theme.dur(200) } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            opacity: btn.hovered && !btn.down ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(150) } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.glossLo }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    HoverHandler { cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    FocusRing { shown: btn.visualFocus; radius: bg.radius + 3 }
}
