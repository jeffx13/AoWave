pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

AbstractButton {
    id: btn

    property string iconName: ""
    property string tip: ""
    // small in fields and dense rows, large beside controlHeight controls, overlay for Previous and Next
    // over video, play for the round Play over video, bar for the control bar (which sizes it)
    property string size: ""
    property int    iconSize: size === "small" ? Ui.sp(15) : size === "large" || size === "bar" ? Ui.sp(19) : size === "overlay" ? Ui.sp(18)
                            : size === "play" ? Ui.sp(24) : Ui.sp(17)
    property real   boxRadius: size === "small" ? 7 : size === "large" ? 10 : size === "play" ? implicitWidth / 2 : 9
    property string variant: ""
    property color  hoverColor: variant === "overlay" ? Theme.overlayFillHover
                              : variant === "accent" ? (hovered ? Theme.accent : Qt.alpha(Theme.accent, 0.85))
                              : Theme.hoverFill
    property color  iconColor: variant === "overlay" ? (size === "bar" ? Theme.onOverlayMuted : Theme.onOverlay)
                             : variant === "accent" ? Theme.accentInk : Theme.textSecondary
    property color  iconHoverColor: variant === "overlay" ? Theme.onOverlay
                                  : variant === "accent" ? Theme.accentInk : Theme.textPrimary
    property bool   active: variant === "accent"
    property bool   destructive: false
    property string accessibleName: ""

    implicitWidth: size === "small" ? Ui.sp(26) : size === "large" ? Ui.controlHeight : size === "play" ? Ui.sp(48)
                 : size === "bar" ? Ui.sp(38) : Ui.sp(32)
    implicitHeight: implicitWidth
    opacity: enabled ? 1 : 0.4
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: accessibleName || tip
    Accessible.description: accessibleName ? tip : ""
    Keys.onPressed: event => Ui.clickOnEnter(event, btn)

    background: Rectangle {
        radius: btn.boxRadius
        color: btn.destructive ? (btn.hovered ? Theme.dangerSoft : "transparent")
             : btn.active || btn.hovered ? btn.hoverColor : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
    }

    contentItem: Item {
        AppIcon {
            anchors.centerIn: parent
            name: btn.iconName
            size: btn.iconSize
            color: btn.destructive ? (btn.hovered ? Theme.danger : Theme.textMuted)
                 : btn.hovered ? btn.iconHoverColor : btn.iconColor
            Behavior on color { ColorAnimation { duration: Theme.dur(120) } }
        }
    }

    property bool tipDismissed: false
    onHoveredChanged: if (!hovered) tipDismissed = false
    onPressedChanged: if (pressed) tipDismissed = true
    Loader {
        active: btn.tip !== "" && (btn.hovered || btn.visualFocus) && !btn.tipDismissed
        sourceComponent: AppToolTip { parent: btn; text: btn.tip; visible: true }
    }
    HoverHandler { cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    FocusRing { shown: btn.visualFocus; radius: btn.boxRadius + 3 }
}
