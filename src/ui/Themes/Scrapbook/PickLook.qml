pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property PickTonight control
    // f is points per pixel of the glass picture, which is 528 by 1140
    readonly property real f: Math.max(1, Math.min(Ui.sp(600), board.height - Ui.sp(120))) / 1140
    readonly property real half_: 264
    // inner outline of the glass as [y, half width] in the picture's pixels
    readonly property var inside: [[96, 224], [252, 212], [372, 196], [492, 172], [612, 144], [692, 120], [772, 92], [836, 60]]
    readonly property real r: 52
    // drawn is the slip on its way out, -1 for none
    property int drawn: -1
    property real out: 0
    property real across: 0
    property real opened: 0
    property real shaken: 0
    property var slips: []
    // the glass grows with the window
    onFChanged: Qt.callLater(show)

    function wall(y) {
        const all = inside
        if (y <= all[0][0]) return all[0][1]
        for (let i = 1; i < all.length; ++i)
            if (y <= all[i][0]) return all[i - 1][1] + (all[i][1] - all[i - 1][1]) * (y - all[i - 1][0]) / (all[i][0] - all[i - 1][0])
        return all[all.length - 1][1]
    }
    // one step in the picture's pixels, returns how much the slips still move
    function step(dt) {
        const all = slips, floor_ = 836 - r
        let moving = 0
        for (const s of all) {
            if (s.gone) continue
            const vx = (s.x - s.px) * 0.985, vy = (s.y - s.py) * 0.985
            s.px = s.x
            s.py = s.y
            s.x += vx
            s.y += vy + 2600 * dt * dt
            s.turn += vx * 0.9
        }
        for (let pass = 0; pass < 3; ++pass) {
            for (let i = 0; i < all.length; ++i) {
                const a = all[i]
                if (a.gone) continue
                for (let j = i + 1; j < all.length; ++j) {
                    const b = all[j], dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy)
                    if (b.gone || d >= 2 * r || d === 0) continue
                    const push = (2 * r - d) / d * 0.5
                    a.x -= dx * push
                    a.y -= dy * push
                    b.x += dx * push
                    b.y += dy * push
                }
                const most = wall(a.y) - r
                if (a.x > half_ + most) a.x = half_ + most
                if (a.x < half_ - most) a.x = half_ - most
                if (a.y > floor_) {
                    a.y = floor_
                    a.px += (a.x - a.px) * 0.25
                }
                if (a.y < 60) a.y = 60
            }
        }
        for (const s of all) if (!s.gone) moving = Math.max(moving, Math.abs(s.x - s.px), Math.abs(s.y - s.py))
        return moving
    }
    function show() {
        for (let i = 0; i < slips.length; ++i) {
            const item = heap.itemAt(i)
            if (!item) continue
            item.x = (slips[i].x - 81) * f
            item.y = (slips[i].y - 52) * f
            item.rotation = slips[i].turn % 360
        }
    }
    function fill() {
        giving.stop()
        drawn = -1
        out = 0
        across = 0
        opened = 0
        shaken = 0
        const count = Math.max(1, control.shows.length)
        const all = []
        for (let i = 0; i < count; ++i) {
            const x = half_ + (Math.random() - 0.5) * 300, y = 120 + (i % 6) * 70 + Math.random() * 30
            all.push({ x: x, y: y, px: x, py: y, turn: Math.random() * 180 - 90, gone: false })
        }
        slips = all
        if (Theme.reduceMotion) for (let i = 0; i < 240; ++i) step(0.016)
        calm.still = 0
        calm.running = !Theme.reduceMotion
        Qt.callLater(show)
    }
    function jolt(x, y) {
        for (const s of slips) {
            s.px -= x * (0.5 + Math.random())
            s.py -= y * (0.5 + Math.random()) - (Math.random() * Math.hypot(x, y) * 0.7)
        }
        calm.still = 0
        calm.running = !Theme.reduceMotion
    }
    function draw() {
        if (drawn >= 0 || control.chosen) return
        const i = Math.floor(Math.random() * slips.length)
        drawn = i
        slips[i].gone = true
        Sounds.play("rustle", 1.1, 0.8)
        calm.still = 0
        calm.running = !Theme.reduceMotion
        if (Theme.reduceMotion) return finish()
        giving.restart()
    }
    function finish() {
        giving.stop()
        if (drawn < 0) {
            drawn = 0
            if (slips.length) slips[0].gone = true
        }
        out = 1
        across = 1
        opened = 1
        control.choose(drawn)
    }

    Component.onCompleted: fill()
    Connections {
        target: look.control
        function onBegan() { look.fill() }
        function onHurried() { look.finish() }
    }
    FrameAnimation {
        id: calm
        property int still: 0
        running: false
        onTriggered: {
            still = look.step(Math.min(0.025, frameTime || 0.016)) < 0.45 ? still + 1 : 0
            look.show()
            if (still > 30) running = false
        }
    }
    SequentialAnimation {
        id: giving
        NumberAnimation { target: look; property: "out"; from: 0; to: 1; duration: Theme.dur(240); easing.type: Easing.OutCubic }
        NumberAnimation { target: look; property: "across"; from: 0; to: 1; duration: Theme.dur(220); easing.type: Easing.InOutCubic }
        ScriptAction { script: Sounds.play("page", 1.4, 0.7) }
        NumberAnimation { target: look; property: "opened"; from: 0; to: 1; duration: Theme.dur(230); easing.type: Easing.OutBack }
        ScriptAction { script: look.control.choose(look.drawn) }
    }

    Rectangle { anchors.fill: parent; color: look.pal.scrim }
    Item {
        id: board
        anchors.centerIn: parent
        width: Math.min(Ui.sp(960), parent.width - Ui.sp(60))
        height: Math.min(Ui.sp(700), parent.height - Ui.sp(90))
        ScrapShade { anchors.fill: parent; fall: [3, 8, 12, 40] }
        Rectangle { anchors.fill: parent; color: Theme.pal.paper }
        ScrapPic { anchors.fill: parent; name: Theme.night ? "black" : "paper"; lap: Qt.size(Ui.sp(720), Ui.sp(720)) }
        Text {
            x: Ui.sp(34)
            y: Ui.sp(24)
            width: parent.width - 2 * x
            text: qsTr("What shall I watch?")
            color: Theme.textPrimary
            font.pixelSize: Ui.tp(30)
            Accessible.role: Accessible.Heading
        }
        Text {
            x: Ui.sp(34)
            anchors { bottom: parent.bottom; bottomMargin: Ui.sp(20) }
            opacity: look.drawn < 0 ? 1 : 0
            text: qsTr("Shake the glass, or reach in")
            color: Theme.pal.sub
            font.pixelSize: Ui.tp(Theme.bodySize)
        }
    }

    Item {
        id: jar
        property point shove: Qt.point(0, 0)
        width: 528 * look.f
        height: 1140 * look.f
        x: board.x + (board.width - width) / 2 - board.width * 0.26 * look.across + shove.x
        y: board.y + Ui.sp(70) + (board.height - Ui.sp(120) - height) / 2 + shove.y
        Behavior on shove { enabled: !hand.pressed; PropertyAnimation { duration: Theme.dur(220); easing.type: Easing.OutBack } }
        rotation: shove.x * 0.08

        ScrapShade { x: parent.width * 0.16; y: parent.height - Ui.sp(14); width: parent.width * 0.68; height: Ui.sp(10); radius: height / 2; fall: [3, 8, 6, 18] }
        Picture {
            anchors.fill: parent
            source: "qrc:/App/resources/themes/scrapbook/jar.webp"
            mipmap: true
        }
        Repeater {
            id: heap
            model: look.slips.length
            Picture {
                required property int index
                width: 162 * look.f
                height: 104 * look.f
                visible: index !== look.drawn
                source: "qrc:/App/resources/themes/scrapbook/fold-" + index % 6 + ".webp"
                mipmap: true
                antialiasing: true
            }
        }
        Picture {
            anchors.fill: parent
            source: "qrc:/App/resources/themes/scrapbook/jar.webp"
            mipmap: true
            opacity: 0.18
        }
        MouseArea {
            id: hand
            anchors.fill: parent
            preventStealing: true
            hoverEnabled: true
            cursorShape: !enabled ? Qt.ArrowCursor : pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            enabled: look.drawn < 0
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Shake the glass, or reach in")
            Accessible.onPressAction: look.draw()
            property point from
            property point last
            property real far
            onPressed: mouse => {
                from = mapToItem(look, mouse.x, mouse.y)
                last = from
                far = 0
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                const at = mapToItem(look, mouse.x, mouse.y)
                const dx = at.x - last.x, dy = at.y - last.y
                last = at
                far += Math.hypot(dx, dy)
                look.shaken += Math.hypot(dx, dy)
                jar.shove = Qt.point(Math.max(-Ui.sp(110), Math.min(Ui.sp(110), at.x - from.x)), Math.max(-Ui.sp(60), Math.min(Ui.sp(30), at.y - from.y)))
                if (Math.hypot(dx, dy) > 6) {
                    look.jolt(-dx * 0.16, -dy * 0.12)
                    if (Math.random() < 0.12) Sounds.play("rustle", 0.9 + Math.random() * 0.4, 0.5)
                }
                if (look.shaken > Ui.sp(2600)) {
                    Secrets.find("s-jar")
                    look.draw()
                }
            }
            onReleased: {
                jar.shove = Qt.point(0, 0)
                if (far < Ui.sp(8)) look.draw()
                else if (look.shaken > Ui.sp(700)) look.draw()
            }
        }
    }

    Item {
        visible: look.drawn >= 0
        readonly property real fromX: jar.x + jar.width / 2
        readonly property real fromY: jar.y + 380 * look.f
        readonly property real mouthY: jar.y - Ui.sp(26)
        readonly property real toX: board.x + Math.min(board.width * 0.66, board.width - card.width / 2 - Ui.sp(16))
        readonly property real toY: board.y + board.height * 0.52
        x: fromX + (toX - fromX) * look.across
        y: fromY + (mouthY - fromY) * look.out + (toY - mouthY) * look.across
        rotation: (1 - look.opened) * 24 * look.out - 1.5 * look.opened

        Item {
            anchors.centerIn: parent
            width: 124 * look.f + (card.width - 124 * look.f) * look.opened
            height: 72 * look.f + (card.height - 72 * look.f) * look.opened
            ScrapShade { anchors.fill: parent; fall: [2, 5, 8, 22] }
            Rectangle { anchors.fill: parent; color: "#fbf4e2" }
            ScrapPic { anchors.fill: parent; name: "stock"; lap: Qt.size(Ui.sp(480), Ui.sp(240)); opacity: 0.6; dark: false }
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    y: parent.height * (index + 1) / 3
                    width: parent.width
                    height: 2
                    gradient: Gradient { GradientStop { position: 0; color: "#22352c24" } GradientStop { position: 1; color: "#40ffffff" } }
                }
            }
        }
        Item {
            id: card
            x: -width / 2
            y: -height / 2
            width: picked.width + Ui.sp(52)
            height: picked.height + Ui.sp(56)
            opacity: Math.max(0, look.opened * 2 - 1)
            visible: opacity > 0
            PickedShow {
                id: picked
                anchors.centerIn: parent
                pick: look.control
                ink: "#30271f"
                soft: "#5d4f3b"
            }
            ScrapTape { x: parent.width / 2 - width / 2; y: -Ui.sp(12); width: Ui.sp(96); height: Ui.sp(26); rotation: -3; pattern: "yellow" }
        }
    }
}
