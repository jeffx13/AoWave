import QtQuick
import QtQuick.Controls
import App

Popup {
    id: popup
    // declare it in its opener, or pressing that button closes and reopens it
    property bool toggledByParent: false
    property bool dialog: false
    // "ask" for a question
    property string kind: "menu"
    // the scale it opens from, as the theme has it
    property real slam: dialog ? 1 : Theme.look.menu.pops || 1
    readonly property bool overlay: Ui.inOverlay(parent)
    // the most its content may take of the window, beyond which it scrolls
    readonly property real tallest: Math.max(Ui.sp(120), (Overlay.overlay?.height ?? 0) - Ui.sp(16) - topPadding - bottomPadding)

    padding: 0
    closePolicy: toggledByParent ? Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                                 : Popup.CloseOnEscape | Popup.CloseOnPressOutside

    onAboutToShow: ++Ui.popups
    function toggle() {
        if (visible) close()
        else open()
    }

    // the app may leave the page by itself, for a video opened from outside; Qt hides its own layer
    // while the last popup in it still closes, which must not close it again
    Connections {
        target: popup.visible && popup.parent !== popup.Overlay.overlay ? popup.parent : null
        function onVisibleChanged() { if (!popup.parent.visible) popup.close() }
    }

    Overlay.modal: Rectangle {
        color: Theme.pal.scrim
        Place.pointer: Qt.ArrowCursor
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: popup.unrolls ? 1 : 0; to: 1; duration: Theme.dur(120); easing.type: Easing.OutCubic }
        NumberAnimation { target: popup; property: "unrolled"; from: popup.unrolls ? 0 : 1; to: 1; duration: Theme.dur(150); easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: popup.slam; to: 1; duration: Theme.dur(110); easing { type: Easing.OutBack; overshoot: 1.1 } } // uilint: ok only where a theme lets it pop
    }
    readonly property bool unrolls: Theme.look.menu.unrolls && !dialog
    property real unrolled: 1
    // how much of what it says is there, where a theme lets the words come later
    property real told: 1
    Binding { target: popup.contentItem; property: "opacity"; value: Math.max(0, popup.unrolled * 2 - 1) * popup.told }
    exit:  Transition { NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.dur(90);  easing.type: Easing.InCubic  } }

    background: PopupBack {
        kind: popup.kind
        Place.over: popup.overlay
        dialog: popup.dialog
        unrolled: popup.unrolled
        hook: popup.toggledByParent && popup.parent ? popup.parent.width / 2 - popup.x : -1
        rise: popup.toggledByParent && popup.parent ? popup.y - popup.parent.height : 0
    }
}
