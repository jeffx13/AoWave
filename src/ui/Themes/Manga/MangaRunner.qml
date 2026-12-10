import QtQuick
import App

Item {
    id: runner
    objectName: "mangaRunner"
    property real dist: 0
    property real last: 0
    property int frame: 3
    property real hit: 0
    property bool out: false
    property bool walled: false
    readonly property bool lively: App.settings.visitors && Theme.alive && !Theme.reduceMotion
    readonly property Item strip: parent
    // 104 clears back and forward at the left, 270 the bell and window buttons at the right
    readonly property real from: Ui.sp(104)
    readonly property real track: Math.max(0, strip.width - from - Ui.sp(270))

    height: strip.height - 5
    width: Math.round(height * 190 / 220)
    x: from + track * Math.min(1, Ui.scrolled / Math.max(1, Ui.scrollRoom))
    y: 1
    visible: out && lively

    function scrolled() {
        const now = Ui.scrolled, by = now - last
        last = now
        if (!lively || by === 0 || Math.abs(by) > Window.window.height) return
        if (walled && now < Ui.scrollRoom - Ui.sp(80)) { walled = false; hit = 0 }
        if (walled) return
        out = true
        dist += Math.abs(by)
        frame = Math.floor(dist / Ui.sp(40)) % 10
        if (by > 0 && Ui.scrollRoom > Ui.sp(240) && now >= Ui.scrollRoom - 2) {
            walled = true
            rest.stop()
            crash.restart()
            return
        }
        rest.restart()
    }
    function end() {
        out = false
        walled = false
        hit = 0
        rest.stop()
        crash.stop()
    }
    Connections {
        target: Ui
        enabled: runner.strip.visible
        function onScrolledChanged() { runner.scrolled() }
        function onPageChanged() {
            runner.end()
            Qt.callLater(() => runner.last = Ui.scrolled)
        }
    }
    Component.onCompleted: last = Ui.scrolled
    Timer { id: rest; interval: 900; onTriggered: runner.out = false }

    SequentialAnimation {
        id: crash
        NumberAnimation { target: runner; property: "hit"; from: 0; to: 1; duration: Theme.dur(160); easing.type: Easing.InQuad }
        ScriptAction {
            script: {
                runner.frame = 2
                thud.restart()
                Sounds.play("knock", 0.7)
                Secrets.find("m-wall")
            }
        }
        PauseAnimation { duration: 1900 }
        ScriptAction { script: runner.end() }
    }
    Rectangle {
        visible: runner.walled
        x: runner.width - Ui.sp(2) + Ui.sp(20) * (1 - runner.hit)
        width: Ui.sp(8)
        height: parent.height
        color: "#1b1718"
        border { width: 2; color: "#fffdf8" }
    }
    MangaBurst {
        id: flash
        x: runner.width - width / 2
        y: (runner.height - height) / 2
        width: Ui.sp(34)
        height: Ui.sp(34)
        fill: "#ffe200"
        rays: 11
        opacity: 0
        visible: opacity > 0
        NumberAnimation { id: thud; target: flash; property: "opacity"; from: 1; to: 0; duration: Theme.dur(900) }
    }
    Item {
        width: parent.width
        height: parent.height
        x: runner.walled ? Ui.sp(4) * runner.hit : 0
        rotation: runner.walled && runner.frame === 2 ? -9 : 0
        clip: true
        Picture {
            x: -runner.frame * runner.width
            width: runner.width * 14
            height: runner.height
            source: "qrc:/App/resources/themes/manga/runner.webp"
            sourceSize.width: Math.round(width * 2)
            mipmap: true
        }
    }
}
