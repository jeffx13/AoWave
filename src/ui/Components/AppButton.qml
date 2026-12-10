pragma ComponentBehavior: Bound
import QtQuick.Controls
import QtQuick
import QtQuick.Layouts
import App

Button {
    id: btn

    property bool  secondary: false
    property bool  compact: false
    property bool  destructive: false
    property bool  on: false
    property string iconName: ""
    property string tip: ""
    property bool wordless: false
    readonly property bool worded: text !== "" && !wordless
    readonly property string said: !wordless ? tip : tip === "" ? text : text + " · " + tip
    readonly property bool overlay: Ui.inOverlay(btn)
    readonly property bool primary: !secondary && !flat && !destructive && !on
    property int   fontSize: compact ? Theme.captionSize : Theme.buttonSize
    property color inkColor: (background as Skinned)?.skin?.ink ?? Theme.textPrimary

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    // the style's window would draw its dotted box inside FocusRing
    property bool useSystemFocusVisuals: false
    Keys.onPressed: event => Ui.clickOnEnter(event, btn)
    leftPadding: Ui.sp(compact ? 10 : flat ? 9 : 15)
    rightPadding: leftPadding
    topPadding: 0
    bottomPadding: 0

    implicitWidth: Math.ceil((worded ? label.implicitWidth : 0) + (iconName !== "" ? mark.width + (worded ? words.spacing : 0) : 0)) + leftPadding + rightPadding
    implicitHeight: compact ? Ui.sp(30) : flat ? Ui.sp(34) : Ui.controlHeight
    Layout.minimumWidth: implicitWidth

    // scales only what is drawn, as a menu opened by the press is placed by the button itself
    property real pressScale: 1
    onDownChanged: Ui.press(btn, down)
    // one fade for the whole button, so a disabled label keeps its contrast with its fill
    opacity: enabled ? 1 : 0.5

    contentItem: Item {
        scale: btn.pressScale
        Row {
            id: words
            anchors.centerIn: parent
            spacing: Ui.sp(btn.compact ? 6 : 8)
            AppIcon {
                id: mark
                visible: btn.iconName !== ""
                anchors.verticalCenter: parent.verticalCenter
                name: btn.iconName
                size: Ui.sp(btn.compact ? 15 : 18)
                color: btn.inkColor
            }
            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                visible: btn.worded
                width: Math.min(implicitWidth, btn.availableWidth - (mark.visible ? mark.width + words.spacing : 0))
                text: btn.text
                color: btn.inkColor
                font { family: Ui.fontFamily; pixelSize: Ui.tp(btn.fontSize) }
                elide: Text.ElideRight
            }
        }
    }

    background: Skinned { part: "Button"; control: btn; scale: btn.pressScale }

    Place.pointer: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    property FocusRing ring: null
    onVisualFocusChanged: ring = Ui.lend(Ui.ring, btn, visualFocus, ring)
    readonly property bool tells: said !== "" && (hovered || visualFocus) && !down
    property AppToolTip shownTip: null
    onTellsChanged: shownTip = Ui.lend(Ui.tip, btn, tells, shownTip, { parent: btn })
}
