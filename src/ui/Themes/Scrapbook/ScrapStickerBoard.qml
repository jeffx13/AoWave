pragma ComponentBehavior: Bound
import QtQuick
import App
import "scenes.js" as Scenes

Item {
    id: board
    required property Playground ground
    // the sticker sheet while open, which takes back what is let go over it
    property Item sheet: null
    // History's two views hold their own stickers, and each show's page its own
    property bool statistics: Scenes.kept.statistics
    readonly property string page: ground.page === "history" && statistics ? "statistics"
                                   : ground.page === "details" && App.show.link ? "details " + App.show.link : ground.page
    readonly property var placed: App.keepsakes.stickers.filter(one => one.page === page)
    property var waiting: Scenes.kept.waiting.slice()
    property var held: null
    property point grip
    property point pointer
    // goes up whenever what lies under the stickers may have moved
    property int settled: 0
    clip: true

    // rects of words and controls on the page, in the board's points
    property var taken: []
    function pressable(one) {
        // a segmented strip's plate and icons are no bare paper
        if (one.longestCount !== undefined || one.checkable !== undefined || one.displayText !== undefined || one.cursorPosition !== undefined) return true
        return one.acceptedButtons !== undefined && one.enabled && one.cursorShape === Qt.PointingHandCursor
    }
    function survey() {
        const all = [], most = width * height / 4
        const walk = (one, left_, top_, right_, bottom_) => {
            if (one === board.ground || !one.visible || one.opacity < 0.05) return
            const at = one.mapToItem(board, 0, 0, one.width, one.height)
            if (one.clip) {
                left_ = Math.max(left_, at.x)
                top_ = Math.max(top_, at.y)
                right_ = Math.min(right_, at.x + at.width)
                bottom_ = Math.min(bottom_, at.y + at.height)
                if (right_ <= left_ || bottom_ <= top_) return
            }
            let box = null
            if (one.contentWidth !== undefined && one.text !== undefined && one.lineCount !== undefined) {
                const spare = one.width - one.contentWidth, side = one.effectiveHorizontalAlignment
                const from = side === Text.AlignRight ? spare : side === Text.AlignHCenter ? spare / 2 : 0
                if (one.text !== "") box = one.mapToItem(board, from, 0, one.contentWidth, one.contentHeight)
            } else if ((board.pressable(one) || one.decodeWidth !== undefined || one.paintedWidth !== undefined) && at.width * at.height < most) box = at
            if (box) {
                const x = Math.max(left_, box.x), y = Math.max(top_, box.y), r = Math.min(right_, box.x + box.width), d = Math.min(bottom_, box.y + box.height)
                if (r > x && d > y) all.push([x, y, r, d])
            }
            const kids = one.children
            for (let i = 0; i < kids.length; ++i) walk(kids[i], left_, top_, right_, bottom_)
        }
        walk(board.Window.contentItem, 0, 0, width, height)
        taken = all
    }
    // a die cut's corners are bare paper, so a sticker's box may lap a little over its neighbour
    function free(x, y, w, h) {
        if (x - w / 2 < 0 || y - h / 2 < 0 || x + w / 2 > width || y + h / 2 > height) return false
        const l = x - w * 0.4, r = x + w * 0.4, t = y - h * 0.4, d = y + h * 0.4
        return !taken.some(one => l < one[2] && r > one[0] && t < one[3] && d > one[1])
    }
    // the nearest place to (x, y) where one of that size covers nothing, or null
    function spot(x, y, w, h) {
        x = Math.max(w / 2, Math.min(width - w / 2, x))
        y = Math.max(h / 2, Math.min(height - h / 2, y))
        if (free(x, y, w, h)) return Qt.point(x, y)
        for (let far = Ui.sp(34); far <= Ui.sp(340); far += Ui.sp(34))
            for (let i = 0, n = Math.round(far / Ui.sp(11)); i < n; ++i) {
                const a = i / n * 2 * Math.PI + Math.PI / 2
                const px = x + far * Math.cos(a), py = y + far * Math.sin(a)
                if (free(px, py, w, h)) return Qt.point(px, py)
            }
        return null
    }

    function lift(sticker, at, grip_) {
        held = sticker
        grip = grip_
        move(at)
    }
    function move(at) { pointer = mapFromItem(null, at.x, at.y) }
    function drop(at) {
        const sticker = held
        if (!sticker) return
        move(at)
        const middle = Qt.point(pointer.x - grip.x, pointer.y - grip.y), w = hand.width, h = hand.height
        held = null
        forget(sticker.id)
        survey()
        const over = sheet && sheet.visible && sheet.contains(sheet.mapFromItem(null, at.x, at.y))
        const to = over ? null : spot(middle.x, middle.y, w, h)
        if (!to) {
            Sounds.play("page", 1.3, 0.6)
            return App.keepsakes.stick(sticker.id, "", 0, 0, 0)
        }
        const turn = Math.round((Math.random() * 2 - 1) * 9)
        Scenes.kept.slapped = sticker.id
        Sounds.play("knock", 1.4, 0.6)
        App.keepsakes.stick(sticker.id, page, to.x / width, (to.y + Ui.scrolled) / Math.max(1, height), turn)
    }
    function forget(id) {
        Scenes.kept.waiting = Scenes.kept.waiting.filter(one => one.id !== id)
        waiting = Scenes.kept.waiting.slice()
    }
    function back(sticker) {
        forget(sticker.id)
        Sounds.play("page", 1.3, 0.6)
        App.keepsakes.stick(sticker.id, "", 0, 0, 0)
    }

    Component.onCompleted: {
        Scenes.kept.board = board
        rest.restart()
    }
    Component.onDestruction: if (Scenes.kept.board === board) Scenes.kept.board = null
    onPageChanged: rest.restart()
    onWidthChanged: rest.restart()
    onHeightChanged: rest.restart()
    Connections { target: Ui; function onScrolledChanged() { rest.restart() } }
    // a page's own tabs change what lies there without a change of page
    Connections { target: board.Window.window; function onActiveFocusItemChanged() { rest.restart() } }
    // surveys once the page is still, and again for covers that arrive late
    Timer { id: rest; interval: 180; onTriggered: { board.survey(); ++board.settled; again.restart() } }
    Timer { id: again; interval: 900; onTriggered: { board.survey(); ++board.settled } }

    Repeater {
        model: board.placed
        Item {
            id: stuck
            required property var modelData
            readonly property real middleX: modelData.x * board.width
            readonly property real middleY: modelData.y * board.height - Ui.scrolled
            // aside is how far it gives way to the page, tucked means there is no room at all
            property point aside: Qt.point(0, 0)
            property bool tucked: true
            function look() {
                if (middleY < -peel.height || middleY > board.height + peel.height) return
                const to = board.spot(middleX + aside.x, middleY + aside.y, peel.width, peel.height)
                const near = to && board.spot(middleX, middleY, peel.width, peel.height)
                tucked = !to
                if (near) aside = Qt.point(near.x - middleX, near.y - middleY)
            }
            x: middleX + aside.x - peel.width / 2
            y: middleY + aside.y - peel.height / 2
            width: peel.width
            height: peel.height
            opacity: tucked && !peel.off ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Theme.dur(160) } }
            Connections { target: board; function onSettledChanged() { stuck.look() } }
            ScrapPeel {
                id: peel
                sticker: stuck.modelData
                turn: stuck.modelData.turn
                enabled_: !stuck.tucked
                onTook: (at, grip_) => board.lift(sticker, at, grip_)
                onCarried: at => board.move(at)
                onDropped: at => board.drop(at)
                onSentBack: board.back(sticker)
            }
            NumberAnimation {
                id: slap
                target: stuck
                property: "scale"
                from: 1.14
                to: 1
                duration: Theme.dur(170)
                easing.type: Easing.InQuad
            }
            Component.onCompleted: {
                look()
                if (Scenes.kept.slapped !== modelData.id) return
                Scenes.kept.slapped = 0
                slap.restart()
            }
        }
    }

    Repeater {
        model: board.waiting
        Item {
            id: fresh
            required property var modelData
            required property int index
            property point at: Qt.point(-1000, -1000)
            x: at.x - width / 2
            y: at.y - height / 2
            width: freshPeel.width
            height: freshPeel.height
            function place() {
                board.survey()
                const want = Qt.point(board.width - Ui.sp(250) - index * Ui.sp(130), board.height - Ui.sp(120))
                at = board.spot(want.x, want.y, width, height) ?? Qt.point(-1000, -1000)
            }
            ScrapPeel {
                id: freshPeel
                sticker: fresh.modelData
                size: 1.15
                turn: [-7, 5, -3, 8, -6, 4][fresh.index % 6]
                art.lift: 0.35
                onTook: (at_, grip_) => board.lift(sticker, at_, grip_)
                onCarried: at_ => board.move(at_)
                onDropped: at_ => board.drop(at_)
                onSentBack: board.back(sticker)
            }
            Rectangle {
                x: parent.width - width / 2
                y: -height / 2
                width: Ui.sp(24)
                height: width
                radius: width / 2
                color: Theme.pal.card
                border { width: 1; color: Theme.pal.line }
                AppIcon { anchors.centerIn: parent; name: "x"; size: Ui.sp(14); color: Theme.pal.text }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Put on the sheet")
                    Accessible.onPressAction: board.back(fresh.modelData)
                    onClicked: board.back(fresh.modelData)
                }
            }
            ParallelAnimation {
                id: slam
                NumberAnimation { target: fresh; property: "scale"; from: 2.6; to: 1; duration: Theme.dur(220); easing.type: Easing.InCubic }
                NumberAnimation { target: fresh; property: "opacity"; from: 0; to: 1; duration: Theme.dur(130) }
                NumberAnimation { target: fresh; property: "rotation"; from: -24; to: 0; duration: Theme.dur(220); easing.type: Easing.InCubic }
                onFinished: Sounds.play("knock", 0.9, 0.8)
            }
            Component.onCompleted: {
                place()
                slam.restart()
            }
            Connections {
                target: board
                function onSettledChanged() { if (!freshPeel.off && !board.free(fresh.at.x, fresh.at.y, fresh.width, fresh.height)) fresh.place() }
            }
        }
    }

    ScrapSticker {
        id: hand
        sticker: board.held ?? ({ kind: "first" })
        visible: board.held !== null
        x: board.pointer.x - board.grip.x - width / 2
        y: board.pointer.y - board.grip.y - height / 2
        scale: 1.06
        rotation: -3
        lift: 1
        way: Qt.vector2d(-0.707, 0.707)
        fold: Math.min(width, height) * 0.22
        dark: false
    }
}
