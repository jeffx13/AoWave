pragma ComponentBehavior: Bound
import QtQuick
import App

Item {
    id: peel
    required property var sticker
    property alias size: picture.size
    property alias dark: picture.dark
    readonly property alias art: picture
    // off the page and carried by the pointer
    property bool off: false
    // gone from here, leaving only its mark
    property bool gone: false
    property bool enabled_: true
    // degrees it lies askew, undone when the drag is read
    property real turn: 0
    signal took(point at, point grip)
    signal carried(point at)
    signal dropped(point at)
    signal sentBack()

    width: picture.width
    height: picture.height

    ScrapSticker {
        id: picture
        sticker: peel.sticker
        visible: !peel.off
        ghost: peel.gone
        rotation: peel.turn
        property real curl: Math.min(width, height) * (area.containsMouse && peel.enabled_ && !peel.gone ? 0.2 : 0.1)
        property real pulled: 0
        Behavior on curl { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
        fold: peel.gone ? 0 : Math.max(curl, pulled)
        lift: Math.min(1, pulled / Math.max(1, Math.max(width, height)))
    }
    NumberAnimation { id: down; target: picture; property: "pulled"; to: 0; duration: Theme.dur(190); easing.type: Easing.OutCubic }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: peel.enabled_ && !peel.gone
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: !enabled ? undefined : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point from
        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) return
            down.stop()
            from = mapToItem(null, mouse.x, mouse.y)
        }
        onPositionChanged: mouse => {
            if (!(pressedButtons & Qt.LeftButton)) return
            const at = mapToItem(null, mouse.x, mouse.y)
            if (peel.off) return peel.carried(at)
            const dx = at.x - from.x, dy = at.y - from.y, far = Math.hypot(dx, dy)
            if (far < 3) return
            const back = -peel.turn * Math.PI / 180
            picture.way = Qt.vector2d((dx * Math.cos(back) - dy * Math.sin(back)) / far, (dx * Math.sin(back) + dy * Math.cos(back)) / far)
            picture.pulled = Math.min(far * 0.85, Math.max(picture.width, picture.height) * 0.8)
            if (far < Math.max(picture.width, picture.height) * 0.75) return
            Sounds.play("tear", 1.5, 0.5)
            peel.off = true
            const grip = picture.mapFromItem(null, from.x, from.y)
            peel.took(at, Qt.point(grip.x - picture.width / 2, grip.y - picture.height / 2))
        }
        onReleased: mouse => {
            if (mouse.button === Qt.RightButton) return peel.sentBack()
            if (peel.off) {
                const at = mapToItem(null, mouse.x, mouse.y)
                peel.off = false
                picture.pulled = 0
                peel.dropped(at)
            } else down.restart()
        }
        onCanceled: {
            const was = peel.off
            peel.off = false
            down.restart()
            if (was) peel.dropped(from)
        }
    }
    Loader {
        active: area.containsMouse && !area.pressed
        sourceComponent: AppToolTip { parent: peel; text: picture.words + " · " + picture.day; visible: true }
    }
}
