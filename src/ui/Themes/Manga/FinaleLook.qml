pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import App
import "../scene.js" as Scene

Skin {
    id: look
    required property Finale control
    readonly property var show: control.show
    readonly property int score: control.score
    // both pages are printed on white, by night too
    Place.slip: true
    readonly property var shots: show.shots ?? []
    readonly property string cover: String(show.cover ?? "")
    // no picture stands twice, one large, up to three in panels, the rest printed small
    readonly property var dealt: {
        const n = shots.length
        if (n < 4) return { great: n > 0 ? shots[n - 1].image : cover, panels: shots.slice(0, -1), rest: [] }
        const places = [0, Math.floor(n * 0.56), n - 1]
        let great = Math.floor(n * 0.4)
        if (places.includes(great)) great = places.includes(great - 1) ? great + 1 : great - 1
        return { great: shots[great].image, panels: places.map(i => shots[i]), rest: shots.filter((one, i) => i !== great && !places.includes(i)) }
    }
    readonly property var bowing: App.show.link === show.link ? (App.show.cast ?? []).map(one => String(one.photo ?? "")).filter(photo => photo !== "").slice(0, 5) : []
    readonly property int columns: dealt.rest.length > 24 ? 9 : 6
    readonly property var small_: {
        const rest = dealt.rest, most = columns === 9 ? 54 : 24
        return rest.length <= most ? rest : Array.from({ length: most }, (none, i) => rest[Math.round(i * (rest.length - 1) / (most - 1))])
    }
    readonly property var three: dealt.panels

    // ms since it opened
    property real t: Theme.reduceMotion ? 900 : 0
    readonly property bool shown: control.shown
    onShownChanged: arrive()
    Component.onCompleted: arrive()
    function arrive() { if (shown && !Theme.reduceMotion) opening.restart() }
    NumberAnimation { id: opening; target: look; property: "t"; from: 0; to: 900; duration: Theme.dur(900) }
    function part(from, long_) { return Math.max(0, Math.min(1, (t - from) / long_)) }
    function out(k) { return 1 - (1 - k) * (1 - k) }
    readonly property real jump: { const k = part(690, 190); return k <= 0 || k >= 1 ? 0 : Ui.sp(11) * Math.cos(k * 9) * (1 - k) }

    MangaPaper { anchors.fill: parent; dark: false; color: "#fbf9f3" }
    Rectangle {
        x: look.width / 2 - width
        width: Ui.sp(60)
        height: parent.height
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#001b1718" } GradientStop { position: 1; color: "#471b1718" } }
    }
    Rectangle {
        x: look.width / 2
        width: Ui.sp(60)
        height: parent.height
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#471b1718" } GradientStop { position: 1; color: "#001b1718" } }
    }

    property bool lit: false
    Timer { id: dim; interval: 1400; onTriggered: look.lit = false }
    onScoreChanged: {
        if (score === 0) return
        verdict.shown = false
        verdict.shown = true
        if (score < 9 || Theme.reduceMotion) return
        lit = true
        dim.restart()
        yay.land(240)
        yay.visible = true
        hush.restart()
        if (score === 10) bits.restart()
    }

    Item {
        readonly property real k: Math.min(1.25, look.width / Ui.sp(1440), look.height / Ui.sp(900))
        width: Ui.sp(1440)
        height: Ui.sp(900)
        x: (look.width - width * k) / 2
        y: Math.max(0, (look.height - height * k) / 2) + look.jump
        scale: k
        transformOrigin: Item.TopLeft

        MangaPane {
            id: great
            x: Ui.sp(24)
            y: Ui.sp(56)
            width: Ui.sp(672)
            height: Ui.sp(404)
            visible: look.shots.length > 0
            source: look.shots.length > 0 ? look.dealt.great : ""
            light: 1
            still: "#fffdf8"
            rim: 4
            edge: "#1b1718"
            hovered: look.lit || hand.hovered
            HoverHandler { id: hand }
            Stage {
                id: rush
                readonly property bool gold: look.score === 10
                property bool settled: false
                anchors { fill: parent; margins: 4 }
                folder: "manga"
                fps: 8
                running: look.shown && (gold || !settled) && Theme.alive && !Theme.reduceMotion
                still: 0
                onGoldChanged: repaint()
                onPaint: t => {
                    const c = gold ? [1, 0.86, 0.1] : [1, 0.992, 0.973]
                    Scene.fx(rush, "lines", settled && !gold ? 0 : t, { box: [Ui.sp(278), Ui.sp(178), 170 / 6.28319, 2.3], spot: [width * 0.5, height * 0.46], c1: c, c2: gold ? [1, 0.97, 0.6] : c })
                }
                Timer { interval: 2000; running: look.shown; onTriggered: { rush.settled = true; rush.repaint() } }
            }
        }
        Item {
            visible: look.shots.length === 0
            x: Ui.sp(24)
            y: Ui.sp(56)
            width: Ui.sp(672)
            height: Ui.sp(404)
            MangaFx { anchors.fill: parent; mode: 0; from: Qt.point(width / 2, height / 2); to: Qt.point(width * 0.3, height * 0.34) }
            MangaPoster { anchors.centerIn: parent; boxWide: parent.width; boxHigh: parent.height - Ui.sp(8); rim: 4; decode: 600; source: look.shots.length === 0 ? look.cover : "" }
        }
        // the seal's word is cut out, so it stands on a white disc
        Rectangle {
            readonly property real k: look.part(520, 210)
            x: Ui.sp(560)
            y: Ui.sp(28)
            width: Ui.sp(150)
            height: width
            radius: width / 2
            color: "#fffdf8"
            Picture { anchors.fill: parent; source: "qrc:/App/resources/themes/manga/done.webp"; mipmap: true }
            opacity: Math.min(1, k * 1.4)
            scale: k < 0.75 ? 3.4 - 2.48 * k / 0.75 : 0.92 + 0.08 * (k - 0.75) / 0.25
            rotation: -30 * (1 - k)
        }

        MangaWords {
            id: title
            x: Ui.sp(30)
            y: Ui.sp(476)
            text: look.show.title ?? ""
            size: 47
            most: Ui.sp(660)
            fly: i => look.part(300 + 60 * i, 110)
        }
        Text {
            id: sum
            x: Ui.sp(36)
            y: title.y + title.implicitHeight + Ui.sp(12)
            width: Ui.sp(660)
            text: look.control.sum
            color: "#1b1718"
            font.pixelSize: Ui.tp(20)
            elide: Text.ElideRight
        }
        Grid {
            id: prints
            readonly property real room_: Ui.sp(876) - y
            readonly property int numbers: look.shots.length > 0 ? 0 : Math.min(96, look.show.episodes ?? 0)
            readonly property int rows_: Math.max(1, Math.ceil((numbers || look.small_.length) / columns))
            readonly property real wide_: (Ui.sp(672) - (look.columns - 1) * spacing) / look.columns
            x: Ui.sp(24)
            y: sum.y + Ui.sp(40)
            columns: look.columns
            spacing: Ui.sp(8)
            Repeater {
                model: look.small_
                MangaPane {
                    required property int index
                    required property var modelData
                    readonly property real k: look.part(120 + 18 * Math.min(index, 30), 140)
                    width: prints.wide_
                    height: Math.min(width * 0.58, (prints.room_ - (prints.rows_ - 1) * prints.spacing) / prints.rows_)
                    source: modelData.image
                    opacity: k > 0.4 ? 1 : 0
                    light: 1
                    still: "#fffdf8"
                    rim: 2
                    edge: "#1b1718"
                    hovered: look.lit || near.hovered
                    HoverHandler { id: near }
                }
            }
            Repeater {
                model: prints.numbers
                Rectangle {
                    required property int index
                    width: Ui.sp(50)
                    height: Math.min(Ui.sp(36), (prints.room_ - (prints.rows_ - 1) * prints.spacing) / prints.rows_)
                    color: "#1b1718"
                    Text { anchors.centerIn: parent; text: parent.index + 1; color: "#ffffff"; font.pixelSize: Math.min(Ui.tp(17), parent.height * 0.62) }
                }
            }
            states: State { when: look.shots.length === 0; PropertyChanges { prints.columns: 12; prints.spacing: Ui.sp(6) } }
        }

        MangaCut {
            visible: look.three.length === 0
            x: Ui.sp(740)
            y: Ui.sp(56)
            width: Ui.sp(676)
            height: Ui.sp(414)
            rim: 4
            MangaFx { anchors { fill: parent; margins: Ui.sp(6) } mode: 0; from: Qt.point(width / 2, height / 2); to: Qt.point(Ui.sp(180), Ui.sp(110)); seed: 11 }
            Text { anchors.centerIn: parent; text: "おわり"; color: "#1b1718"; font.pixelSize: Ui.tp(96) }
        }
        Repeater {
            model: look.three.length
            MangaPane {
                id: tri
                required property int index
                readonly property var one: look.three[index] ?? ({ image: "", at: 0, number: 0 })
                readonly property int n: look.three.length
                readonly property real k: look.part(60 + 70 * index, 130)
                x: Ui.sp(n === 3 ? [740, 1057, 740][index] : 740) + Ui.sp(40) * (1 - look.out(k))
                y: Ui.sp(n === 3 ? [56, 56, 280][index] : [56, 270][index])
                width: Ui.sp(n === 3 ? [330, 359, 676][index] : 676)
                height: Ui.sp(n === 3 ? [214, 214, 190][index] : n === 2 ? 200 : 414)
                opacity: k
                a: Qt.point(n === 3 && index === 1 ? Ui.sp(20) : 0, 0)
                c: Qt.point(width - (n === 3 && index === 0 ? Ui.sp(20) : 0), height)
                source: one.image
                cut: n === 3 && index < 2 ? Qt.size(540, 270) : Qt.size(1010, n === 1 ? 560 : 260)
                zoom: 1.5
                rim: 3
                edge: "#1b1718"
                light: 1
                still: "#fffdf8"
                MangaNote {
                    x: Ui.sp(24)
                    y: parent.height - Ui.sp(6) - height
                    size: 17
                    text: {
                        const day = tri.one.at > 0 ? new Date(tri.one.at) : null
                        const said = !day ? "" : day.toDateString() === new Date().toDateString() ? qsTr("Today").toLowerCase() : Ui.dateText(day, "day")
                        return [tri.one.number > 0 ? "E" + tri.one.number : "", said].filter(part => part !== "").join(" · ")
                    }
                }
            }
        }

        Item {
            id: card
            readonly property real k: look.part(140, 190)
            readonly property bool asked: look.control.services.length > 0
            x: Ui.sp(752)
            y: Ui.sp(492) + Ui.sp(60) * (1 - look.out(k))
            width: Ui.sp(652)
            height: Ui.sp(asked ? 290 : 188)
            rotation: 2 - 3 * look.out(k)
            opacity: k
            Rectangle { x: Ui.sp(10) - 3; y: Ui.sp(12) - 3; width: parent.width + 6; height: parent.height + 6; antialiasing: true; color: "#331b1718" }
            Rectangle { anchors { fill: parent; margins: -3 } antialiasing: true; color: "#1b1718" }
            Rectangle { anchors.fill: parent; antialiasing: true; color: "#fffdf8" }
            Shape {
                anchors { fill: parent; margins: Ui.sp(12) }
                ShapePath {
                    strokeColor: "#1b1718"
                    strokeWidth: Ui.sp(5) / 2
                    strokeStyle: ShapePath.DashLine
                    dashPattern: [3.4, 2.2]
                    fillColor: "transparent"
                    PathRectangle { width: Ui.sp(628); height: card.height - Ui.sp(24) }
                }
            }
            Rectangle {
                x: -Ui.sp(12) - 3
                y: Ui.sp(32) - 3
                width: heading.implicitWidth + Ui.sp(70) + 6
                height: Ui.sp(68) + 6
                color: "#1b1718"
                Rectangle { anchors { fill: parent; margins: 3 } color: "#ffe200" }
                Text {
                    id: heading
                    x: Ui.sp(44) + 3
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.asked ? qsTr("How was it?") : qsTr("The end")
                    color: "#1b1718"
                    font.pixelSize: Ui.tp(42)
                }
            }
            Item {
                id: post
                x: parent.width - Ui.sp(30) - width
                y: Ui.sp(24)
                width: Ui.sp(118)
                height: Ui.sp(104)
                rotation: 4
                Repeater {
                    model: 2
                    Item {
                        id: teeth
                        required property int index
                        x: index === 0 ? Ui.sp(3) : 0
                        y: index === 0 ? Ui.sp(4) : 0
                        width: post.width
                        height: post.height
                        opacity: index === 0 ? 0.3 : 1
                        Rectangle { anchors { fill: parent; margins: Ui.sp(4) } color: teeth.index === 0 ? "#1b1718" : "#fffdf8" }
                        Repeater {
                            model: 28
                            Rectangle {
                                required property int index
                                readonly property int side: index < 8 ? 0 : index < 16 ? 1 : index < 22 ? 2 : 3
                                readonly property int at: index < 8 ? index : index < 16 ? index - 8 : index < 22 ? index - 16 : index - 22
                                width: Ui.sp(8)
                                height: width
                                radius: width / 2
                                color: teeth.index === 0 ? "#1b1718" : "#fffdf8"
                                x: side < 2 ? Ui.sp(3) + at * (teeth.width - Ui.sp(14)) / 7 : side === 2 ? 0 : teeth.width - width
                                y: side < 2 ? (side === 0 ? 0 : teeth.height - height) : Ui.sp(14) + at * (teeth.height - Ui.sp(36)) / 5
                            }
                        }
                    }
                }
                Rectangle {
                    anchors { fill: parent; margins: Ui.sp(8) }
                    color: "#ffe200"
                    border { width: 2; color: "#1b1718" }
                    CoverImage { visible: look.dealt.great !== look.cover; x: Ui.sp(5); y: Ui.sp(5); width: Ui.sp(54); height: parent.height - Ui.sp(10); radius: 0; decodeWidth: 120; source: visible ? look.cover : "" }
                    Text { visible: look.dealt.great === look.cover; x: Ui.sp(5); width: Ui.sp(54); height: parent.height; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "完"; color: "#1b1718"; font.pixelSize: Ui.tp(46) }
                    Text { x: parent.width - Ui.sp(6) - height / 2 - width / 2; y: parent.height / 2 - height / 2; rotation: 90; text: "AoWave"; color: "#1b1718"; font.pixelSize: Ui.tp(18) }
                    Text { x: parent.width - Ui.sp(27) - height / 2 - width / 2; y: parent.height * 0.62 - height / 2; rotation: 90; text: qsTr("No. %1").arg(Math.max(1, App.keepsakes.issues())); color: "#c8000f"; font.pixelSize: Ui.tp(15) }
                }
            }

            Row {
                visible: card.asked
                x: Ui.sp(34)
                y: Ui.sp(118)
                height: Ui.sp(100)
                spacing: (Ui.sp(584) - Ui.sp(633)) / 9
                Repeater {
                    model: 10
                    ScoreMark {
                        id: note
                        finale: look.control
                        readonly property bool on: index + 1 === look.score
                        anchors.verticalCenter: parent.verticalCenter
                        width: Ui.sp(48 + index * 3.4)
                        height: width
                        z: on ? 2 : 0
                        scale: on ? 1.28 : hot ? 1.18 : 1
                        rotation: on || hot ? -6 : 0
                        Behavior on scale { NumberAnimation { duration: Theme.dur(100) } }
                        MangaBurst {
                            anchors.fill: parent
                            rays: 14
                            seed: note.index + 2
                            fill: note.given ? "#e60012" : Qt.tint("#fffdf8", Qt.rgba(1, 0.886, 0, 0.11 * note.index))
                        }
                        Text {
                            anchors.centerIn: parent
                            text: note.index + 1
                            color: note.given ? "#ffffff" : "#1b1718"
                            font.pixelSize: Ui.tp(21 + note.index * 1.2)
                        }
                        FocusRing { shown: note.activeFocus; radius: width / 2 }
                    }
                }
            }
            Row {
                x: Ui.sp(34)
                y: parent.height - Ui.sp(28) - height
                spacing: Ui.sp(14)
                AppButton {
                    visible: !!look.show.genre
                    implicitHeight: Ui.sp(46)
                    iconName: "search"
                    text: qsTr("More like this")
                    onClicked: look.control.more()
                }
                AppButton {
                    secondary: true
                    implicitHeight: Ui.sp(46)
                    iconName: "x"
                    text: qsTr("Close")
                    focus: true
                    onClicked: look.control.close()
                }
            }
            Rectangle {
                id: verdict
                property bool shown: false
                property real k: 1
                visible: shown && look.score > 0
                x: parent.width - Ui.sp(164) - width
                y: Ui.sp(8)
                z: 4
                width: Ui.sp(128)
                height: width
                radius: width / 2
                color: "#e60012"
                opacity: Math.min(1, k * 1.4)
                scale: k < 0.7 ? 2.8 - 1.9 * k / 0.7 : 0.9 + 0.1 * (k - 0.7) / 0.3
                rotation: -30 + 19 * Math.min(1, k / 0.7)
                onShownChanged: if (shown && !Theme.reduceMotion) strike.restart()
                NumberAnimation { id: strike; target: verdict; property: "k"; from: 0; to: 1; duration: Theme.dur(220) }
                Rectangle { anchors { fill: parent; margins: Ui.sp(5) } radius: width / 2; color: "transparent"; border { width: Ui.sp(2); color: "#fffdf8" } }
                Rectangle { anchors { fill: parent; margins: Ui.sp(9) } radius: width / 2; color: "transparent"; border { width: Ui.sp(2); color: "#fffdf8" } }
                Text { anchors.centerIn: parent; text: look.score; color: "#ffffff"; font.pixelSize: Ui.tp(66) }
            }
        }

        Repeater {
            model: look.score === 10 ? look.bowing : []
            Item {
                id: bow
                required property int index
                required property string modelData
                property real up: 0
                x: Ui.sp(748 + index * 132)
                y: Ui.sp(900) - height * up
                width: Ui.sp(150)
                height: Ui.sp(132)
                MangaPane {
                    anchors.fill: parent
                    source: bow.modelData
                    cut: Qt.size(300, 264)
                    zoom: 0
                    light: 1
                    rim: 3
                    edge: "#1b1718"
                    a: Qt.point(bow.index > 0 ? Ui.sp(18) : 0, 0)
                    c: Qt.point(width - (bow.index < 4 ? Ui.sp(18) : 0), height)
                }
                SequentialAnimation {
                    running: !Theme.reduceMotion
                    PauseAnimation { duration: 300 + Math.abs(bow.index - 2) * 60 }
                    NumberAnimation { target: bow; property: "up"; to: 1.07; duration: Theme.dur(290); easing.type: Easing.OutQuad }
                    NumberAnimation { target: bow; property: "up"; to: 1; duration: Theme.dur(140) }
                    PauseAnimation { duration: 2800 }
                    NumberAnimation { target: bow; property: "up"; to: 0; duration: Theme.dur(360); easing.type: Easing.InQuad }
                }
            }
        }
        Item {
            id: sky
            property real t: 0
            x: Ui.sp(1330)
            y: Ui.sp(646)
            NumberAnimation { id: bits; target: sky; property: "t"; from: 0; to: 2500; duration: 2500; onStopped: sky.t = 0 } // uilint: ok started only with motion on
            Repeater {
                model: sky.t > 0 ? 46 : 0
                MangaBurst {
                    required property int index
                    readonly property real a_: Scene.rnd(index * 3 + 1) * 6.28319
                    readonly property real d_: Ui.sp(160 + Scene.rnd(index * 3 + 2) * 420)
                    readonly property real k: Math.max(0, Math.min(1, (sky.t - 120) / (1500 + Scene.rnd(index * 3 + 3) * 900)))
                    readonly property real go: k < 0.34 ? 1 - Math.pow(1 - k / 0.34, 3) : 1 + 0.25 * (k - 0.34) / 0.66
                    readonly property real fall: k < 0.34 ? 0 : Math.pow((k - 0.34) / 0.66, 2) * Ui.sp(900)
                    visible: k > 0 && k < 1
                    width: Ui.sp(16 + Scene.rnd(index + 60) * 26)
                    height: width
                    x: Math.cos(a_) * d_ * go - width / 2
                    y: (Math.sin(a_) * d_ * 0.8 - Ui.sp(130)) * go + fall - height / 2
                    rotation: k * 900 * Scene.rnd(index + 90)
                    rays: 5
                    starry: true
                    fill: ["#ffe200", "#e60012", "#00a0e9", "#e5007f", "#fffdf8"][index % 5]
                }
            }
        }
        MangaSound {
            id: yay
            visible: false
            x: Ui.sp(520)
            y: Ui.sp(366)
            rotation: -7
            word: look.score === 10 ? "jaan" : "pon"
            wide: look.score === 10 ? 430 : 190
            way: "spring"
            Timer { id: hush; interval: 1500; onTriggered: yay.visible = false }
        }
    }
}
