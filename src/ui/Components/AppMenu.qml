pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import App

Menu {
    id: appMenu
    modal: false
    // a press on the button that opened it is left to the button, so a second click closes it
    closePolicy: toggledBy ? Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                           : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    padding: Ui.sp(7)
    margins: Ui.sp(12)
    transformOrigin: Item.TopLeft
    // modal only to keep the press that closes it from the page, which the style would darken
    Overlay.modal: Item {}

    property int minWidth: Ui.sp(160)
    property string iconName: ""
    property bool shown: true
    property Item toggledBy: null
    readonly property bool overlay: Ui.film
    function toggleFrom(button, x, y) {
        if (visible) {
            close()
            return
        }
        toggledBy = button
        parent = button
        const under = y > 0 ? y + Ui.hang : y
        const over = button.height - under - implicitHeight
        const place = button.mapToItem(null, 0, 0).y
        // above the button where the window ends too soon below it
        popup(x, y > 0 && place + under + implicitHeight + margins > button.Window.height && place + over >= margins ? over : under)
    }
    // the app may leave the page by itself, for a video opened from outside
    Connections {
        target: appMenu.visible ? appMenu.parent : null
        function onVisibleChanged() { if (!appMenu.parent.visible) appMenu.close() }
    }
    // a modal menu swallows the right click that closes it, so it is handed on
    property real openedAt: 0
    onAboutToShow: {
        ++Ui.popups
        openedAt = Date.now()
        let widest = 0
        for (let i = 0; i < count; ++i) {
            const item = itemAt(i)
            if (item && item.implicitHeight > 0) widest = Math.max(widest, item.implicitWidth)
        }
        widestItem = widest
    }
    onClosed: {
        toggledBy = null
        if (modal) MainWindow.replayRightClick(openedAt)
    }
    property real widestItem: 0
    property bool hasIcons: false
    readonly property int maxHeight: Math.round((Ui.root && Ui.root.screen ? App.availableRect(Ui.root).height : Screen.height) * 0.6)
    readonly property int rowHeight: Ui.sp(35)
    readonly property int glyphSize: Ui.sp(16)
    readonly property int lead: Ui.sp(12) + (hasIcons ? glyphSize + Ui.sp(11) : 0)

    enter: Transition {
        NumberAnimation { property: "opacity"; from: Theme.look.menu.unrolls ? 1 : 0; to: 1; duration: Theme.dur(110); easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: Theme.look.menu.unrolls ? 1 : Theme.look.menu.pops || 0.98; to: 1; duration: Theme.dur(110); easing.type: Theme.look.menu.pops > 0 ? Easing.OutBack : Easing.OutCubic } // uilint: ok only where a theme lets it pop
        NumberAnimation { target: back; property: "unrolled"; from: Theme.look.menu.unrolls ? 0 : 1; to: 1; duration: Theme.dur(150); easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.dur(80); easing.type: Easing.InCubic }
    }

    font.family: Ui.fontFamily
    font.pixelSize: Ui.tp(Theme.bodySize)

    background: PopupBack {
        id: back
        Place.over: appMenu.overlay
        hook: appMenu.toggledBy ? appMenu.toggledBy.width / 2 - appMenu.x : -1
        rise: appMenu.toggledBy ? appMenu.y - appMenu.toggledBy.height : 0
        implicitWidth: Math.max(Math.max(appMenu.contentItem.implicitWidth, appMenu.widestItem) + appMenu.padding * 2,
                                appMenu.minWidth)
        implicitHeight: Math.min(appMenu.contentItem.implicitHeight + appMenu.padding * 2, appMenu.maxHeight)
    }

    delegate: MenuItem {
        id: menuItem
        Place.over: appMenu.overlay
        readonly property var extras: menuItem.action
        readonly property var sub: menuItem.subMenu
        readonly property bool shown: sub ? sub.shown !== false : !extras || extras.shown !== false
        readonly property bool destructive: !!extras && extras.destructive === true
        readonly property string hint: extras && extras.hint ? extras.hint : ""
        readonly property url picture: extras?.picture ?? ""
        readonly property bool pictured: picture.toString() !== ""
        readonly property string glyph: sub ? String(sub.iconName ?? "")
                                       : menuItem.checkable ? (menuItem.checked ? "check" : "")
                                       : menuItem.icon.name
        readonly property color ink: ground.ink
        visible: shown
        activeFocusOnTab: shown && enabled
        opacity: back.unrolled >= 1 || y + height * 0.7 < back.unrolled * back.height ? 1 : 0
        padding: 0
        spacing: 0
        implicitWidth: Math.max(appMenu.minWidth, appMenu.lead + menuMetrics.advanceWidth + (menuItem.subMenu ? 30 : 12)
                                                  + (hint ? hintMetrics.advanceWidth + Ui.sp(36) : 0))
        implicitHeight: shown ? appMenu.rowHeight : 0
        onImplicitWidthChanged: if (implicitWidth > appMenu.widestItem) appMenu.widestItem = implicitWidth
        onGlyphChanged: if (glyph !== "") appMenu.hasIcons = true
        Component.onCompleted: {
            if (glyph !== "" || pictured || checkable) appMenu.hasIcons = true
            if (implicitWidth > appMenu.widestItem) appMenu.widestItem = implicitWidth
        }

        TextMetrics {
            id: menuMetrics
            font: menuItem.font
            text: menuItem.text
        }
        TextMetrics {
            id: hintMetrics
            font: hintLabel.font
            text: menuItem.hint
        }

        HoverHandler {
            cursorShape: menuItem.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        }

        indicator: Item {
            implicitWidth: appMenu.lead
            implicitHeight: appMenu.rowHeight
            AppIcon {
                anchors { left: parent.left; leftMargin: Ui.sp(12); verticalCenter: parent.verticalCenter }
                visible: menuItem.glyph !== "" && !menuItem.pictured
                name: menuItem.glyph
                size: appMenu.glyphSize
                color: menuItem.ink
                opacity: menuItem.enabled ? 1.0 : 0.4
            }
            Picture {
                anchors { left: parent.left; leftMargin: Ui.sp(10); verticalCenter: parent.verticalCenter }
                visible: menuItem.pictured
                width: Ui.sp(21)
                height: width
                source: menuItem.picture
                sourceSize: Qt.size(64, 64)
                mipmap: true
                opacity: menuItem.enabled ? 1.0 : 0.4
            }
        }

        arrow: Item {
            x: parent.width - width
            implicitWidth: 30
            implicitHeight: appMenu.rowHeight
            visible: !!menuItem.subMenu
            AppIcon {
                anchors.centerIn: parent
                name: "chevron-right"
                size: Ui.sp(14)
                color: menuItem.ink
            }
        }

        contentItem: Text {
            id: menuLabel
            leftPadding: appMenu.lead
            rightPadding: menuItem.subMenu ? 30 : 12
            text: menuItem.text
            font: menuItem.font
            opacity: menuItem.enabled ? 1.0 : 0.4
            color: menuItem.ink
            horizontalAlignment: Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideNone

            Text {
                id: hintLabel
                visible: menuItem.hint !== ""
                anchors { right: parent.right; rightMargin: menuLabel.rightPadding + Ui.sp(6); verticalCenter: parent.verticalCenter }
                text: menuItem.hint
                font.family: Ui.fontFamily
                font.pixelSize: Ui.tp(Theme.captionSize)
                color: menuItem.ink
                opacity: menuItem.enabled ? 0.8 : 0.4
                Item {
                    readonly property bool drawn: Theme.look.menu.caps && !menuItem.highlighted
                    z: -1
                    anchors.centerIn: parent
                    width: Math.max(Ui.sp(24), parent.width + Ui.sp(12))
                    height: Ui.sp(23)
                    ChipBack { visible: parent.drawn; anchors.fill: parent; cap: true; interactive: false }
                    Rectangle { visible: !parent.drawn; anchors.fill: parent; color: "transparent"; border { width: 1; color: Qt.alpha(menuItem.ink, 0.6) } }
                }
            }
        }

        background: MenuRow {
            id: ground
            implicitWidth: menuItem.implicitWidth
            implicitHeight: appMenu.rowHeight
            hot: menuItem.highlighted && menuItem.enabled
            danger: menuItem.destructive
        }
    }
}
