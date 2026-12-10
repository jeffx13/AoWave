pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

AbstractButton {
    id: btn

    property string iconName: ""
    property string tip: ""
    // size small (fields, rows), large (beside controls), top (title bar), bar or play (player)
    property string size: ""
    readonly property bool framed: size === "large"
    property int    iconSize: Ui.sp(size === "small" ? 14 : size === "bar" ? 20 : size === "play" ? 22 : 18)
    // on a surface over video that is not marked as one
    property string variant: ""
    Place.over: variant === "overlay"
    readonly property bool overlay: Ui.inOverlay(btn)
    property bool   active: variant === "accent"
    readonly property bool primary: variant === "accent"
    property bool   destructive: false
    property bool   filled: false
    property bool   onPicture: false
    // a press does nothing, though its tip still says why
    property bool   inert: false
    property bool   busy: false
    property string accessibleName: ""
    property color  tint: "transparent"
    readonly property color inkColor: tint.a > 0 ? tint : (background as Skinned)?.skin?.ink ?? Theme.textPrimary

    implicitWidth: size === "small" ? Ui.sp(26) : size === "large" ? Ui.controlHeight : size === "play" ? Ui.sp(48)
                 : size === "bar" ? Ui.sp(42) : size === "top" ? Ui.sp(32) : Ui.sp(34)
    implicitHeight: implicitWidth
    // on a painting the disc stays and only its sign fades
    opacity: enabled || size === "top" ? 1 : 0.4
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: accessibleName || tip
    Accessible.description: accessibleName ? tip : ""
    Keys.onPressed: event => Ui.clickOnEnter(event, btn)

    background: Skinned { part: "IconButton"; control: btn }

    contentItem: AppIcon {
        name: btn.iconName
        filled: btn.filled
        size: btn.iconSize
        color: btn.inkColor
        opacity: btn.enabled || btn.size !== "top" ? 1 : 0.35
    }
    readonly property bool turns: busy && visible && !Theme.reduceMotion
    property RotationAnimator turning: null
    onTurnsChanged: {
        turning?.stop()
        turning = Ui.lend(Ui.turning, btn, turns, turning, { target: contentItem })
        if (!turns) contentItem.rotation = 0
    }

    property bool tipDismissed: false
    onHoveredChanged: if (!hovered) tipDismissed = false
    onPressedChanged: if (pressed) tipDismissed = true
    readonly property bool tells: tip !== "" && (hovered || visualFocus) && !tipDismissed
    property AppToolTip shownTip: null
    onTellsChanged: shownTip = Ui.lend(Ui.tip, btn, tells, shownTip, { parent: btn })
    property FocusRing ring: null
    onVisualFocusChanged: ring = Ui.lend(Ui.ring, btn, visualFocus, ring)
    Place.pointer: enabled && !inert ? Qt.PointingHandCursor : Qt.ArrowCursor
}
