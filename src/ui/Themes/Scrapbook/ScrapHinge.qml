import QtQuick
import App

QtObject {
    id: hinge
    // -1 the left strip let go, 1 the right one, 0 none
    property int loose: 0
    // degrees it hangs at
    property real hang: 5
    property real angle: 0
    property real speed: 0
    readonly property bool moving: loose !== 0 || angle !== 0

    // the strips that have let go so far, as bits
    property int gone: 0
    function pull(side) {
        if (loose !== 0) return
        gone |= side < 0 ? 1 : 2
        if (gone === 3) Secrets.find("s-both")
        loose = side
        Sounds.play("tear", 1.7, 0.45)
        if (Theme.reduceMotion) angle = side * hang
    }
    function press() {
        if (loose === 0) return
        loose = 0
        Sounds.play("tape", 1.2, 0.7)
        if (Theme.reduceMotion) angle = 0
    }
    // a pendulum while it hangs, a hand that presses it when it does not
    function step(time) {
        const to = loose * hang, stiff = loose !== 0 ? 62 : 700, drag = loose !== 0 ? 3 : 40
        for (let left = Math.min(0.05, time); left > 0; left -= 0.008) {
            const dt = Math.min(0.008, left)
            speed += (stiff * (to - angle) - drag * speed) * dt
            angle += speed * dt
        }
        if (Math.abs(to - angle) < 0.03 && Math.abs(speed) < 0.1) {
            angle = to
            speed = 0
        }
    }
    readonly property FrameAnimation clock: FrameAnimation {
        running: hinge.angle !== hinge.loose * hinge.hang || hinge.speed !== 0
        onTriggered: hinge.step(frameTime)
    }
}
