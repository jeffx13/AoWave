pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: chip

    property alias label: chipLabel.text
    property string iconName: ""
    property color tint: "transparent"
    property bool filled: false
    property bool checked: false
    // the popup it opens is open
    property bool held: false
    // a chip that toggles, so a screen reader says whether it is on
    property bool checkable: false
    property bool interactive: false
    property bool compact: false
    // a key of the keyboard
    property alias cap: back.cap
    property alias filed: back.filed
    property alias use: back.use
    // words sit left and what trails them right when wider than the words
    property bool spread: false
    // made narrower than its words
    readonly property alias cut: chipLabel.truncated
    readonly property real glyph: Math.round(chipLabel.font.pixelSize * 0.95)
    // what it takes beside the words, then with the margins too
    readonly property real beside: back.lead + (iconName !== "" ? glyph + content.spacing : 0)
                                   + (trailing !== "" ? Ui.sp(15) + content.spacing : 0) + (removable ? glyph + content.spacing : 0)
    readonly property real around: beside + Ui.sp(badge ? 12 : compact ? 14 : cap ? 16 : 22)
    property string trailing: ""
    signal trailed()
    property bool removable: false
    readonly property bool overlay: Ui.inOverlay(chip)
    readonly property bool badge: overlay && !interactive
    readonly property bool hovered: hover.hovered
    readonly property color ink: back.ink
    signal clicked()
    signal removed()

    implicitHeight: Ui.sp(badge ? 20 : compact ? 24 : cap ? 28 : 30)
    implicitWidth: Math.max(chipLabel.implicitWidth + around, cap ? Ui.sp(30) : 0)

    ChipBack {
        id: back
        anchors.fill: parent
        hovered: chip.interactive && chip.hovered
        held: chip.held
        picked: chip.checked || chip.filled
        interactive: chip.interactive
        tint: chip.tint
    }

    activeFocusOnTab: interactive || removable
    Accessible.role: interactive || removable ? Accessible.Button : Accessible.StaticText
    Accessible.name: chipLabel.text
    Accessible.checkable: checkable
    Accessible.checked: checked
    Accessible.onPressAction: if (interactive) clicked(); else if (removable) removed()
    Keys.onPressed: event => {
        if (removable && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)) {
            event.accepted = true
            chip.removed()
            return
        }
        if (!interactive || event.isAutoRepeat) return
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            event.accepted = true
            chip.clicked()
        }
    }

    // one that only says something leaves the pointer to what it lies on
    HoverHandler { id: hover; cursorShape: chip.interactive ? Qt.PointingHandCursor : undefined }
    // a tap on the × reaches both handlers
    TapHandler { enabled: chip.interactive && !(tail.end?.pointed ?? false); onTapped: chip.clicked() }
    readonly property bool framed: (interactive || removable) && activeFocus
    property FocusRing ring: null
    onFramedChanged: ring = Ui.lend(Ui.ring, chip, framed, ring)

    Row {
        id: content
        anchors { centerIn: parent; horizontalCenterOffset: back.lead / 2 }
        spacing: Ui.sp(7)
        AppIcon {
            visible: chip.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: chip.iconName
            size: chip.glyph
            color: chip.ink
        }
        Text {
            id: chipLabel
            anchors.verticalCenter: parent.verticalCenter
            // a narrow chip gives up its margins before any of its words
            width: chip.spread ? Math.max(0, chip.width - chip.around) : Math.min(implicitWidth, Math.max(0, chip.width - chip.beside - Ui.sp(8)))
            elide: Text.ElideRight
            color: chip.ink
            font.pixelSize: Ui.tp(chip.badge || chip.compact ? Theme.captionSize : chip.height > Ui.tp(34) ? Theme.bodySize : Theme.captionSize)
        }
        Loader {
            id: tail
            readonly property var end: item
            active: chip.trailing !== "" || chip.removable
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Row {
                readonly property bool pointed: trailHover.hovered || removeHover.hovered
                spacing: content.spacing
                AppIcon {
                    visible: chip.trailing !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: chip.trailing
                    size: Ui.sp(15)
                    color: chip.ink
                    opacity: 0.7
                    Item {
                        anchors.centerIn: parent
                        width: Ui.sp(28)
                        height: chip.height
                        HoverHandler { id: trailHover; enabled: chip.trailing !== ""; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: chip.trailed() }
                    }
                }
                AppIcon {
                    visible: chip.removable
                    anchors.verticalCenter: parent.verticalCenter
                    name: "x"
                    size: chip.glyph
                    color: chip.ink
                    opacity: removeHover.hovered ? 1 : 0.7
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Remove")
                    Accessible.onPressAction: chip.removed()
                    Item {
                        id: removeTarget
                        readonly property string said: qsTr("Remove")
                        property AppToolTip shownTip: null
                        anchors.centerIn: parent
                        width: Ui.sp(24)
                        height: Ui.sp(24)
                        HoverHandler {
                            id: removeHover
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: removeTarget.shownTip = Ui.lend(Ui.tip, removeTarget, hovered, removeTarget.shownTip, { parent: removeTarget })
                        }
                        TapHandler { onTapped: chip.removed() }
                    }
                }
            }
        }
    }
}
