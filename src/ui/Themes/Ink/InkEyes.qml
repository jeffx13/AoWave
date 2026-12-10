import QtQuick

HoverHandler {
    required property Item owner
    property real moved: 0
    property real goX: 0
    property real goY: 0
    parent: owner.Window.contentItem
    onPointChanged: moved = Date.now()

    // how far the pupils of a face at x, y go, -1 to 1 on each axis; k is points per stage unit
    function at(stage: Item, x: real, y: real, t: real, k: real): var {
        const to = stage.mapFromItem(null, point.scenePosition)
        let dx = to.x / k - x, dy = to.y / k - y
        if (!hovered || Date.now() - moved > 5000) {
            const i = Math.floor(t / 2.7)
            dx = Math.cos(i * 2.4) * 110
            dy = Math.sin(i * 1.7) * 70
        }
        const far = Math.hypot(dx, dy) || 1, share = Math.min(1, far / 130) / far
        goX += (dx * share - goX) * 0.24
        goY += (dy * share - goY) * 0.24
        return [goX, goY]
    }
}
