pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property var control
    readonly property real share: control["share"]
    readonly property bool prints: control["running"] > 0
    readonly property real k: Ui.sp(216) / 216
    readonly property var sheets: ["downloads", "network", "providers"].map(page => "qrc:/App/resources/themes/manga/head-" + page + ".webp")
    property var heap: []
    property real newest: -1

    Instantiator {
        id: rows
        model: App.downloads.list
        delegate: QtObject {
            required property bool isGroup
            required property string cover
            required property int taskRow
            required property int status
            required property real at
            onStatusChanged: later.restart()
        }
        onObjectAdded: later.restart()
        onObjectRemoved: later.restart()
    }
    Timer { id: later; interval: 0; onTriggered: look.gather() }
    // a printed one falls onto the pile
    signal dropped()
    function gather() {
        const done = [], heads = []
        for (let i = 0; i < rows.count; ++i) sort(rows.objectAt(i), done, heads)
        done.sort((x, y) => x.at - y.at)
        const last = done.length > 0 ? done[done.length - 1] : null
        const fell = newest >= 0 && last !== null && last.at > newest
        newest = last?.at ?? 0
        const lie = done.map(one => one.cover).concat(done.length > 0 ? [] : heads).filter((one, i, all) => all.indexOf(one) === i).slice(-3)
        if (String(lie) !== String(heap)) heap = lie
        if (fell && Theme.alive && !Theme.reduceMotion) look.dropped()
    }
    function sort(one: var, done: var, heads: var) {
        if (!one || one.cover === "") return
        if (one.isGroup) heads.push(one.cover)
        else if (one.taskRow < 0) done.push({ at: one.at, cover: one.cover })
    }

    Rectangle {
        id: mill
        x: Ui.sp(8)
        y: Ui.sp(52)
        width: parent.width - Ui.sp(20)
        height: parent.height - Ui.sp(64)
        color: Theme.night ? "#e6e4e1" : "#fffefb"
        transform: Translate { id: slide }
        NumberAnimation { id: comes; target: slide; property: "x"; from: Ui.sp(340); to: 0; duration: Theme.dur(200); easing { type: Easing.OutBack; overshoot: 0.8 } }
        Component.onCompleted: if (Theme.alive && !Theme.reduceMotion) comes.start()

        Item {
            anchors.fill: parent
            clip: true
            readonly property real heapY: height - Ui.sp(191)
            id: room_

            ShaderEffect {
                id: press
                property real run: 60
                readonly property real high: Math.max(658, (room_.heapY - y) / look.k + 34)
                readonly property real drawn: first_.status === Image.Ready && firstInk_.status === Image.Ready ? 1 : 0
                readonly property Image back: back_
                readonly property Image front: front_
                readonly property Image first: first_
                readonly property Image second: second_
                readonly property Image third: third_
                readonly property Image firstInk: firstInk_
                readonly property Image secondInk: secondInk_
                readonly property Image thirdInk: thirdInk_
                x: Math.round((parent.width - width) / 2)
                // its lower end stays where a window is too low for all of it
                y: look.heap.length > 0 ? Math.min(0, room_.heapY - Ui.sp(645)) : Math.min(0, room_.height - Ui.sp(836))
                width: Ui.sp(216)
                height: high * look.k
                fragmentShader: "qrc:/App/src/ui/shaders/manga_press.frag.qsb"
                opacity: Theme.night ? 0.9 : 1
                Timer {
                    readonly property real rate: {
                        const said = App.downloads.speed, n = parseFloat(said)
                        return isNaN(n) ? 0 : /G/i.test(said) ? n * 1000 : /M/i.test(said) ? n : 0
                    }
                    interval: 42
                    repeat: true
                    running: look.prints && look.visible && Theme.alive && !Theme.reduceMotion
                    onTriggered: press.run = (press.run + 0.042 * (18 + 2.2 * Math.min(60, rate))) % 237000
                }
                Repeater {
                    model: [[1, 156, 1], [0, 296, -1], [1, 436, 1], [0, 592, -1], [1, 592, 1]]
                    delegate: Picture {
                        required property var modelData
                        x: ((modelData[0] ? 199 : 17) - 20) * look.k
                        y: (modelData[1] - 20) * look.k
                        width: 40 * look.k
                        height: width
                        source: "qrc:/App/resources/themes/manga/press-gear.webp"
                        mipmap: true
                        rotation: modelData[2] * press.run / 15 * 180 / Math.PI
                    }
                }
            }
            Picture { id: back_; visible: false; source: "qrc:/App/resources/themes/manga/press-back.webp"; mipmap: true }
            Picture { id: front_; visible: false; source: "qrc:/App/resources/themes/manga/press-front.webp"; mipmap: true }
            component Sheet: Picture {
                property int place: 0
                property bool inked: false
                readonly property string of: look.sheets[place]
                visible: false
                asynchronous: true
                source: "image://ink/" + (inked ? "draw" : "cut") + "/236x132/1/" + encodeURIComponent(of)
            }
            Sheet { id: first_ }
            Sheet { id: second_; place: 1 }
            Sheet { id: third_; place: 2 }
            Sheet { id: firstInk_; inked: true }
            Sheet { id: secondInk_; place: 1; inked: true }
            Sheet { id: thirdInk_; place: 2; inked: true }
            Picture {
                visible: look.heap.length === 0
                x: press.x
                y: press.y + 656 * look.k
                width: Ui.sp(216)
                height: Ui.sp(90)
                source: visible ? "qrc:/App/resources/themes/manga/press-tins.webp" : ""
                mipmap: true
            }

            Item {
                x: Ui.sp(35)
                y: room_.heapY
                width: Ui.sp(150)
                height: Ui.sp(84)
                Repeater {
                    model: look.heap.length
                    delegate: Item {
                        id: sheet
                        required property int index
                        readonly property bool uppermost: index === look.heap.length - 1
                        x: index * Ui.sp(58) - Ui.sp(12)
                        y: -Ui.sp(14)
                        width: Ui.sp(52)
                        height: Ui.sp(100)
                        MangaPoster {
                            anchors.centerIn: parent
                            boxWide: Ui.sp(52)
                            boxHigh: Ui.sp(96)
                            decode: 160
                            source: look.heap[sheet.index] ?? ""
                        }
                        transform: [Scale { id: flat; origin.y: 0; yScale: 1 }, Translate { id: down }]
                        SequentialAnimation {
                            id: drops
                            ParallelAnimation {
                                NumberAnimation { target: down; property: "y"; from: Ui.sp(-96); to: 0; duration: Theme.dur(420); easing.type: Easing.InQuad }
                                NumberAnimation { target: flat; property: "yScale"; from: 0.2; to: 1; duration: Theme.dur(150) }
                            }
                            ScriptAction { script: { bump.restart(); thud.land(0); thud.visible = true; hush.restart() } }
                        }
                        Connections {
                            target: look
                            enabled: sheet.uppermost
                            function onDropped() { drops.restart() }
                        }
                    }
                }
                SequentialAnimation {
                    id: bump
                    NumberAnimation { target: give; property: "y"; to: Ui.sp(7); duration: Theme.dur(76) }
                    NumberAnimation { target: give; property: "y"; to: 0; duration: Theme.dur(114) }
                }
                transform: Translate { id: give }
            }
            Timer { id: hush; interval: 1000; onTriggered: thud.visible = false }
            MangaSound { id: thud; visible: false; x: Ui.sp(6); y: room_.heapY - Ui.sp(57); rotation: -6; word: "dosa"; wide: 150; way: "drop" }

            Rectangle {
                visible: look.share >= 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Ui.sp(78)
                color: "#1b1718"
                Column {
                    anchors.centerIn: parent
                    readonly property string left_: look.prints ? App.downloads.timeLeft : ""
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(implicitWidth, mill.width - Ui.sp(16))
                        text: parent.left_ !== "" ? parent.left_ : look.control["percent"]
                        color: "#ffe200"
                        font.pixelSize: Ui.tp(text.length > 11 ? 27 : 36)
                        lineHeight: 0.95
                        elide: Text.ElideRight
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(implicitWidth, mill.width - Ui.sp(16))
                        text: (parent.left_ !== "" ? look.control["percent"] + " " : "") + look.control["caption"]
                        color: "#ffffff"
                        font.pixelSize: Ui.tp(Theme.captionSize)
                        elide: Text.ElideRight
                    }
                }
            }
        }
        Rectangle { anchors { fill: parent; margins: -3 } color: "transparent"; border { width: 3; color: look.pal.key } }
    }
}
