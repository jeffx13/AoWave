import QtQuick
import App

Measures {
    name: "wave"
    label: "Wave"

    day: Shades {
        paper: "#f2e6ca"; card: "#fbf4e2"; raised: "#fbf4e2"; tint: "#e8dabb"; deep: "#10294a"; deepInk: "#e9dcb9"
        text: "#14233b"; soft: "#2b3a52"; sub: "#55606f"; line: "#3d14233b"; key: "#14233b"
        accent: "#1f4a78"; chosen: "#1f4a78"; chosenInk: "#fff4dc"; primary: "#b8321c"; primaryInk: "#fff4dc"
        link: "#b0301b"; lit: "#b0301b"; gold: "#d3a23c"; good: "#2f6b4c"; bad: "#b0301b"; warn: "#8a5a12"; info: "#1f4a78"
        scrim: "#73080f1f"
    }
    night: Shades {
        paper: "#0e1c31"; card: "#162843"; raised: "#162843"; tint: "#1f3658"; deep: "#10294a"; deepInk: "#e9dcb9"
        text: "#f3e7cb"; soft: "#d9cfb9"; sub: "#a8b4c6"; line: "#33f3e7cb"; key: "#d9cba6"
        accent: "#3f7fb5"; chosen: "#265384"; chosenInk: "#fff4dc"; primary: "#b8321c"; primaryInk: "#fff4dc"
        link: "#f0a24a"; lit: "#ffcf6b"; gold: "#d3a23c"; good: "#7dbd9b"; bad: "#ff9d80"; warn: "#e6b450"; info: "#8fb9c4"
        scrim: "#9e080f1f"
    }
    slipNight: day

    veil: "#08101e"
    turn: 620
    vanish: 820
    secrets: [
        { id: "w-wave", calls: true, name: qsTr("The great wave") },
        { id: "w-bottle", calls: true, name: qsTr("Message in a bottle") },
        { id: "w-sakura", name: qsTr("The cherry song"), riddle: qsTr("Fourteen bubbles in a row know a tune") },
        { id: "w-pearl", name: qsTr("A pearl"), riddle: qsTr("Some bubbles are heavier than others") },
        { id: "w-big", name: qsTr("Too much air"), riddle: qsTr("Blow a bubble until it gives up") },
        { id: "w-slosh", name: qsTr("Spilt sea"), riddle: qsTr("Hold the window and hurry") },
        { id: "w-carp", name: qsTr("The leaping carp"), riddle: qsTr("Touch it while it flies") },
        { id: "w-boot", name: qsTr("An old boot"), riddle: qsTr("Not everything on the line is a show") },
        { id: "w-rabbit", name: qsTr("The rabbit in the moon"), riddle: qsTr("Touch what lights the night") },
        { id: "w-tide", name: qsTr("High tide"), riddle: qsTr("Eight episodes in a day") }
    ]

    // the window's own moves rock the sea, and a window that is shaken makes it heave
    signal rocked(real by)
    signal shaken()
    property var place: null
    property real pushed: 0
    property int turns: 0
    property real movedAt: 0
    function rock(by) {
        if (by === 0 || Math.abs(by) > Ui.sp(400)) return
        const push = Math.max(-1, Math.min(1, by / Ui.sp(26))), now = Date.now()
        rocked(-push)
        if (now - movedAt > 450) { turns = 0; pushed = 0 }
        movedAt = now
        if (Math.sign(by) === Math.sign(pushed)) { pushed += by; return }
        if (Math.abs(pushed) > Ui.sp(60)) ++turns
        pushed = by
        if (turns === 4) { turns = 0; shaken() }
    }
    function move(x, y) {
        if (place) rock(place.x !== x ? x - place.x : (y - place.y) * 0.6)
        place = Qt.point(x, y)
    }

    signal fished()

    property int pearls: 0
    function countPearls() { pearls = Number(App.settings.value("ui/pearls", 0)) }
    function keepPearl() {
        ++pearls
        App.settings.setValue("ui/pearls", pearls)
        Sounds.play("chime", 1.2, 0.6)
        Secrets.find("w-pearl")
    }

    pageTop { lists: -33 }
    cover { inset: 4 }
    badge { drawn: true }
    selection { atop: true; dark: true }
    menu { drop: 14; unrolls: true }
    toast { tilt: 4 }
}
