pragma ComponentBehavior: Bound
import QtQuick
import App

Skin {
    id: look
    required property PickTonight control

    property real out: 0
    property real travel: 0
    property real sway: 0
    property bool fallen: false
    property int number: 1
    property int rank: 0
    property int line: 0
    property int winner: 7
    property real drop: 0
    property real heard: 0

    readonly property var ranks: ["上上签", "上上签", "上签", "上签", "中吉", "中签", "下签"]
    readonly property var lines: [
        qsTr("The tea will stay warm for one more episode"), qsTr("A good story is closer than you think"), qsTr("Tonight the villain gets what is coming"),
        qsTr("Bring snacks, you will not stop at one"), qsTr("Someone will cry, possibly you"), qsTr("The patient one finds the best ending"),
        qsTr("Old friends wait where you left them"), qsTr("A slow start hides a great heart"), qsTr("Fortune favours the skipped opening"),
        qsTr("Tomorrow can wait until the credits"), qsTr("The hero learns something, so may you"), qsTr("Laughter comes like spring rain"),
        qsTr("One more episode is no lie tonight"), qsTr("Keep a blanket near, the night is long"), qsTr("What you put off will please you"),
        qsTr("The dragon approves of your choice"), qsTr("Great things begin with pressing play"), qsTr("A twist comes from the east"),
        qsTr("Your sofa has missed you"), qsTr("Even the moon stays up for this one"), qsTr("Small joys, many episodes"),
        qsTr("Trust the stick, it has never watched anything"), qsTr("The road is long but the songs are good"), qsTr("Be still and let the story find you")]

    function begin() {
        shaking.stop()
        falling.stop()
        out = 0
        travel = 0
        heard = 0
        sway = 0
        drop = 0
        fallen = false
        winner = 3 + Math.floor(Math.random() * 9)
    }
    function jolt(far) {
        travel += far
        out = Math.min(1, out + far / Ui.sp(2600))
        if (travel - heard > Ui.sp(130)) {
            heard = travel
            Sounds.play("rattle", 0.85 + Math.random() * 0.4, 0.8)
        }
        if (out >= 1) fall()
    }
    function fall() {
        if (fallen || falling.running) return
        shaking.stop()
        out = 1
        falling.start()
    }
    function land() {
        // drawn only here, as the last slip is still fading while the next is begun
        number = 1 + Math.floor(Math.random() * 99)
        rank = Math.floor(Math.random() * ranks.length)
        line = Math.floor(Math.random() * lines.length)
        fallen = true
        Sounds.play("knock", 1.3, 0.8)
        control.choose(Math.floor(Math.random() * control.shows.length))
        Secrets.find("i-fortune")
    }
    Component.onCompleted: begin()
    Connections {
        target: look.control
        function onBegan() { look.begin() }
        function onHurried() {
            if (look.fallen) return
            if (Theme.reduceMotion) { look.out = 1; look.drop = 1; look.land() }
            else if (shaking.running || falling.running) { falling.stop(); shaking.stop(); look.out = 1; look.drop = 1; look.land() }
            else shaking.start()
        }
    }
    NumberAnimation {
        id: shaking
        target: look
        property: "sway"
        from: 0
        to: 1
        duration: 1600 // uilint: ok the tube shaking itself
        property real last: 0
        onStarted: last = 0
    }
    onSwayChanged: {
        if (!shaking.running) return
        const step = sway - shaking.last
        shaking.last = sway
        jolt(step * Ui.sp(2750))
    }
    NumberAnimation { id: falling; target: look; property: "drop"; from: 0; to: 1; duration: Theme.dur(720); easing.type: Easing.InQuad; onFinished: look.land() }

    Rectangle { anchors.fill: parent; color: look.pal.scrim }
    InkPaper { anchors.fill: parent; opacity: 0.82 }
    Tinted {
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: Ui.sp(12) }
        height: parent.height * 0.86
        width: height * 356 / 560
        source: "qrc:/App/resources/themes/ink/bamboo.webp"
        ink: look.pal.text
        opacity: 0.55
    }

    Item {
        id: stand
        width: Ui.sp(180)
        height: Ui.sp(300)
        x: parent.width * (look.fallen ? 0.27 : 0.5) - width / 2
        y: parent.height * 0.62 - height / 2
        Behavior on x { NumberAnimation { duration: Theme.dur(360); easing.type: Easing.OutCubic } }

        InkStroke {
            x: -Ui.sp(70)
            y: stand.height - Ui.sp(8)
            width: stand.width + Ui.sp(140)
            height: Ui.sp(24)
            name: "stroke-2"
            rim: Ui.sp(26)
            ink: Qt.alpha(look.pal.text, 0.5)
        }

        Item {
            id: tube
            width: stand.width
            height: stand.height
            property real held: 0
            x: hand.pressed ? held : shaking.running ? Math.sin(look.sway * 47) * Ui.sp(34) : 0
            y: shaking.running ? -Math.abs(Math.sin(look.sway * 47)) * Ui.sp(14) : 0
            rotation: x * 0.16
            transformOrigin: Item.Bottom
            Behavior on x { enabled: !hand.pressed && !shaking.running; NumberAnimation { duration: Theme.dur(240); easing.type: Easing.OutBack } }

            Tinted { x: Ui.sp(8); y: Ui.sp(36); width: tube.width - Ui.sp(16); height: Ui.sp(36); source: "qrc:/App/resources/themes/ink/dot-1.webp"; ink: "#17171a" }
            Repeater {
                model: 15
                Item {
                    id: stick
                    required property int index
                    readonly property bool wins: index === look.winner
                    readonly property real seed: (index * 0.618) % 1
                    readonly property real lean: (index - 7) * 1.7 + (seed - 0.5) * 4
                    visible: !(wins && look.drop > 0)
                    x: tube.width / 2 + Ui.sp((index - 7) * 8) - width / 2
                    y: Ui.sp(-34) - Ui.sp(seed * 44) + Math.sin(look.travel / Ui.sp(34) + index * 2.3) * Ui.sp(7) * Math.min(1, look.travel / Ui.sp(200))
                       - (wins ? look.out * Ui.sp(150) : 0)
                    width: Ui.sp(13)
                    height: Ui.sp(190)
                    rotation: lean * (wins ? 1 - look.out * 0.6 : 1)
                    transformOrigin: Item.Bottom
                    InkSlat { anchors.fill: parent }
                }
            }
            Rectangle {
                x: Ui.sp(3); y: Ui.sp(54); width: tube.width - Ui.sp(6); height: tube.height - y - Ui.sp(8)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.night ? "#3c2f18" : "#6d5427" }
                    GradientStop { position: 0.3; color: Theme.night ? "#9c8658" : "#dfc48a" }
                    GradientStop { position: 0.68; color: Theme.night ? "#8a744a" : "#cbad70" }
                    GradientStop { position: 1; color: Theme.night ? "#4a3a1e" : "#8a6c36" }
                }
            }
            Picture {
                x: Ui.sp(3); y: Ui.sp(54); width: tube.width - Ui.sp(6); height: tube.height - y - Ui.sp(8)
                source: "qrc:/App/resources/themes/ink/stem-4.webp"
                sourceClipRect: Qt.rect(12, 112, 34, 90)
                mipmap: true
                opacity: 0.3
            }
            Tinted { x: -Ui.sp(1); y: Ui.sp(222); width: tube.width + Ui.sp(2); height: Ui.sp(16); source: "qrc:/App/resources/themes/ink/joint-3.webp"; ink: "#4a3514" }
            Tinted {
                x: Ui.sp(58); y: tube.height - Ui.sp(106)
                width: Ui.sp(112); height: width * 228 / 300
                source: "qrc:/App/resources/themes/ink/leaves-2.webp"
                ink: "#2a2416"
                opacity: 0.85
            }
            Tinted { x: -Ui.sp(6); y: tube.height - Ui.sp(22); width: tube.width + Ui.sp(12); height: Ui.sp(34); source: "qrc:/App/resources/themes/ink/joint-2.webp"; ink: "#1a150e" }
            Tinted { x: -Ui.sp(5); y: Ui.sp(44); width: tube.width + Ui.sp(10); height: Ui.sp(26); source: "qrc:/App/resources/themes/ink/joint-1.webp"; ink: "#1a150e" }
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Ui.sp(124)
                width: Ui.sp(66)
                height: Ui.sp(104)
                Tinted { anchors.fill: parent; source: "qrc:/App/resources/themes/ink/square-1.webp"; ink: look.pal.primary; rotation: -2 }
                Text {
                    anchors.centerIn: parent
                    text: "求\n签"
                    color: "#fbf3e4"
                    horizontalAlignment: Text.AlignHCenter
                    lineHeight: 0.92
                    font { family: "KaiTi"; pixelSize: Ui.tp(38) } // uilint: ok written on the tube
                }
            }
            MouseArea {
                id: hand
                anchors { fill: parent; topMargin: -Ui.sp(110); leftMargin: -Ui.sp(30); rightMargin: -Ui.sp(30) }
                enabled: !look.fallen
                cursorShape: !enabled ? Qt.ArrowCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                preventStealing: true
                property point was
                property real from: 0
                onPressed: mouse => {
                    const at = mapToItem(stand, mouse.x, mouse.y)
                    was = at
                    from = at.x
                    tube.held = 0
                    shaking.stop()
                }
                onPositionChanged: mouse => {
                    const at = mapToItem(stand, mouse.x, mouse.y)
                    const far = Math.hypot(at.x - was.x, at.y - was.y)
                    was = at
                    tube.held = Math.max(-Ui.sp(70), Math.min(Ui.sp(70), at.x - from))
                    look.jolt(far)
                }
            }
        }

        InkSlat {
            readonly property real k: look.drop
            visible: k > 0
            width: Ui.sp(13)
            height: Ui.sp(190)
            x: stand.width / 2 - width / 2 + Ui.sp((look.winner - 7) * 8) + k * Ui.sp(70)
            y: -Ui.sp(150) * (1 - k * k) - Math.sin(k * Math.PI) * Ui.sp(70) + (stand.height - height / 2 - Ui.sp(4)) * k * k
            rotation: k * 450
        }
    }

    Text {
        visible: !look.fallen && !shaking.running
        anchors.horizontalCenter: parent.horizontalCenter
        y: stand.y + stand.height + Ui.sp(36)
        text: qsTr("Hold and shake, or press Enter")
        color: look.pal.text
        font.pixelSize: Ui.tp(Theme.nameSize)
    }

    Item {
        visible: opacity > 0
        opacity: look.fallen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.dur(220) } }
        width: drawn.width + Ui.sp(64)
        height: said.implicitHeight + Ui.sp(56)
        x: Math.min(parent.width - width - Ui.sp(16), Math.max(stand.x + stand.width + Ui.sp(60), parent.width * 0.62 - width / 2))
        y: (parent.height - height) / 2 + Ui.sp(20) * (1 - opacity)
        Rectangle { anchors.fill: parent; color: look.pal.card }
        InkStroke { anchors { fill: parent; margins: -Ui.sp(8) } name: "box-1"; rim: Ui.sp(34); ink: look.pal.text }
        Column {
            id: said
            x: Ui.sp(32)
            y: Ui.sp(28)
            width: drawn.width
            spacing: Ui.sp(10)
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Stick %1").arg(look.number)
                color: look.pal.sub
                font.pixelSize: Ui.tp(Theme.nameSize)
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: look.ranks[look.rank]
                color: look.rank < 5 ? look.pal.primary : look.pal.text
                font { family: "KaiTi"; pixelSize: Ui.tp(58) } // uilint: ok an old printed slip
            }
            Text {
                width: parent.width
                text: look.lines[look.line]
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                color: look.pal.text
                font.pixelSize: Ui.tp(21)
            }
            InkStroke { width: parent.width; height: Ui.sp(10); name: "stroke-2"; rim: Ui.sp(12); ink: Qt.alpha(look.pal.text, 0.6) }
            Item { width: 1; height: Ui.sp(4) }
            PickedShow { id: drawn; pick: look.control; ink: look.pal.text; soft: look.pal.soft }
        }
    }
}
